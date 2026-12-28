import Foundation
import CryptoKit

/// 更新清单（update.json）的平台项。
public struct UpdatePlatformInfo: Codable, Equatable {
    public var version: String?
    public var url: String?
    public var size: Int64?
    public var sha256: String?
    public var versionCode: Int?

    public init(version: String? = nil, url: String? = nil, size: Int64? = nil, sha256: String? = nil, versionCode: Int? = nil) {
        self.version = version
        self.url = url
        self.size = size
        self.sha256 = sha256
        self.versionCode = versionCode
    }
}

/// 更新清单（update.json）根结构。
public struct UpdateManifest: Codable, Equatable {
    public var version: String?
    public var notes: String?
    public var releasedAt: String?
    public var platforms: [String: UpdatePlatformInfo]?

    public init(version: String? = nil, notes: String? = nil, releasedAt: String? = nil,
                platforms: [String: UpdatePlatformInfo]? = nil) {
        self.version = version
        self.notes = notes
        self.releasedAt = releasedAt
        self.platforms = platforms
    }
}

/// 推送给 UI 的更新状态（字段与共享契约一致，另附 installing）。
public struct UpdateState: Codable, Equatable {
    public var currentVersion: String
    public var ready: Bool
    public var version: String
    public var notes: String
    public var checking: Bool
    public var downloading: Bool
    public var installing: Bool
    public var error: String

    public init(currentVersion: String, ready: Bool = false, version: String = "", notes: String = "",
                checking: Bool = false, downloading: Bool = false, installing: Bool = false, error: String = "") {
        self.currentVersion = currentVersion
        self.ready = ready
        self.version = version
        self.notes = notes
        self.checking = checking
        self.downloading = downloading
        self.installing = installing
        self.error = error
    }
}

/// 持久化到应用数据目录 update-state.json 的内容。
public struct UpdatePersistedState: Codable, Equatable {
    public var lastCheckAt: Int64
    public var readyVersion: String
    public var readyFile: String
    public var notes: String
    public var readySha256: String
    public var readySize: Int64

    public init(lastCheckAt: Int64 = 0, readyVersion: String = "", readyFile: String = "", notes: String = "",
                readySha256: String = "", readySize: Int64 = 0) {
        self.lastCheckAt = lastCheckAt
        self.readyVersion = readyVersion
        self.readyFile = readyFile
        self.notes = notes
        self.readySha256 = readySha256
        self.readySize = readySize
    }

    enum CodingKeys: String, CodingKey {
        case lastCheckAt, readyVersion, readyFile, notes, readySha256, readySize
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        lastCheckAt = (try? c.decode(Int64.self, forKey: .lastCheckAt)) ?? 0
        readyVersion = (try? c.decode(String.self, forKey: .readyVersion)) ?? ""
        readyFile = (try? c.decode(String.self, forKey: .readyFile)) ?? ""
        notes = (try? c.decode(String.self, forKey: .notes)) ?? ""
        readySha256 = (try? c.decode(String.self, forKey: .readySha256)) ?? ""
        readySize = (try? c.decode(Int64.self, forKey: .readySize)) ?? 0
    }
}

/// 语义化数字版本比较：1.1.10 > 1.1.9，1.2 > 1.1.6。
public enum UpdateVersion {
    public static func compare(_ a: String, _ b: String) -> Int {
        let pa = parts(a)
        let pb = parts(b)
        let n = max(pa.count, pb.count)
        for i in 0..<n {
            let x = i < pa.count ? pa[i] : 0
            let y = i < pb.count ? pb[i] : 0
            if x != y { return x < y ? -1 : 1 }
        }
        return 0
    }

    static func parts(_ raw: String) -> [Int] {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while let f = s.first, f == "v" || f == "V" { s.removeFirst() }
        return s.split(separator: ".").map { part in
            let digits = part.prefix(while: { $0.isNumber })
            return Int(digits) ?? 0
        }
    }
}

enum UpdateFetchError: Error {
    case badResponse
    case httpStatus(Int)
}

