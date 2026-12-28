import Foundation

public final class StateStore {
    public let directory: URL
    public var stateURL: URL { directory.appendingPathComponent("state.json") }
    public var backupURL: URL { directory.appendingPathComponent("state.json.bak") }
    public var knownHostsURL: URL { directory.appendingPathComponent("known_hosts") }
    public var askpassURL: URL { directory.appendingPathComponent("askpass.sh") }

    public init(directory: URL? = nil) {
        if let directory {
            self.directory = directory
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
            self.directory = base.appendingPathComponent("DarkMatter", isDirectory: true)
        }
    }

    public func ensureDirectory() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    public func load() -> PersistedState? {
        if let s = read(stateURL) { return s }
        if let s = read(backupURL) { return s }
        return nil
    }

    private func read(_ url: URL) -> PersistedState? {
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
        return try? JSONDecoder().decode(PersistedState.self, from: data)
    }

    public func save(_ state: PersistedState) {
        ensureDirectory()
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? enc.encode(state) else { return }
        let fm = FileManager.default
        if fm.fileExists(atPath: stateURL.path), let old = try? Data(contentsOf: stateURL) {
            try? old.write(to: backupURL, options: .atomic)
        }
        try? data.write(to: stateURL, options: .atomic)
    }
}
