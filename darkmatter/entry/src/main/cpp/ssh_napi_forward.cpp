/**
 * ssh_napi_forward.cpp — local port forwarding (direct-tcpip) over a shared
 * SshContext session, with a POSIX listener and a non-blocking pump thread.
 *
 * The local listener and accepted client sockets outlive a single SSH session:
 * when the session dies, the pump exits and leaves the forward paused (port
 * stays bound). A later attachForward() resumes pumping on a new SshContext;
 * untouched connections (nothing sent or received yet) are kept and continue
 * on a fresh channel. The JS engine enforces the wait window and calls
 * stopForward() to close the listener and every client socket.
 *
 * All libssh2 calls are serialized through SshContext::ioMutex (same lock as
 * probe/exec/sftp/shell/keepalive). The pump locks ioMutex once per poll
 * iteration, switches the session to non-blocking for that slice and restores
 * blocking mode before unlocking.
 */
#include "napi_helpers.h"

#include <arpa/inet.h>
#include <cerrno>
#include <chrono>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <memory>
#include <mutex>
#include <netdb.h>
#include <netinet/in.h>
#include <poll.h>
#include <string>
#include <sys/socket.h>
#include <thread>
#include <unistd.h>
#include <vector>

struct ClientConn {
    int fd = -1;
    LIBSSH2_CHANNEL *ch = nullptr;
    bool opening = true;
    bool clientEof = false;
    bool eofSent = false;
    bool remoteEof = false;
    bool drop = false;
    uint64_t bytesSent = 0;
    uint64_t bytesRead = 0;
    std::vector<char> toRemote;
    std::vector<char> toLocal;
    std::chrono::steady_clock::time_point openStart = std::chrono::steady_clock::now();
};

struct ForwardContext {
    SshContext *owner = nullptr;
    std::string remoteHost = "127.0.0.1";
    int remotePort = 0;
    int requestedLocalPort = 0;
    bool allowLan = false;
    int actualLocalPort = 0;

    int listenFd = -1;
    int wakePipe[2] = {-1, -1};
    std::thread pump;
    std::atomic<bool> stopFlag{false};    // final teardown requested
    std::atomic<bool> detachFlag{false};  // session cleanup: pause, keep listener
    std::atomic<bool> running{false};     // pump thread alive
    std::atomic<bool> paused{false};      // listener alive, waiting for attach
    napi_threadsafe_function tsfn = nullptr;
    std::mutex clientsMutex;
    std::vector<std::unique_ptr<ClientConn>> clients;
    // Cumulative bytes over the lifetime of this forward handle (survives client
    // close and SSH reconnect; only a new handle starts again from zero).
    std::atomic<uint64_t> totalSent{0};
    std::atomic<uint64_t> totalRead{0};
};