/// 应用内更新管理器（macOS）。
/// - 读取 / 写入应用数据目录的 update-state.json
/// - 每天最多自动检查一次（本地日历日）
/// - 静默下载到 updates/，校验 size + sha256 后才置 ready
@MainActor
public final class UpdateManager {
    public static let defaultManifestURL = "https://github.com/larryluk/darkmatter/releases/latest/download/update.json"
    public static let envManifestKey = "DM_UPDATE_MANIFEST_URL"

    public let directory: URL
    public let currentVersion: String
    public let manifestURL: URL
    public let updatesDirectory: URL
    public private(set) var state: UpdateState
    public private(set) var persisted: UpdatePersistedState
    public var onStateChange: ((UpdateState) -> Void)?
    public var onToast: ((String) -> Void)?

    private var checkingInFlight = false
    private var checkTask: Task<Void, Never>?

    public var stateFileURL: URL { directory.appendingPathComponent("update-state.json") }

    public init(directory: URL, currentVersion: String, manifestURL: URL? = nil,
                environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.directory = directory
        self.currentVersion = currentVersion
        let envURL = environment[UpdateManager.envManifestKey]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if let manifestURL {
            self.manifestURL = manifestURL
        } else if !envURL.isEmpty, let u = URL(string: envURL) {
            self.manifestURL = u
        } else {
            self.manifestURL = URL(string: UpdateManager.defaultManifestURL)!
        }
        self.updatesDirectory = directory.appendingPathComponent("updates", isDirectory: true)
        self.state = UpdateState(currentVersion: currentVersion)
        self.persisted = UpdatePersistedState()
        self.persisted = self.loadPersisted()
    }

    // MARK: - 持久化

    public func loadPersisted() -> UpdatePersistedState {
        guard let data = try? Data(contentsOf: stateFileURL), !data.isEmpty else { return UpdatePersistedState() }
        return (try? JSONDecoder().decode(UpdatePersistedState.self, from: data)) ?? UpdatePersistedState()
    }

