/**
 * ssh_napi_scan.cpp — ProbeHostKey / ProbeHostKeyBatch: read-only SSH host key
 * fingerprint probes (handshake only, no authentication, no known_hosts writes).
 *
 * Each probe creates a temporary libssh2 session, reads the server host key hash
 * and closes everything. Batch probes fan out over OS threads so a /24 scan is not
 * limited by the N-API async-work thread pool.
 */

#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <poll.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/time.h>
#include <cstdint>
#include <cerrno>
#include <cstring>
#include <string>
#include <vector>
#include <thread>
#include <atomic>

#include "napi_helpers.h"

namespace {

struct ProbeHostKeyData {
    std::string host;
    int port = 22;
    int timeoutMs = 1000;
    std::string fingerprint;
    napi_deferred deferred = nullptr;
    napi_async_work work = nullptr;
};

struct ProbeHostKeyBatchData {
    std::vector<std::string> hosts;
    int port = 22;
    int timeoutMs = 1000;
    int concurrency = 48;
    std::string output; // one "ip\tfp" line per discovered host
    napi_deferred deferred = nullptr;
    napi_async_work work = nullptr;
};

// Same encoding as GetHostKeyFingerprint (ssh_napi.cpp): Base64 of the 32-byte
// SHA-256 host key hash, so the value matches the saved hostKeyFingerprint.
std::string Base64Sha256(const unsigned char *src) {
    static const char b64[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    char out[45];
    int j = 0;
    for (int i = 0; i < 32; i += 3) {
        int remaining = 32 - i;
        unsigned int n = ((unsigned int)src[i]) << 16;
        if (remaining > 1) n |= ((unsigned int)src[i + 1]) << 8;
        if (remaining > 2) n |= (unsigned int)src[i + 2];
        out[j++] = b64[(n >> 18) & 0x3F];
        out[j++] = b64[(n >> 12) & 0x3F];
        out[j++] = (remaining > 1) ? b64[(n >> 6) & 0x3F] : '=';
        out[j++] = (remaining > 2) ? b64[n & 0x3F] : '=';
    }
    out[j] = '\0';
    return std::string(out, j);
}

bool ConnectWithTimeout(const struct sockaddr_in &addr, int timeoutMs, int *outFd) {
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) {
        return false;
    }
    int flags = fcntl(fd, F_GETFL, 0);
    if (flags < 0 || fcntl(fd, F_SETFL, flags | O_NONBLOCK) < 0) {
        close(fd);
        return false;
    }
    int rc = ::connect(fd, reinterpret_cast<const struct sockaddr *>(&addr), sizeof(addr));
    if (rc != 0 && errno != EINPROGRESS && errno != EWOULDBLOCK) {
        close(fd);
        return false;
    }
    if (rc != 0) {
        struct pollfd pfd;
        pfd.fd = fd;
        pfd.events = POLLOUT;
        pfd.revents = 0;
        int pr = poll(&pfd, 1, timeoutMs);
        if (pr <= 0) {
            close(fd);
            return false;
        }
        int soErr = 0;
        socklen_t len = sizeof(soErr);
        if (getsockopt(fd, SOL_SOCKET, SO_ERROR, &soErr, &len) != 0 || soErr != 0) {
            close(fd);
            return false;
        }
    }
    if (fcntl(fd, F_SETFL, flags) < 0) {
        close(fd);
        return false;
    }
    struct timeval tv;
    tv.tv_sec = timeoutMs / 1000;
    tv.tv_usec = (timeoutMs % 1000) * 1000;
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));
    *outFd = fd;
    return true;
}

std::string ProbeOneHost(const std::string &host, int port, int timeoutMs) {
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_port = htons(static_cast<uint16_t>(port));
    if (inet_pton(AF_INET, host.c_str(), &addr.sin_addr) != 1) {
        return "";
    }
    int fd = -1;
    if (!ConnectWithTimeout(addr, timeoutMs, &fd)) {
        return "";
    }
    std::string fingerprint;
    LIBSSH2_SESSION *session = libssh2_session_init();
    if (session) {
        libssh2_session_set_blocking(session, 1);
        libssh2_session_set_timeout(session, timeoutMs);
        if (libssh2_session_handshake(session, fd) == 0) {
            const char *hash = libssh2_hostkey_hash(session, LIBSSH2_HOSTKEY_HASH_SHA256);
            if (hash) {
                fingerprint = Base64Sha256(reinterpret_cast<const unsigned char *>(hash));
            }
        }
        libssh2_session_free(session);
    }
    close(fd);
    return fingerprint;
}

void ProbeHostKeyExecute(napi_env /*env*/, void *data) {
    auto *d = static_cast<ProbeHostKeyData *>(data);
    d->fingerprint = ProbeOneHost(d->host, d->port, d->timeoutMs);
}