namespace {

constexpr size_t kMaxBuffer = 512 * 1024;
constexpr size_t kMaxClients = 64;
constexpr int kChannelOpenTimeoutMs = 30000;

std::string JsonEscape(const std::string &s) {
    std::string out;
    for (unsigned char c : s) {
        if (c == '"') out += "\\\"";
        else if (c == '\\') out += "\\\\";
        else if (c == '\n') out += "\\n";
        else if (c == '\r') out += "\\r";
        else out += (char)c;
    }
    return out;
}

bool IsSessionDeadError(int err) {
    return err == LIBSSH2_ERROR_SOCKET_SEND || err == LIBSSH2_ERROR_SOCKET_RECV ||
           err == LIBSSH2_ERROR_SOCKET_DISCONNECT || err == LIBSSH2_ERROR_SOCKET_TIMEOUT ||
           err == LIBSSH2_ERROR_SOCKET_NONE || err == LIBSSH2_ERROR_BAD_SOCKET ||
           err == LIBSSH2_ERROR_TIMEOUT;
}

void WakeForward(ForwardContext *ctx) {
    if (ctx->wakePipe[1] >= 0) {
        char b = 1;
        ssize_t ignored = write(ctx->wakePipe[1], &b, 1);
        (void)ignored;
    }
}

void ReleaseTsfn(ForwardContext *ctx) {
    if (ctx->tsfn) {
        napi_release_threadsafe_function(ctx->tsfn, napi_tsfn_abort);
        ctx->tsfn = nullptr;
    }
}

void ForwardEventCallJs(napi_env env, napi_value jsCb, void * /*context*/, void *data) {
    if (!env || !jsCb || !data) {
        if (data) free(data);
        return;
    }
    char *str = static_cast<char *>(data);
    napi_value argv;
    napi_create_string_utf8(env, str, NAPI_AUTO_LENGTH, &argv);
    napi_value undefined;
    napi_get_undefined(env, &undefined);
    napi_call_function(env, undefined, jsCb, 1, &argv, nullptr);
    free(str);
}

void EmitEvent(ForwardContext *ctx, const char *event, const char *reason) {
    if (!ctx->tsfn) return;
    std::string payload = std::string("{\"event\":\"") + event + "\",\"reason\":\"" +
                          JsonEscape(reason) + "\"}";
    char *copy = strdup(payload.c_str());
    if (!copy) return;
    napi_status st = napi_call_threadsafe_function(ctx->tsfn, copy, napi_tsfn_nonblocking);
    if (st != napi_ok) free(copy);
}

void SaveClientError(LIBSSH2_SESSION *session, int err, bool &sessionDead, std::string &deathReason, bool &drop) {
    if (IsSessionDeadError(err)) {
        sessionDead = true;
        deathReason = "SSH 连接已断开";
        drop = true;
    } else if (err == LIBSSH2_ERROR_CHANNEL_CLOSED) {
        drop = true;
    } else {
        int last = libssh2_session_last_errno(session);
        if (IsSessionDeadError(last)) {
            sessionDead = true;
            deathReason = "SSH 连接已断开";
        }
        drop = true;
    }
}

void PumpLoop(ForwardContext *ctx) {
    SshContext *ssh = ctx->owner;
    auto &clients = ctx->clients;
    std::vector<LIBSSH2_CHANNEL*> closing;
    bool sessionDead = false;
    std::string deathReason;

    while (true) {
        if (ctx->stopFlag.load() || ctx->detachFlag.load()) break;

        struct pollfd pfds[160];
        int nfds = 0;
        int wakeIdx = nfds;
        pfds[nfds].fd = ctx->wakePipe[0]; pfds[nfds].events = POLLIN; pfds[nfds].revents = 0; nfds++;
        int listenIdx = nfds;
        pfds[nfds].fd = ctx->listenFd; pfds[nfds].events = POLLIN; pfds[nfds].revents = 0; nfds++;
        int sshIdx = -1;
        if (ssh && ssh->sockfd >= 0) {
            sshIdx = nfds;
            pfds[nfds].fd = ssh->sockfd; pfds[nfds].events = POLLIN; pfds[nfds].revents = 0; nfds++;
        }
        for (auto &c : clients) {
            if (nfds >= 160) break;
            if (c->fd < 0) continue;
            pfds[nfds].fd = c->fd;
            pfds[nfds].events = POLLIN;
            pfds[nfds].revents = 0;
            nfds++;
        }
        int pr = poll(pfds, nfds, 20);
        if (pr < 0 && errno != EINTR) {
            sessionDead = true;
            deathReason = "隧道已停止";
            break;
        }
        if (pr > 0 && (pfds[wakeIdx].revents & POLLIN)) {
            char drain[64];
            while (read(ctx->wakePipe[0], drain, sizeof(drain)) > 0) {}
            if (ctx->stopFlag.load() || ctx->detachFlag.load()) break;
        }
        if (pr > 0 && sshIdx >= 0 && (pfds[sshIdx].revents & (POLLERR | POLLHUP | POLLNVAL))) {
            sessionDead = true;
            deathReason = "SSH 连接已断开";
        }
        if (pr > 0 && (pfds[listenIdx].revents & POLLIN)) {
            for (;;) {
                if (clients.size() >= kMaxClients) break;
                int fd = accept(ctx->listenFd, nullptr, nullptr);
                if (fd < 0) {
                    if (errno == EINTR) continue;
                    break;
                }
                int flags = fcntl(fd, F_GETFL, 0);
                fcntl(fd, F_SETFL, flags | O_NONBLOCK);
                auto c = std::make_unique<ClientConn>();
                c->fd = fd;
                c->opening = true;
                c->openStart = std::chrono::steady_clock::now();
                {
                    std::lock_guard<std::mutex> lk(ctx->clientsMutex);
                    clients.push_back(std::move(c));
                }
            }
        }

        // Collect client bytes without holding ioMutex. Read even before a
        // channel exists so data buffers while the channel/session opens.
        for (auto &cp : clients) {
            ClientConn &c = *cp;
            c.drop = false;
            if (c.clientEof || c.toRemote.size() >= kMaxBuffer) continue;
            char buf[16384];
            ssize_t n = recv(c.fd, buf, sizeof(buf), 0);
            if (n > 0) {
                c.toRemote.insert(c.toRemote.end(), buf, buf + n);
            } else if (n == 0) {
                c.clientEof = true;
            } else if (errno != EAGAIN && errno != EWOULDBLOCK && errno != EINTR) {
                c.drop = true;
            }
        }

        // Serialized libssh2 slice
        {
            std::lock_guard<std::mutex> lk(ssh->ioMutex);
            if (!ssh->session || ssh->state.load() != SshState::CONNECTED) {
                sessionDead = true;
                if (deathReason.empty()) deathReason = "SSH 连接已断开";
            } else {
                LIBSSH2_SESSION *session = ssh->session;
                libssh2_session_set_blocking(session, 0);
                for (auto &cp : clients) {
                    ClientConn &c = *cp;
                    if (c.drop || sessionDead) continue;
                    if (!c.ch) {
                        if (!c.opening) {
                            c.opening = true;
                            c.openStart = std::chrono::steady_clock::now();
                        }
                        LIBSSH2_CHANNEL *ch = libssh2_channel_direct_tcpip_ex(session,
                            ctx->remoteHost.c_str(), ctx->remotePort, "127.0.0.1", 10000 + (int)(getpid() % 50000));
                        if (ch) {
                            c.ch = ch;
                            c.opening = false;
                            c.bytesSent = 0;
                            c.bytesRead = 0;
                            c.eofSent = false;
                            c.remoteEof = false;
                        } else {
                            int err = libssh2_session_last_errno(session);
                            if (err == LIBSSH2_ERROR_EAGAIN) {
                                auto ms = std::chrono::duration_cast<std::chrono::milliseconds>(
                                    std::chrono::steady_clock::now() - c.openStart).count();
                                if (ms > kChannelOpenTimeoutMs) c.drop = true;
                            } else if (IsSessionDeadError(err)) {
                                sessionDead = true;
                                deathReason = "SSH 连接已断开";
                            } else {
                                c.drop = true;
                            }
                            if (sessionDead) continue;
                        }
                    }
                    while (!c.drop && c.ch && !c.toRemote.empty()) {
                        ssize_t n = libssh2_channel_write(c.ch, c.toRemote.data(), c.toRemote.size());
                        if (n > 0) {
                            c.bytesSent += (uint64_t)n;
                            ctx->totalSent.fetch_add((uint64_t)n, std::memory_order_relaxed);
                            c.toRemote.erase(c.toRemote.begin(), c.toRemote.begin() + n);
                        } else if (n == LIBSSH2_ERROR_EAGAIN) {
                            break;
                        } else {
                            SaveClientError(session, (int)n, sessionDead, deathReason, c.drop);
                            break;
                        }
                    }
                    while (!c.drop && c.ch && !c.remoteEof && c.toLocal.size() < kMaxBuffer) {
                        char buf[16384];
                        ssize_t n = libssh2_channel_read(c.ch, buf, sizeof(buf));
                        if (n > 0) {
                            c.bytesRead += (uint64_t)n;
                            ctx->totalRead.fetch_add((uint64_t)n, std::memory_order_relaxed);
                            c.toLocal.insert(c.toLocal.end(), buf, buf + n);
                            if (c.toLocal.size() >= kMaxBuffer) break;
                        } else if (n == 0) {
                            if (libssh2_channel_eof(c.ch)) c.remoteEof = true;
                            break;
                        } else if (n == LIBSSH2_ERROR_EAGAIN) {
                            break;
                        } else {
                            SaveClientError(session, (int)n, sessionDead, deathReason, c.drop);
                            break;
                        }
                    }
                    if (!c.drop && c.ch && c.clientEof && c.toRemote.empty() && !c.eofSent && !c.remoteEof) {
                        int erc = libssh2_channel_send_eof(c.ch);
                        if (erc == 0) {
                            c.eofSent = true;
                        } else if (erc != LIBSSH2_ERROR_EAGAIN) {
                            SaveClientError(session, erc, sessionDead, deathReason, c.drop);
                        }
                    }
                }
                for (auto cit = closing.begin(); cit != closing.end();) {
                    int frc = libssh2_channel_free(*cit);
                    if (frc == LIBSSH2_ERROR_EAGAIN) {
                        ++cit;
                    } else {
                        cit = closing.erase(cit);
                    }
                }
                libssh2_session_set_blocking(session, 1);
            }
        }

        // Deliver buffered remote data to clients and reap dropped ones
        for (auto it = clients.begin(); it != clients.end();) {
            ClientConn &c = **it;
            while (!c.drop && !c.toLocal.empty()) {
                ssize_t n = send(c.fd, c.toLocal.data(), c.toLocal.size(), MSG_NOSIGNAL);
                if (n > 0) {
                    c.toLocal.erase(c.toLocal.begin(), c.toLocal.begin() + n);
                } else if (n < 0 && (errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR)) {
                    break;
                } else {
                    c.drop = true;
                    break;
                }
            }
            if (c.remoteEof && c.toLocal.empty()) c.drop = true;
            if (c.drop) {
                if (c.ch) {
                    closing.push_back(c.ch);
                    c.ch = nullptr;
                }
                if (c.fd >= 0) {
                    close(c.fd);
                    c.fd = -1;
                }
                {
                    std::lock_guard<std::mutex> lk(ctx->clientsMutex);
                    it = clients.erase(it);
                }
            } else {
                ++it;
            }
        }
        if (sessionDead) break;
    }

    // Free every channel under ioMutex (the session itself is owned by SshContext).
    {
        std::lock_guard<std::mutex> lk(ssh->ioMutex);
        if (sessionDead && ssh->state.load() == SshState::CONNECTED) {
            ssh->state.store(SshState::ERROR);
        }
        if (ssh->session) {
            long prev = libssh2_session_get_timeout(ssh->session);
            libssh2_session_set_timeout(ssh->session, 2000);
            libssh2_session_set_blocking(ssh->session, 1);
            for (auto *ch : closing) {
                libssh2_channel_free(ch);
            }
            for (auto &c : clients) {
                if (c->ch) {
                    libssh2_channel_free(c->ch);
                    c->ch = nullptr;
                }
            }
            libssh2_session_set_timeout(ssh->session, prev);
        }
    }
    closing.clear();

    if (ctx->stopFlag.load()) {
        // Explicit teardown; FinalizeForward closes the saved fds after join.
        {
            std::lock_guard<std::mutex> lk(ctx->clientsMutex);
            for (auto &c : clients) {
                if (c->fd >= 0) { close(c->fd); c->fd = -1; }
            }
            clients.clear();
        }
    } else {
        // Session lost (or explicitly detached): keep listener and untouched
        // connections. Connections that already moved bytes may have an
        // in-flight request; close them so the browser can retry cleanly.
        for (auto it = clients.begin(); it != clients.end();) {
            ClientConn &c = **it;
            bool untouched = c.bytesSent == 0 && c.bytesRead == 0 &&
                             c.toLocal.empty() && !c.clientEof && c.fd >= 0;
            if (untouched) {
                c.ch = nullptr;
                c.opening = false;
                c.eofSent = false;
                c.remoteEof = false;
                c.drop = false;
                c.openStart = std::chrono::steady_clock::now();
                ++it;
            } else {
                if (c.fd >= 0) { close(c.fd); c.fd = -1; }
                it = clients.erase(it);
            }
        }
    }

    // Detach from the session so SshContext::cleanup() never sees this ctx again.
    if (ssh) {
        std::lock_guard<std::mutex> flk(ssh->forwardMutex);
        auto &vec = ssh->forwards;
        for (auto it = vec.begin(); it != vec.end(); ++it) {
            if (*it == ctx) { vec.erase(it); break; }
        }
    }
    bool stopping = ctx->stopFlag.load();
    ctx->owner = nullptr;
    if (!stopping) {
        // Publish paused before clearing running so observers never see
        // (alive == false, paused == false) for a waiting forward.
        ctx->paused.store(true);
    }
    ctx->running.store(false);
    if (!stopping && !ctx->detachFlag.load() && !deathReason.empty()) {
        EmitEvent(ctx, "sessionLost", deathReason.c_str());
    }
}

void FinalizeForward(ForwardContext *ctx) {
    ctx->stopFlag.store(true);
    WakeForward(ctx);
    if (ctx->pump.joinable() && ctx->pump.get_id() != std::this_thread::get_id()) {
        ctx->pump.join();
    }
    SshContext *owner = ctx->owner;
    if (owner) {
        {
            std::lock_guard<std::mutex> flk(owner->forwardMutex);
            auto &vec = owner->forwards;
            for (auto it = vec.begin(); it != vec.end(); ++it) {
                if (*it == ctx) { vec.erase(it); break; }
            }
        }
        std::lock_guard<std::mutex> lk(owner->ioMutex);
        if (owner->session) {
            long prev = libssh2_session_get_timeout(owner->session);
            libssh2_session_set_timeout(owner->session, 1000);
            for (auto &c : ctx->clients) {
                if (c->ch) { libssh2_channel_free(c->ch); c->ch = nullptr; }
            }
            libssh2_session_set_timeout(owner->session, prev);
        }
        ctx->owner = nullptr;
    }
    {
        std::lock_guard<std::mutex> lk(ctx->clientsMutex);
        for (auto &c : ctx->clients) {
            c->ch = nullptr;
            if (c->fd >= 0) { close(c->fd); c->fd = -1; }
        }
        ctx->clients.clear();
    }
    if (ctx->listenFd >= 0) { close(ctx->listenFd); ctx->listenFd = -1; }
    if (ctx->wakePipe[0] >= 0) { close(ctx->wakePipe[0]); ctx->wakePipe[0] = -1; }
    if (ctx->wakePipe[1] >= 0) { close(ctx->wakePipe[1]); ctx->wakePipe[1] = -1; }
    ctx->running.store(false);
    ctx->paused.store(false);
    ReleaseTsfn(ctx);
}

} // namespace

