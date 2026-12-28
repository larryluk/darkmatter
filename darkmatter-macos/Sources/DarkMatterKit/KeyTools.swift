import Foundation
import CryptoKit
import Darwin

public struct KeyMaterial {
    public let privateKey: String
    public let publicKey: String
    public let fingerprint: String
    public let bits: Int
}

public enum KeyToolError: LocalizedError {
    case message(String)

    public var errorDescription: String? {
        switch self {
        case .message(let m): return m
        }
    }
}

public enum KeyTools {
    private static func makeTempDir() -> URL {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("dm-key-" + UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func inspect(publicKey: String, dir: URL) async -> (fingerprint: String, bits: Int)? {
        let path = dir.appendingPathComponent("inspect-" + UUID().uuidString + ".pub").path
        do {
            try publicKey.write(toFile: path, atomically: true, encoding: .utf8)
        } catch {
            return nil
        }
        defer { try? FileManager.default.removeItem(atPath: path) }
        let r = await ProcessRunner.run(executable: "/usr/bin/ssh-keygen", args: ["-lf", path], timeout: 15)
        guard r.status == 0 else { return nil }
        let parts = r.stdout.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 2, let bits = Int(parts[0]) else { return nil }
        let fp = String(parts[1])
        guard fp.hasPrefix("SHA256:") else { return nil }
        return (fp, bits)
    }

    public static func generate(bits: Int) async -> Result<KeyMaterial, KeyToolError> {
        guard [2048, 3072, 4096].contains(bits) else {
            return .failure(.message("密钥长度仅支持 2048、3072 或 4096 位"))
        }
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent("id_rsa").path
        let r = await ProcessRunner.run(
            executable: "/usr/bin/ssh-keygen",
            args: ["-q", "-t", "rsa", "-b", String(bits), "-N", "", "-C", "", "-m", "PEM", "-f", path],
            timeout: 90
        )
        guard r.status == 0,
              let priv = try? String(contentsOfFile: path, encoding: .utf8),
              let pub = try? String(contentsOfFile: path + ".pub", encoding: .utf8) else {
            return .failure(.message("密钥生成失败，请重试"))
        }
        let pubTrim = pub.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let info = await inspect(publicKey: pubTrim, dir: dir) else {
            return .failure(.message("密钥生成失败，请重试"))
        }
        return .success(KeyMaterial(
            privateKey: priv.trimmingCharacters(in: .whitespacesAndNewlines) + "\n",
            publicKey: pubTrim,
            fingerprint: info.fingerprint,
            bits: info.bits
        ))
    }

    public static func normalize(pem raw: String) async -> Result<KeyMaterial, KeyToolError> {
        let pem = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if pem.isEmpty { return .failure(.message("请粘贴私钥内容")) }
        if !pem.contains("PRIVATE KEY") {
            return .failure(.message("私钥导入失败，请检查私钥内容"))
        }
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent("private.pem").path
        do {
            try pem.write(toFile: path, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
        } catch {
            return .failure(.message("私钥导入失败，请检查私钥内容"))
        }
        let r = await ProcessRunner.run(
            executable: "/usr/bin/ssh-keygen",
            args: ["-y", "-f", path, "-P", ""],
            timeout: 15
        )
        guard r.status == 0 else {
            return .failure(.message("私钥导入失败，请检查私钥内容"))
        }
        let pubTrim = r.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard pubTrim.hasPrefix("ssh-rsa ") else {
            return .failure(.message("私钥导入失败，请使用 RSA 私钥"))
        }
        guard let info = await inspect(publicKey: pubTrim, dir: dir) else {
            return .failure(.message("私钥导入失败，请检查私钥内容"))
        }
        return .success(KeyMaterial(
            privateKey: pem + "\n",
            publicKey: pubTrim,
            fingerprint: info.fingerprint,
            bits: info.bits
        ))
    }
}


public enum DefaultKeys {
    public static let origin = "默认密钥"

    private struct Entry {
        let name: String
        let url: URL
        let size: Int64
        let mode: UInt16
        let mtime: timespec
    }

    private static func lstatEntry(_ path: String) -> (mode: UInt16, size: Int64, mtime: timespec)? {
        var st = stat()
        guard lstat(path, &st) == 0 else { return nil }
        return (UInt16(st.st_mode), Int64(st.st_size), st.st_mtimespec)
    }

    private static func listEntries(_ directory: URL) -> (exists: Bool, entries: [Entry]) {
        let dir = directory.standardizedFileURL
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue else {
            return (false, [])
        }
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else {
            return (true, [])
        }
        var entries: [Entry] = []
        for name in names where !name.hasPrefix(".") {
            let url = dir.appendingPathComponent(name)
            guard let st = lstatEntry(url.path) else { continue }
            entries.append(Entry(name: name, url: url, size: st.size, mode: st.mode, mtime: st.mtime))
        }
        entries.sort { $0.name < $1.name }
        return (true, entries)
    }

    public static func signature(directory: URL) -> String {
        let listing = listEntries(directory)
        if !listing.exists { return "missing:" + directory.standardizedFileURL.path }
        return listing.entries.map { e in
            "\(e.name)|\(e.size)|\(e.mtime.tv_sec).\(e.mtime.tv_nsec)|\(String(e.mode, radix: 8))"
        }.joined(separator: "\n")
    }

    private static func dateString(_ mtime: timespec) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(mtime.tv_sec))
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    private static func keyId(for absolutePath: String) -> String {
        let digest = SHA256.hash(data: Data(absolutePath.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "dk_" + String(hex.prefix(24))
    }

    private static func inspectPublic(_ publicKey: String) -> (bits: Int, fingerprint: String)? {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("dm-dk-" + UUID().uuidString, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            return nil
        }
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent("key.pub").path
        do {
            try publicKey.write(toFile: path, atomically: true, encoding: .utf8)
        } catch {
            return nil
        }
        let r = ProcessRunner.runSync(executable: "/usr/bin/ssh-keygen", args: ["-lf", path], timeout: 15)
        guard r.status == 0 else { return nil }
        let parts = r.stdout.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 2, let bits = Int(parts[0]) else { return nil }
        let fp = String(parts[1])
        guard fp.hasPrefix("SHA256:") else { return nil }
        return (bits, fp)
    }

    private static let allowedPrefixes = [
        "ssh-rsa ", "ssh-ed25519 ", "ecdsa-sha2-", "sk-ssh-", "sk-ecdsa-"
    ]

    private static func scanEntry(_ entry: Entry) -> KeyInfo? {
        guard !entry.name.hasSuffix(".pub") else { return nil }
        guard (entry.mode & 0o170000) == 0o100000 else { return nil }
        guard entry.size > 0, entry.size <= 131072 else { return nil }
        guard (entry.mode & 0o077) == 0 else { return nil }
        let path = entry.url.path
        guard let data = try? Data(contentsOf: entry.url),
              let text = String(data: data, encoding: .utf8),
              text.contains("PRIVATE KEY") else { return nil }
        let r = ProcessRunner.runSync(executable: "/usr/bin/ssh-keygen", args: ["-y", "-P", "", "-f", path], stdin: nil, timeout: 15)
        guard r.status == 0 else { return nil }
        let pub = r.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard allowedPrefixes.contains(where: { pub.hasPrefix($0) }) else { return nil }
        guard let info = inspectPublic(pub) else { return nil }
        return KeyInfo(
            id: keyId(for: path),
            name: entry.name,
            bits: info.bits,
            origin: origin,
            date: dateString(entry.mtime),
            fingerprint: info.fingerprint,
            publicKey: pub,
            path: path
        )
    }

    public static func scan(directory: URL) -> [KeyInfo] {
        let listing = listEntries(directory)
        guard listing.exists else { return [] }
        var seen = Set<String>()
        var out: [KeyInfo] = []
        for entry in listing.entries {
            guard let info = scanEntry(entry) else { continue }
            if seen.insert(info.fingerprint).inserted {
                out.append(info)
            }
        }
        out.sort { $0.name < $1.name }
        return out
    }
}

public enum PemFileReader {
    public static let maxBytes = 131072

    public static func read(url: URL) -> PemPickResult {
        let name = url.lastPathComponent
        do {
            let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
            let size = (attrs[.size] as? NSNumber)?.intValue ?? 0
            if size <= 0 { return PemPickResult(cancelled: false, error: "选中的文件内容为空") }
            if size > maxBytes { return PemPickResult(cancelled: false, error: "私钥文件过大，请选择 128 KB 以内的 PEM 文件") }
            let data = try Data(contentsOf: url)
            if data.isEmpty { return PemPickResult(cancelled: false, error: "选中的文件内容为空") }
            if data.contains(0) { return PemPickResult(cancelled: false, error: "选中的不是文本格式的私钥文件") }
            guard let text = String(data: data, encoding: .utf8),
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return PemPickResult(cancelled: false, error: "选中的不是文本格式的私钥文件")
            }
            var base = name
            if base.lowercased().hasSuffix(".pem") { base = String(base.dropLast(4)) }
            return PemPickResult(cancelled: false, name: base, pem: text.trimmingCharacters(in: .whitespacesAndNewlines))
        } catch {
            return PemPickResult(cancelled: false, error: "无法读取选中的文件，请重试")
        }
    }
}
