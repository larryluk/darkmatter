import Foundation

public enum AppCleanup {
    public static func killStale(uid: uid_t = getuid()) {
        let u = String(uid)
        _ = ProcessRunner.runSync(executable: "/usr/bin/pkill", args: ["-f", "ssh -M -N -T -S /tmp/dm-" + u + "-"], timeout: 3)
        _ = ProcessRunner.runSync(executable: "/usr/bin/pkill", args: ["-f", "ssh-agent -D -a /tmp/dm-agent-" + u + "-app.sock"], timeout: 3)
        try? FileManager.default.removeItem(atPath: "/tmp/dm-agent-" + u + "-app.sock")
        if let files = try? FileManager.default.contentsOfDirectory(atPath: "/tmp") {
            for f in files where f.hasPrefix("dm-" + u + "-") && f.hasSuffix(".sock") {
                try? FileManager.default.removeItem(atPath: "/tmp/" + f)
            }
        }
    }
}