// Called from SshContext::cleanup(): detach every forward from this session.
// Pumps stop (joining their threads) but the local listeners stay bound and
// client sockets remain so a later attachForward() can resume the tunnel.
void DetachAllForwards(SshContext *ctx) {
    if (!ctx) return;
    std::vector<ForwardContext*> list;
    {
        std::lock_guard<std::mutex> lk(ctx->forwardMutex);
        list.swap(ctx->forwards);
    }
    for (auto *f : list) {
        f->detachFlag.store(true);
        WakeForward(f);
        if (f->pump.joinable() && f->pump.get_id() != std::this_thread::get_id()) {
            f->pump.join();
        }
    }
}

namespace {

// createForward() -> handle
napi_value NapiCreateForward(napi_env env, napi_callback_info info) {
    napi_value jsHandle;
    napi_create_object(env, &jsHandle);
    auto *ctx = new ForwardContext();
    napi_wrap(env, jsHandle, ctx,
        [](napi_env /*env*/, void *data, void * /*hint*/) {
            auto *fctx = static_cast<ForwardContext *>(data);
            FinalizeForward(fctx);
            delete fctx;
        }, nullptr, nullptr);
    return jsHandle;
}

// setForwardListener(handle, callback|null)
napi_value NapiSetForwardListener(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc < 1) return ThrowError(env, "setForwardListener requires handle");
    napi_value jsHandle = args[0];
    void *data = nullptr;
    napi_unwrap(env, jsHandle, &data);
    auto *ctx = static_cast<ForwardContext *>(data);
    if (!ctx) return ThrowError(env, "Invalid forward handle");
    if (ctx->running.load()) {
        return ThrowError(env, "Cannot replace listener while forward is running");
    }
    ReleaseTsfn(ctx);
    if (argc >= 2) {
        napi_valuetype type;
        napi_typeof(env, args[1], &type);
        if (type == napi_function) {
            napi_value name;
            napi_create_string_utf8(env, "forwardEvent", NAPI_AUTO_LENGTH, &name);
            napi_threadsafe_function tsfn = nullptr;
            napi_status st = napi_create_threadsafe_function(env, args[1], nullptr, name,
                0, 1, nullptr, nullptr, nullptr, ForwardEventCallJs, &tsfn);
            if (st != napi_ok) return ThrowError(env, "Failed to create forward listener");
            ctx->tsfn = tsfn;
        }
    }
    napi_value undefined;
    napi_get_undefined(env, &undefined);
    return undefined;
}

