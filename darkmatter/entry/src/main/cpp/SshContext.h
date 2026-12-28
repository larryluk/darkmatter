#pragma once

#include <libssh2.h>
#include <libssh2_sftp.h>
#include <string>
#include <thread>
#include <atomic>
#include <napi/native_api.h>
#include <sys/socket.h>
#include <unistd.h>
#include <unordered_map>
#include <mutex>
#include <vector>
#include <chrono>

// SSH connection state machine
enum class SshState {
    IDLE,
    CONNECTING,
    CONNECTED,
    ERROR,
    CLOSED
};

struct ForwardContext;
struct SshContext;

// Implemented in ssh_napi_forward.cpp: detaches every forward attached to this
// session (joins their pump threads). Local listeners stay bound so a later
// attachForward() can resume them on a new session before this one is freed.
void DetachAllForwards(SshContext *ctx);

// SSH context: bound to an ArkTS object via napi_wrap
struct SshContext {
    // Socket
    int sockfd = -1;

    // libssh2 handles
    LIBSSH2_SESSION *session = nullptr;
    LIBSSH2_CHANNEL *channel = nullptr;
    LIBSSH2_SFTP *sftp = nullptr;

    // SFTP open file handles map
    std::unordered_map<int, LIBSSH2_SFTP_HANDLE*> openFiles;
    int nextFd = 1;

    // State
    std::atomic<SshState> state{SshState::IDLE};
    std::string lastError;

    // Background read thread for interactive shell
    std::thread readThread;
    std::atomic<bool> stopReading{false};

    // N-API threadsafe function for cross-thread data delivery
    napi_threadsafe_function tsfn = nullptr;

    // Serializes control-session operations across N-API worker threads
    std::mutex ioMutex;

    // Background keepalive thread for the control session
    std::thread keepaliveThread;
    std::atomic<bool> stopKeepalive{false};
    int keepaliveInterval = 30;

    // Forwards (direct-tcpip tunnels) attached to this session
    std::mutex forwardMutex;
    std::vector<ForwardContext*> forwards;

    // Cleanup all resources in a safe order
    void cleanup() {
        // 0. Stop the keepalive thread before taking ioMutex (it may hold it)
        stopKeepalive = true;
        if (keepaliveThread.joinable()) {
            keepaliveThread.join();
        }
        // Mark the session unusable before detaching forwards so no new
        // forward/probe can attach while we tear down.
        state = SshState::CLOSED;
        // 1. Signal the read thread to stop and wait for it (it takes
        //    ioMutex per read, so join before holding ioMutex)
        stopReading = true;
        if (readThread.joinable()) {
            readThread.join();
        }
        // 2. Stop all forwards sharing this session (joins pump threads)
        DetachAllForwards(this);
        std::lock_guard<std::mutex> lock(ioMutex);

        // 3. If the session is in non-blocking mode, switch back to blocking
        //    so that cleanup calls don't return EAGAIN
        if (session) {
            libssh2_session_set_blocking(session, 1);
        }

        // 4. Close SFTP subsystem and any open files
        for (auto& pair : openFiles) {
            if (pair.second) libssh2_sftp_close(pair.second);
        }
        openFiles.clear();

        if (sftp) {
            libssh2_sftp_shutdown(sftp);
            sftp = nullptr;
        }

        // 5. Close channel
        if (channel) {
            libssh2_channel_close(channel);
            libssh2_channel_free(channel);
            channel = nullptr;
        }

        // 6. Disconnect and free session
        if (session) {
            libssh2_session_disconnect(session, "Normal shutdown");
            libssh2_session_free(session);
            session = nullptr;
        }

        // 7. Close socket
        if (sockfd >= 0) {
            close(sockfd);
            sockfd = -1;
        }

        // 8. Release threadsafe function
        if (tsfn) {
            napi_release_threadsafe_function(tsfn, napi_tsfn_abort);
            tsfn = nullptr;
        }
    }

    ~SshContext() {
        cleanup();
    }
};