    public func savePersisted() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? enc.encode(persisted) else { return }
        try? data.write(to: stateFileURL, options: .atomic)
    }

    // MARK: - 启动恢复与每日自动检查

    /// 启动时恢复已持久化的 ready 状态；若当前版本已 >= readyVersion、文件缺失或校验失败则清理。
    public func restoreOnStartup() {
        persisted = loadPersisted()
        state.currentVersion = currentVersion
        state.checking = false
        state.downloading = false
        state.installing = false
        cleanupPartFiles()
        if persisted.readyVersion.isEmpty {
            state.ready = false
            state.version = ""
            state.notes = ""
            notify()
            return
        }
        if UpdateVersion.compare(currentVersion, persisted.readyVersion) >= 0 {
            clearReady(persist: true)
            notify()
            return
        }
        if let fileURL = resolveReadyFile(), verifyReadyFile(persisted, at: fileURL) {
            state.ready = true
            state.version = persisted.readyVersion
            state.notes = persisted.notes
        } else {
            clearReady(persist: true)
        }
        notify()
    }

    /// 启动时后台触发：若今天已经检查过则跳过。
    public func autoCheckIfNeeded(now: Date = Date()) {
        if persisted.lastCheckAt > 0, UpdateManager.isSameLocalDay(persisted.lastCheckAt, now) { return }
        checkNow(manual: false)
    }

    public static func isSameLocalDay(_ timestamp: Int64, _ now: Date = Date(), calendar: Calendar = .current) -> Bool {
        if timestamp <= 0 { return false }
        return calendar.isDate(Date(timeIntervalSince1970: TimeInterval(timestamp)), inSameDayAs: now)
    }

    // MARK: - 检查与下载

    /// 手动检查（不受当天限制）；启动自动检查也走这里。
    public func checkNow(manual: Bool = true) {
        if checkingInFlight || state.installing { return }
        checkingInFlight = true
        state.checking = true
        state.downloading = false
        state.error = ""
        notify()
        checkTask = Task { [weak self] in
            await self?.performCheck(manual: manual)
        }
    }

    /// 执行一次完整的检查/下载流程（测试可直接 await）。
    public func performCheck(manual: Bool) async {
        if !checkingInFlight {
            checkingInFlight = true
            state.checking = true
            state.downloading = false
            state.error = ""
            notify()
        }

        // 1. 拉取清单
        let manifestData: Data
        do {
            manifestData = try await UpdateManager.fetchData(from: manifestURL, cacheBust: true, userAgent: "DarkMatter/" + currentVersion).data
        } catch {
            persisted.lastCheckAt = UpdateManager.nowSeconds()
            savePersisted()
            finishCheck(error: "检查更新失败，请稍后重试")
            return
        }
        let manifest: UpdateManifest
        do {
            manifest = try JSONDecoder().decode(UpdateManifest.self, from: manifestData)
        } catch {
            persisted.lastCheckAt = UpdateManager.nowSeconds()
            savePersisted()
            finishCheck(error: "更新清单格式错误")
            return
        }
        guard let platform = manifest.platforms?["macos"],
              let remoteVersion = (platform.version ?? manifest.version)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !remoteVersion.isEmpty else {
            persisted.lastCheckAt = UpdateManager.nowSeconds()
            savePersisted()
            finishCheck(error: "更新清单缺少 macOS 版本信息")
            return
        }
        persisted.lastCheckAt = UpdateManager.nowSeconds()

        // 2. 版本比较
        if UpdateVersion.compare(currentVersion, remoteVersion) >= 0 {
            clearReady(persist: false)
            savePersisted()
            finishCheck()
            if manual { onToast?("当前已是最新版本") }
            return
        }

        let notes = (manifest.notes ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        // 已下载同一版本且校验通过：直接保持 ready
        if persisted.readyVersion == remoteVersion, let existing = resolveReadyFile(), verifyReadyFile(persisted, at: existing) {
            state.ready = true
            state.version = remoteVersion
            state.notes = persisted.notes.isEmpty ? notes : persisted.notes
            savePersisted()
            finishCheck()
            return
        }

        // 3. 静默下载
        state.checking = false
        state.downloading = true
        state.error = ""
        notify()

        guard let urlString = platform.url?.trimmingCharacters(in: .whitespacesAndNewlines),
              let downloadURL = URL(string: urlString),
              let scheme = downloadURL.scheme?.lowercased(),
              scheme == "https" || scheme == "http" || scheme == "file" else {
            failDownload("更新包地址无效", persist: true)
            return
        }
        let expectedSha = (platform.sha256 ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard expectedSha.count == 64, expectedSha.allSatisfy({ $0.isHexDigit }) else {
            failDownload("更新包校验信息缺失", persist: true)
            return
        }
        let expectedSize = platform.size ?? 0

        let fetched: (data: Data, finalURL: URL)
        do {
            fetched = try await UpdateManager.fetchData(from: downloadURL, cacheBust: false, userAgent: "DarkMatter/" + currentVersion)
        } catch {
            failDownload("下载更新失败，请稍后重试", persist: true)
            return
        }
        let downloaded = fetched.data

        if expectedSize > 0 && Int64(downloaded.count) != expectedSize {
            failDownload("更新包大小校验失败", persist: true)
            return
        }
        let actualSha = UpdateManager.sha256Hex(downloaded)
        if actualSha != expectedSha {
            failDownload("更新包校验失败", persist: true)
            return
        }

        // 4. 写入 updates/（先 .part 再 rename）
        let fm = FileManager.default
        let filename = UpdateManager.safeFilename(fetched.finalURL.lastPathComponent)
        let finalURL = updatesDirectory.appendingPathComponent(filename)
        let partURL = updatesDirectory.appendingPathComponent(filename + ".part")
        do {
            try fm.createDirectory(at: updatesDirectory, withIntermediateDirectories: true)
            try? fm.removeItem(at: partURL)
            try downloaded.write(to: partURL, options: .atomic)
            if fm.fileExists(atPath: finalURL.path) { try fm.removeItem(at: finalURL) }
            try fm.moveItem(at: partURL, to: finalURL)
        } catch {
            try? fm.removeItem(at: partURL)
            failDownload("保存更新包失败", persist: true)
            return
        }

        // 5. 校验通过后才置 ready 并持久化
        persisted.readyVersion = remoteVersion
        persisted.readyFile = finalURL.path
        persisted.notes = notes
        persisted.readySha256 = expectedSha
        persisted.readySize = Int64(downloaded.count)
        savePersisted()
        state.ready = true
        state.version = remoteVersion
        state.notes = notes
        state.installing = false
        finishCheck()
    }

    private func finishCheck(error: String? = nil) {
        checkingInFlight = false
        state.checking = false
        state.downloading = false
        state.error = error ?? ""
        notify()
    }

    private func failDownload(_ message: String, persist: Bool) {
        clearReady(persist: persist)
        finishCheck(error: message)
    }

    // MARK: - 安装辅助

    public func markInstalling() {
        state.installing = true
        notify()
    }

    public func markInstallFailed() {
        state.installing = false
        notify()
    }

    /// 当前 ready 的本地 zip 路径（存在且已 ready）。
    public var readyFileURL: URL? {
        guard state.ready, let url = resolveReadyFile(), FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    // MARK: - 内部

    private func notify() {
        onStateChange?(state)
    }

    private func resolveReadyFile() -> URL? {
        let path = persisted.readyFile.trimmingCharacters(in: .whitespacesAndNewlines)
        if path.isEmpty { return nil }
        if path.hasPrefix("/") { return URL(fileURLWithPath: path) }
        return directory.appendingPathComponent(path)
    }

    private func verifyReadyFile(_ p: UpdatePersistedState, at url: URL) -> Bool {
        guard let data = try? Data(contentsOf: url) else { return false }
        if p.readySize > 0 && Int64(data.count) != p.readySize { return false }
        let sha = p.readySha256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard sha.count == 64 else { return false }
        return UpdateManager.sha256Hex(data) == sha
    }

    private func clearReady(persist: Bool) {
        if let url = resolveReadyFile(), FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.removeItem(at: url)
        }
        cleanupPartFiles()
        persisted.readyVersion = ""
        persisted.readyFile = ""
        persisted.notes = ""
        persisted.readySha256 = ""
        persisted.readySize = 0
        state.ready = false
        state.version = ""
        state.notes = ""
        if persist { savePersisted() }
    }

    private func cleanupPartFiles() {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: updatesDirectory, includingPropertiesForKeys: nil) else { return }
        for item in items where item.pathExtension == "part" {
            try? fm.removeItem(at: item)
        }
    }

    // MARK: - 工具

    public static func nowSeconds() -> Int64 {
        return Int64(Date().timeIntervalSince1970)
    }

    public static func sha256Hex(_ data: Data) -> String {
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func safeFilename(_ raw: String) -> String {
        let name = raw.replacingOccurrences(of: "/", with: "_").trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty || name == "." || name == ".." { return "DarkMatter-update.zip" }
        return name
    }

    /// 拉取清单/更新包：带防缓存参数（?t=<epochMs>）与 Cache-Control: no-cache；URLSession 默认跟随 302 重定向；支持 file:// 以便离线自测。
    /// 返回数据与最终 URL（跟随重定向后的地址，用于推导下载文件名）。
    public static func fetchData(from url: URL, cacheBust: Bool, userAgent: String) async throws -> (data: Data, finalURL: URL) {
        if url.isFileURL {
            return (try Data(contentsOf: url), url)
        }
        var finalURL = url
        if cacheBust, var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            var items = comps.queryItems ?? []
            items.append(URLQueryItem(name: "t", value: String(Int(Date().timeIntervalSince1970 * 1000))))
            comps.queryItems = items
            if let u = comps.url { finalURL = u }
        }
        var req = URLRequest(url: finalURL)
        req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        req.timeoutInterval = 30
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        req.setValue("no-store", forHTTPHeaderField: "Pragma")
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let config = URLSessionConfiguration.ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw UpdateFetchError.badResponse }
        guard (200..<300).contains(http.statusCode) else { throw UpdateFetchError.httpStatus(http.statusCode) }
        return (data, http.url ?? finalURL)
    }
}