struct StartForwardData {
    ForwardContext *ctx = nullptr;
    SshContext *ssh = nullptr;
    std::string remoteHost = "127.0.0.1";
    int remotePort = 0;
    int localPort = 0;
    bool allowLan = false;
    int actualPort = 0;
    std::string error;
    napi_deferred deferred = nullptr;
    napi_async_work work = nullptr;
};

void StartForwardExecute(napi_env env, void *data) {
    auto *d = static_cast<StartForwardData *>(data);
    ForwardContext *ctx = d->ctx;
    SshContext *ssh = d->ssh;
    if (ctx->running.load() || ctx->paused.load() || ctx->listenFd >= 0) {
        d->error = "隧道已启动";
        return;
    }
    if (!ssh) {
        d->error = "SSH 连接不可用";
        return;
    }
    if (ctx->pump.joinable()) ctx->pump.join();
    ctx->stopFlag.store(false);
    ctx->detachFlag.store(false);
    ctx->paused.store(false);
    ctx->wakePipe[0] = -1;
    ctx->wakePipe[1] = -1;
    ctx->listenFd = -1;

    int lfd = socket(AF_INET, SOCK_STREAM, 0);
    if (lfd < 0) {
        d->error = "无法创建本地监听端口";
        return;
    }
    int one = 1;
    setsockopt(lfd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_port = htons((uint16_t)d->localPort);
    addr.sin_addr.s_addr = d->allowLan ? htonl(INADDR_ANY) : htonl(INADDR_LOOPBACK);
    if (bind(lfd, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
        int e = errno;
        close(lfd);
        d->error = (e == EADDRINUSE) ? "本地端口已被占用" : (std::string("无法绑定本地端口：") + strerror(e));
        return;
    }
    if (listen(lfd, 64) != 0) {
        d->error = "本地端口监听失败";
        close(lfd);
        return;
    }
    struct sockaddr_in actual;
    socklen_t alen = sizeof(actual);
    memset(&actual, 0, sizeof(actual));
    int actualPort = d->localPort;
    if (getsockname(lfd, (struct sockaddr *)&actual, &alen) == 0) {
        actualPort = ntohs(actual.sin_port);
    }
    int lflags = fcntl(lfd, F_GETFL, 0);
    fcntl(lfd, F_SETFL, lflags | O_NONBLOCK);

    int wake[2] = {-1, -1};
    if (pipe(wake) != 0) {
        d->error = "无法创建隧道唤醒通道";
        close(lfd);
        return;
    }
    for (int i = 0; i < 2; i++) {
        int wf = fcntl(wake[i], F_GETFL, 0);
        fcntl(wake[i], F_SETFL, wf | O_NONBLOCK);
    }

    bool ok = false;
    {
        std::lock_guard<std::mutex> lk(ssh->ioMutex);
        if (ssh->session && ssh->state.load() == SshState::CONNECTED) {
            ctx->owner = ssh;
            ctx->remoteHost = d->remoteHost;
            ctx->remotePort = d->remotePort;
            ctx->requestedLocalPort = d->localPort;
            ctx->allowLan = d->allowLan;
            ctx->actualLocalPort = actualPort;
            ctx->listenFd = lfd;
            ctx->wakePipe[0] = wake[0];
            ctx->wakePipe[1] = wake[1];
            {
                std::lock_guard<std::mutex> lk(ctx->clientsMutex);
                ctx->clients.clear();
            }
            {
                std::lock_guard<std::mutex> flk(ssh->forwardMutex);
                ssh->forwards.push_back(ctx);
            }
            ctx->running.store(true);
            ctx->pump = std::thread(PumpLoop, ctx);
            ok = true;
        } else {
            d->error = "SSH 连接不可用";
        }
    }
    if (!ok) {
        close(lfd);
        close(wake[0]);
        close(wake[1]);
        if (ctx->owner == ssh) ctx->owner = nullptr;
        return;
    }
    d->actualPort = actualPort;
}

void StartForwardComplete(napi_env env, napi_status status, void *data) {
    auto *d = static_cast<StartForwardData *>(data);
    if (status == napi_ok && d->error.empty()) {
        napi_value result;
        napi_create_int32(env, d->actualPort, &result);
        napi_resolve_deferred(env, d->deferred, result);
    } else {
        NapiRejectWithError(env, d->deferred,
            d->error.empty() ? std::string("隧道启动失败") : d->error);
    }
    napi_delete_async_work(env, d->work);
    delete d;
}

// startForward(forwardHandle, sshHandle, remoteHost, remotePort, localPort, allowLan)
napi_value NapiStartForward(napi_env env, napi_callback_info info) {
    size_t argc = 6;
    napi_value args[6];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc < 6) {
        return ThrowError(env, "startForward requires 6 arguments: forward, ssh, remoteHost, remotePort, localPort, allowLan");
    }
    void *raw = nullptr;
    napi_unwrap(env, args[0], &raw);
    auto *ctx = static_cast<ForwardContext *>(raw);
    if (!ctx) return ThrowError(env, "Invalid forward handle");
    SshContext *ssh = UnwrapContext(env, args[1]);
    if (!ssh) return ThrowError(env, "Invalid SSH handle");
    auto *d = new StartForwardData();
    d->ctx = ctx;
    d->ssh = ssh;
    d->remoteHost = NapiGetString(env, args[2]);
    napi_get_value_int32(env, args[3], &d->remotePort);
    napi_get_value_int32(env, args[4], &d->localPort);
    bool allow = false;
    napi_get_value_bool(env, args[5], &allow);
    d->allowLan = allow;
    return NapiCreatePromiseWork(env, d, "ssh_start_forward", StartForwardExecute,
        StartForwardComplete, &d->deferred, &d->work);
}

// attachForward(forwardHandle, sshHandle) -> boolean (sync)
// Resumes a paused forward on a freshly connected SSH session.
napi_value NapiAttachForward(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc < 2) return ThrowError(env, "attachForward requires forward and ssh handles");
    void *raw = nullptr;
    napi_unwrap(env, args[0], &raw);
    auto *ctx = static_cast<ForwardContext *>(raw);
    if (!ctx) return ThrowError(env, "Invalid forward handle");
    SshContext *ssh = UnwrapContext(env, args[1]);
    if (!ssh) return ThrowError(env, "Invalid SSH handle");
    bool ok = false;
    if (!ctx->running.load() && !ctx->stopFlag.load() && ctx->listenFd >= 0) {
        if (ctx->pump.joinable()) ctx->pump.join();
        std::lock_guard<std::mutex> lk(ssh->ioMutex);
        if (ssh->session && ssh->state.load() == SshState::CONNECTED) {
            for (auto &c : ctx->clients) {
                c->ch = nullptr;
                c->opening = false;
                c->eofSent = false;
                c->remoteEof = false;
                c->drop = false;
                c->bytesSent = 0;
                c->bytesRead = 0;
                c->openStart = std::chrono::steady_clock::now();
            }
            {
                std::lock_guard<std::mutex> flk(ssh->forwardMutex);
                ssh->forwards.push_back(ctx);
            }
            ctx->owner = ssh;
            ctx->detachFlag.store(false);
            ctx->paused.store(false);
            ctx->running.store(true);
            ctx->pump = std::thread(PumpLoop, ctx);
            ok = true;
        }
    }
    napi_value result;
    napi_get_boolean(env, ok, &result);
    return result;
}

