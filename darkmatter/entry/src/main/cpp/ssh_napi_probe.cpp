/**
 * ssh_napi_probe.cpp — heartbeat probe over an SSH direct-tcpip channel on a
 * shared SshContext session. Optionally performs a lightweight plain HTTP
 * request to parse status/title and detect web services.
 *
 * Locking: the session ioMutex is held only for short libssh2 slices; the HTTP
 * read loop re-acquires it per chunk so port-forward pumps and other probes are
 * not starved for the entire read timeout.
 */
#include "napi_helpers.h"

#include <algorithm>
#include <chrono>
#include <cctype>
#include <cstdio>
#include <string>

namespace {

std::string JsonEscape(const std::string &s) {
    std::string out;
    for (unsigned char c : s) {
        if (c == '"') out += "\\\"";
        else if (c == '\\') out += "\\\\";
        else if (c == '\n') out += "\\n";
        else if (c == '\r') out += "\\r";
        else if (c == '\t') out += "\\t";
        else if (c < 0x20) { char buf[8]; snprintf(buf, sizeof(buf), "\\u%04x", (unsigned)c); out += buf; }
        else out += (char)c;
    }
    return out;
}

bool IsWebPort(int port) {
    static const int ports[] = {80, 443, 3000, 5000, 8000, 8080, 8443, 8888, 9000, 9090};
    for (int p : ports) if (p == port) return true;
    return false;
}

std::string LowerAscii(const std::string &s) {
    std::string out;
    out.reserve(s.size());
    for (unsigned char c : s) out += (char)std::tolower(c);
    return out;
}

std::string TrimAndCollapse(const std::string &s) {
    std::string out;
    bool space = false;
    for (unsigned char c : s) {
        if (std::isspace(c)) { space = !out.empty(); continue; }
        if (space) { out += ' '; space = false; }
        out += (char)c;
    }
    return out;
}

void ReplaceAll(std::string &s, const std::string &from, const std::string &to) {
    if (from.empty()) return;
    size_t pos = 0;
    while ((pos = s.find(from, pos)) != std::string::npos) {
        s.replace(pos, from.size(), to);
        pos += to.size();
    }
}

std::string DecodeEntities(std::string s) {
    ReplaceAll(s, "&lt;", "<");
    ReplaceAll(s, "&gt;", ">");
    ReplaceAll(s, "&quot;", "\"");
    ReplaceAll(s, "&#39;", "'");
    ReplaceAll(s, "&apos;", "'");
    ReplaceAll(s, "&nbsp;", " ");
    ReplaceAll(s, "&amp;", "&");
    return s;
}

std::string TruncateUtf8(const std::string &s, size_t maxBytes) {
    if (s.size() <= maxBytes) return s;
    size_t n = maxBytes;
    while (n > 0 && ((unsigned char)s[n] & 0xC0) == 0x80) --n;
    return s.substr(0, n);
}

std::string ExtractTitle(const std::string &resp) {
    std::string low = LowerAscii(resp);
    size_t t = low.find("<title");
    if (t == std::string::npos) return "";
    size_t gt = resp.find('>', t);
    if (gt == std::string::npos) return "";
    size_t end = low.find("</title", gt);
    if (end == std::string::npos) end = resp.size();
    if (end <= gt + 1) return "";
    std::string title = resp.substr(gt + 1, end - gt - 1);
    title = TrimAndCollapse(title);
    title = DecodeEntities(title);
    return TruncateUtf8(title, 120);
}

bool IsTimeoutError(int err) {
    return err == LIBSSH2_ERROR_TIMEOUT || err == LIBSSH2_ERROR_SOCKET_TIMEOUT;
}

bool IsSocketDeadError(int err) {
    switch (err) {
        case LIBSSH2_ERROR_SOCKET_SEND:
        case LIBSSH2_ERROR_SOCKET_RECV:
        case LIBSSH2_ERROR_SOCKET_DISCONNECT:
        case LIBSSH2_ERROR_SOCKET_NONE:
        case LIBSSH2_ERROR_BAD_SOCKET:
            return true;
        default:
            return false;
    }
}

struct ProbeData {
    SshContext *ctx = nullptr;
    int remotePort = 0;
    int timeoutMs = 5000;
    std::string remoteHost = "127.0.0.1";
    bool wantHttp = true;
    std::string json;
    napi_deferred deferred = nullptr;
    napi_async_work work = nullptr;
};

void ProbeExecute(napi_env env, void *data) {
    (void)env;
    auto *d = static_cast<ProbeData *>(data);
    SshContext *ctx = d->ctx;
    bool alive = false;
    bool serviceOpen = false;
    bool web = false;
    bool timedOut = false;
    bool fatal = false;
    bool webConclusive = false;
    bool hitDeadline = false;
    std::string scheme = "http";
    std::string title;
    int status = 0;
    long latencyMs = 0;
    std::string error;
    auto t0 = std::chrono::steady_clock::now();
    auto deadline = t0 + std::chrono::milliseconds(d->timeoutMs);

    if (!ctx) {
        fatal = true;
        error = "SSH 连接未建立";
    } else {
        LIBSSH2_CHANNEL *ch = nullptr;
        long prevTimeout = 0;
        bool sessionReady = false;
        // Short locked slice: open the direct-tcpip channel.
        {
            std::lock_guard<std::mutex> lock(ctx->ioMutex);
            if (!ctx->session || ctx->state.load() != SshState::CONNECTED) {
                fatal = true;
                error = "SSH 连接未建立";
            } else {
                sessionReady = true;
                LIBSSH2_SESSION *session = ctx->session;
                prevTimeout = libssh2_session_get_timeout(session);
                libssh2_session_set_timeout(session, d->timeoutMs);
                libssh2_session_set_blocking(session, 1);
                int localPort = (int)(40000 + (getpid() % 20000));
                ch = libssh2_channel_direct_tcpip_ex(
                    session, d->remoteHost.c_str(), d->remotePort, "127.0.0.1", localPort);
                if (!ch) {
                    int err = libssh2_session_last_errno(session);
                    if (IsTimeoutError(err)) {
                        timedOut = true;
                        error = "探测超时";
                    } else if (IsSocketDeadError(err)) {
                        fatal = true;
                        error = "SSH 连接已断开";
                    } else {
                        // Session itself is usable; the remote service refused
                        // or the channel could not be opened.
                        alive = true;
                        webConclusive = true;
                    }
                    libssh2_session_set_timeout(session, prevTimeout);
                } else {
                    alive = true;
                    serviceOpen = true;
                    latencyMs = (long)std::chrono::duration_cast<std::chrono::milliseconds>(
                        std::chrono::steady_clock::now() - t0).count();
                    if (!d->wantHttp) {
                        // Lightweight probe: channel opened, nothing else to do.
                    }
                }
            }
        }

        if (ch && sessionReady && d->wantHttp) {
            std::string hostHeader = d->remoteHost + ":" + std::to_string(d->remotePort);
            std::string req = "GET / HTTP/1.1\r\nHost: " + hostHeader +
                "\r\nUser-Agent: Wormhole/1.0\r\nAccept: */*\r\nConnection: close\r\n\r\n";
            // Write the request in a short locked slice (bounded by the probe timeout).
            {
                std::lock_guard<std::mutex> lock(ctx->ioMutex);
                if (!ctx->session || ctx->state.load() != SshState::CONNECTED) {
                    alive = false;
                    fatal = true;
                    error = "SSH 连接已断开";
                } else {
                    libssh2_session_set_timeout(ctx->session, d->timeoutMs);
                    size_t off = 0;
                    auto writeDeadline = std::chrono::steady_clock::now() + std::chrono::milliseconds(d->timeoutMs);
                    while (off < req.size() && std::chrono::steady_clock::now() < writeDeadline) {
                        ssize_t wrc = libssh2_channel_write(ch, req.data() + off, req.size() - off);
                        if (wrc > 0) {
                            off += (size_t)wrc;
                        } else if (wrc == LIBSSH2_ERROR_EAGAIN) {
                            continue;
                        } else {
                            int werr = libssh2_session_last_errno(ctx->session);
                            if (IsSocketDeadError(werr)) {
                                alive = false;
                                fatal = true;
                                error = "SSH 连接已断开";
                            }
                            break;
                        }
                    }
                    if (off < req.size()) timedOut = true;
                }
            }
            // Chunked read loop: re-acquire ioMutex per read so other users interleave.
            std::string resp;
            char buf[4096];
            bool closedOrEof = false;
            while (alive && resp.size() < 16384 && !closedOrEof) {
                auto now = std::chrono::steady_clock::now();
                if (now >= deadline) {
                    hitDeadline = true;
                    break;
                }
                long remaining = (long)std::chrono::duration_cast<std::chrono::milliseconds>(deadline - now).count();
                int sliceTimeout = (int)std::min<long>(300, std::max<long>(50, remaining));
                ssize_t n = 0;
                int err = 0;
                bool eof = false;
                {
                    std::lock_guard<std::mutex> lock(ctx->ioMutex);
                    if (!ctx->session || ctx->state.load() != SshState::CONNECTED) {
                        alive = false;
                        fatal = true;
                        error = "SSH 连接已断开";
                        closedOrEof = true;
                        break;
                    }
                    libssh2_session_set_timeout(ctx->session, sliceTimeout);
                    libssh2_session_set_blocking(ctx->session, 1);
                    n = libssh2_channel_read(ch, buf, sizeof(buf));
                    if (n < 0) err = libssh2_session_last_errno(ctx->session);
                    if (n == 0) eof = libssh2_channel_eof(ch) != 0;
                }
                if (n > 0) {
                    resp.append(buf, (size_t)n);
                    std::string low = LowerAscii(resp);
                    if (low.find("</html>") != std::string::npos) break;
                    if (low.find("\r\n\r\n") != std::string::npos && resp.size() > 8192) break;
                } else if (n == 0) {
                    if (eof) { closedOrEof = true; break; }
                    // no data yet; loop until deadline
                } else {
                    if (err == LIBSSH2_ERROR_EAGAIN || err == LIBSSH2_ERROR_TIMEOUT) {
                        // transient: retry until deadline
                    } else {
                        if (IsSocketDeadError(err)) {
                            alive = false;
                            fatal = true;
                            error = "SSH 连接已断开";
                        }
                        break;
                    }
                }
            }
            if (resp.rfind("HTTP/", 0) == 0) {
                size_t sp = resp.find(' ');
                if (sp != std::string::npos) {
                    status = atoi(resp.c_str() + sp + 1);
                    web = status >= 100 && status < 600;
                }
                if (web) title = ExtractTitle(resp);
            }
            if (web) {
                scheme = (d->remotePort == 443 || d->remotePort == 8443) ? "https" : "http";
            } else if (serviceOpen && (d->remotePort == 443 || d->remotePort == 8443)) {
                web = true;
                scheme = "https";
            } else if (serviceOpen && IsWebPort(d->remotePort) && resp.empty()) {
                web = true;
                scheme = "http";
            }
            if (d->wantHttp) {
                if (hitDeadline) timedOut = true;
                webConclusive = web || (alive && !hitDeadline && !timedOut);
            }
        }

        if (ch && sessionReady) {
            std::lock_guard<std::mutex> lock(ctx->ioMutex);
            if (ctx->session) {
                libssh2_session_set_timeout(ctx->session, 500);
                libssh2_session_set_blocking(ctx->session, 1);
                libssh2_channel_close(ch);
                libssh2_channel_free(ch);
                libssh2_session_set_timeout(ctx->session, prevTimeout);
            }
        }
        if (sessionReady && alive) {
            latencyMs = (long)std::chrono::duration_cast<std::chrono::milliseconds>(
                std::chrono::steady_clock::now() - t0).count();
        }
    }

    char extra[512];
    snprintf(extra, sizeof(extra), "{\"alive\":%s,\"serviceOpen\":%s,\"web\":%s,\"timedOut\":%s,\"fatal\":%s,\"webConclusive\":%s,\"scheme\":\"%s\",\"title\":\"%s\",\"status\":%d,\"latencyMs\":%ld,\"error\":\"%s\"}",
        alive ? "true" : "false", serviceOpen ? "true" : "false", web ? "true" : "false",
        timedOut ? "true" : "false", fatal ? "true" : "false", webConclusive ? "true" : "false",
        scheme.c_str(), JsonEscape(title).c_str(), status, latencyMs, JsonEscape(error).c_str());
    d->json = extra;
}

void ProbeComplete(napi_env env, napi_status status, void *data) {
    auto *d = static_cast<ProbeData *>(data);
    if (status != napi_ok) {
        NapiRejectWithError(env, d->deferred, "心跳探测任务失败");
    } else {
        NapiResolveString(env, d->deferred, d->json);
    }
    napi_delete_async_work(env, d->work);
    delete d;
}

} // namespace