void ProbeHostKeyComplete(napi_env env, napi_status /*status*/, void *data) {
    auto *d = static_cast<ProbeHostKeyData *>(data);
    NapiResolveString(env, d->deferred, d->fingerprint);
    napi_delete_async_work(env, d->work);
    delete d;
}

void ProbeHostKeyBatchExecute(napi_env /*env*/, void *data) {
    auto *d = static_cast<ProbeHostKeyBatchData *>(data);
    const size_t count = d->hosts.size();
    if (count == 0) {
        return;
    }
    int threads = d->concurrency;
    if (threads < 1) threads = 1;
    if (threads > 64) threads = 64;
    if (static_cast<size_t>(threads) > count) threads = static_cast<int>(count);

    std::vector<std::string> results(count);
    std::atomic<size_t> next(0);
    auto worker = [&]() {
        for (;;) {
            size_t idx = next.fetch_add(1);
            if (idx >= count) {
                break;
            }
            results[idx] = ProbeOneHost(d->hosts[idx], d->port, d->timeoutMs);
        }
    };
    std::vector<std::thread> pool;
    pool.reserve(static_cast<size_t>(threads));
    for (int i = 0; i < threads; i++) {
        pool.emplace_back(worker);
    }
    for (auto &t : pool) {
        t.join();
    }
    std::string out;
    for (size_t i = 0; i < count; i++) {
        if (results[i].empty()) {
            continue;
        }
        out += d->hosts[i];
        out += '\t';
        out += results[i];
        out += '\n';
    }
    d->output.swap(out);
}

void ProbeHostKeyBatchComplete(napi_env env, napi_status /*status*/, void *data) {
    auto *d = static_cast<ProbeHostKeyBatchData *>(data);
    NapiResolveString(env, d->deferred, d->output);
    napi_delete_async_work(env, d->work);
    delete d;
}

} // namespace

// ===================================================================
// probeHostKey(host, port, [timeoutMs]) -> Promise<string>
// ===================================================================
napi_value NapiProbeHostKey(napi_env env, napi_callback_info info) {
    size_t argc = 3;
    napi_value args[3];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc < 2) {
        return ThrowError(env, "probeHostKey requires 2 arguments: host, port");
    }
    auto *d = new ProbeHostKeyData();
    d->host = NapiGetString(env, args[0]);
    int32_t port = 22;
    napi_get_value_int32(env, args[1], &port);
    d->port = port;
    if (argc >= 3) {
        d->timeoutMs = NapiGetOptionalInt(env, args[2], 1000);
    }
    if (d->timeoutMs <= 0) {
        d->timeoutMs = 1000;
    }
    return NapiCreatePromiseWork(env, d, "ssh_probe_hostkey",
                                 ProbeHostKeyExecute, ProbeHostKeyComplete,
                                 &d->deferred, &d->work);
}

// ===================================================================
// probeHostKeyBatch(hosts, port, [timeoutMs], [concurrency]) -> Promise<string>
// Resolves "ip\tfp\n" lines for hosts whose host key could be read.
// ===================================================================
napi_value NapiProbeHostKeyBatch(napi_env env, napi_callback_info info) {
    size_t argc = 4;
    napi_value args[4];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc < 2) {
        return ThrowError(env, "probeHostKeyBatch requires 2 arguments: hosts, port");
    }
    bool isArray = false;
    napi_is_array(env, args[0], &isArray);
    if (!isArray) {
        return ThrowError(env, "probeHostKeyBatch hosts must be an array");
    }
    uint32_t len = 0;
    napi_get_array_length(env, args[0], &len);
    auto *d = new ProbeHostKeyBatchData();
    d->hosts.reserve(len);
    for (uint32_t i = 0; i < len; i++) {
        napi_value v;
        if (napi_get_element(env, args[0], i, &v) == napi_ok) {
            d->hosts.push_back(NapiGetString(env, v));
        }
    }
    int32_t port = 22;
    napi_get_value_int32(env, args[1], &port);
    d->port = port;
    if (argc >= 3) {
        d->timeoutMs = NapiGetOptionalInt(env, args[2], 1000);
    }
    if (d->timeoutMs <= 0) {
        d->timeoutMs = 1000;
    }
    if (argc >= 4) {
        d->concurrency = NapiGetOptionalInt(env, args[3], 48);
    }
    if (d->concurrency <= 0) {
        d->concurrency = 48;
    }
    return NapiCreatePromiseWork(env, d, "ssh_probe_hostkey_batch",
                                 ProbeHostKeyBatchExecute, ProbeHostKeyBatchComplete,
                                 &d->deferred, &d->work);
}
