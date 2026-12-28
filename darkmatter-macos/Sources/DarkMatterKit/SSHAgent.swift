import Foundation
import Darwin

public final class SSHAgent {
    public let socketPath: String
    private var process: LiveProcess?
    private let lock = NSLock()

    public init(socketPath: String? = nil) {
        if let socketPath {
            self.socketPath = socketPath
        } else {
            self.socketPath = "/tmp/dm-agent-" + String(getuid()) + ".sock"
        }
    }

    public func ensureStarted() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if let p = process, p.isRunning, FileManager.default.fileExists(atPath: socketPath) { return true }
        process?.terminate()
        process = nil
        try? FileManager.default.removeItem(atPath: socketPath)
        do {
            let p = try LiveProcess(executable: "/usr/bin/ssh-agent", args: ["-D", "-a", socketPath], label: "ssh-agent")
            try p.start()
            for _ in 0..<50 {
                if FileManager.default.fileExists(atPath: socketPath) {
                    process = p
                    return true
                }
                usleep(40_000)
            }
            p.terminate()
        } catch {
        }
        return false
    }

    public func addKey(_ pem: String) async -> Bool {
        guard ensureStarted() else { return false }
        let text = pem.hasSuffix("\n") ? pem : pem + "\n"
        let r = await ProcessRunner.run(
            executable: "/usr/bin/ssh-add",
            args: ["-"],
            env: ["SSH_AUTH_SOCK": socketPath, "SSH_ASKPASS_REQUIRE": "never"],
            stdin: text,
            timeout: 15
        )
        return r.status == 0
    }

    public func removeAll() async {
        guard ensureStarted() else { return }
        _ = await ProcessRunner.run(
            executable: "/usr/bin/ssh-add",
            args: ["-D"],
            env: ["SSH_AUTH_SOCK": socketPath],
            timeout: 10
        )
    }

    public func shutdown() {
        lock.lock()
        defer { lock.unlock() }
        process?.terminate()
        process = nil
        try? FileManager.default.removeItem(atPath: socketPath)
    }
}