// stopForward(handle)
napi_value NapiStopForward(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc < 1) return ThrowError(env, "stopForward requires handle");
    void *raw = nullptr;
    napi_unwrap(env, args[0], &raw);
    auto *ctx = static_cast<ForwardContext *>(raw);
    if (ctx) FinalizeForward(ctx);
    napi_value undefined;
    napi_get_undefined(env, &undefined);
    return undefined;
}

// isForwardAlive(handle) -> boolean (sync)
napi_value NapiIsForwardAlive(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc < 1) return ThrowError(env, "isForwardAlive requires handle");
    void *raw = nullptr;
    napi_unwrap(env, args[0], &raw);
    auto *ctx = static_cast<ForwardContext *>(raw);
    bool alive = ctx != nullptr && ctx->running.load();
    napi_value result;
    napi_get_boolean(env, alive, &result);
    return result;
}

// isForwardPaused(handle) -> boolean (sync): listener kept, waiting for attach
napi_value NapiIsForwardPaused(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc < 1) return ThrowError(env, "isForwardPaused requires handle");
    void *raw = nullptr;
    napi_unwrap(env, args[0], &raw);
    auto *ctx = static_cast<ForwardContext *>(raw);
    bool paused = ctx != nullptr && ctx->paused.load() && !ctx->running.load();
    napi_value result;
    napi_get_boolean(env, paused, &result);
    return result;
}