// probeService(handle, remotePort, [timeoutMs], [remoteHost], [wantHttp]) -> Promise<json string>
napi_value NapiProbeService(napi_env env, napi_callback_info info) {
    size_t argc = 5;
    napi_value args[5];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc < 2) return ThrowError(env, "probeService requires 2 arguments: handle, remotePort");
    auto *d = new ProbeData();
    d->ctx = UnwrapContext(env, args[0]);
    int port = 0;
    napi_get_value_int32(env, args[1], &port);
    d->remotePort = port;
    if (argc >= 3) d->timeoutMs = NapiGetOptionalInt(env, args[2], 5000);
    if (d->timeoutMs < 300) d->timeoutMs = 300;
    if (d->timeoutMs > 10000) d->timeoutMs = 10000;
    if (argc >= 4) {
        napi_valuetype type;
        napi_typeof(env, args[3], &type);
        if (type == napi_string) {
            std::string host = NapiGetString(env, args[3]);
            if (!host.empty()) d->remoteHost = host;
        }
    }
    if (argc >= 5) {
        napi_valuetype type;
        napi_typeof(env, args[4], &type);
        if (type == napi_boolean) {
            bool want = true;
            napi_get_value_bool(env, args[4], &want);
            d->wantHttp = want;
        }
    }
    return NapiCreatePromiseWork(env, d, "ssh_probe_service", ProbeExecute, ProbeComplete,
                                 &d->deferred, &d->work);
}