// getForwardStats(handle) -> { sent, read, clients } (sync)
napi_value NapiGetForwardStats(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc < 1) return ThrowError(env, "getForwardStats requires handle");
    void *raw = nullptr;
    napi_unwrap(env, args[0], &raw);
    auto *ctx = static_cast<ForwardContext *>(raw);
    if (!ctx) return ThrowError(env, "Invalid forward handle");
    // Cumulative per-forward totals: closed ClientConns no longer contribute via
    // c->bytesSent/bytesRead, so read the atomics the pump thread accumulates.
    const uint64_t sent = ctx->totalSent.load(std::memory_order_relaxed);
    const uint64_t read = ctx->totalRead.load(std::memory_order_relaxed);
    int32_t clients = 0;
    {
        std::lock_guard<std::mutex> lk(ctx->clientsMutex);
        clients = (int32_t)ctx->clients.size();
    }
    napi_value result;
    napi_create_object(env, &result);
    napi_value vSent;
    napi_value vRead;
    napi_value vClients;
    napi_create_double(env, (double)sent, &vSent);
    napi_create_double(env, (double)read, &vRead);
    napi_create_int32(env, clients, &vClients);
    napi_set_named_property(env, result, "sent", vSent);
    napi_set_named_property(env, result, "read", vRead);
    napi_set_named_property(env, result, "clients", vClients);
    return result;
}

} // namespace

// Module-entry wrappers are declared without static; registration lives in ssh_napi.cpp.
napi_value NapiCreateForwardPublic(napi_env env, napi_callback_info info) {
    return NapiCreateForward(env, info);
}
napi_value NapiSetForwardListenerPublic(napi_env env, napi_callback_info info) {
    return NapiSetForwardListener(env, info);
}
napi_value NapiStartForwardPublic(napi_env env, napi_callback_info info) {
    return NapiStartForward(env, info);
}
napi_value NapiAttachForwardPublic(napi_env env, napi_callback_info info) {
    return NapiAttachForward(env, info);
}
napi_value NapiStopForwardPublic(napi_env env, napi_callback_info info) {
    return NapiStopForward(env, info);
}
napi_value NapiIsForwardAlivePublic(napi_env env, napi_callback_info info) {
    return NapiIsForwardAlive(env, info);
}
napi_value NapiIsForwardPausedPublic(napi_env env, napi_callback_info info) {
    return NapiIsForwardPaused(env, info);
}
napi_value NapiGetForwardStatsPublic(napi_env env, napi_callback_info info) {
    return NapiGetForwardStats(env, info);
}
