import Foundation

public struct ProcessResult {
    public let status: Int32
    public let stdout: String
    public let stderr: String
}

final class DataBox {
    var data = Data()
}

public enum ProcessRunner {
    public static func run(executable: String, args: [String], env: [String: String]? = nil,
                           stdin: String? = nil, timeout: TimeInterval = 20) async -> ProcessResult {
        return await withCheckedContinuation { (cont: CheckedContinuation<ProcessResult, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                cont.resume(returning: runSyncImpl(executable: executable, args: args, env: env, stdin: stdin, timeout: timeout))
            }
        }
    }

    public static func runSync(executable: String, args: [String], env: [String: String]? = nil,
                               stdin: String? = nil, timeout: TimeInterval = 5) -> ProcessResult {
        return runSyncImpl(executable: executable, args: args, env: env, stdin: stdin, timeout: timeout)
    }

    private static func runSyncImpl(executable: String, args: [String], env: [String: String]?,
                                    stdin: String?, timeout: TimeInterval) -> ProcessResult {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: executable)
        p.arguments = args
        var environment = ProcessInfo.processInfo.environment
        if let env { for (k, v) in env { environment[k] = v } }
        p.environment = environment
        let outPipe = Pipe()
        let errPipe = Pipe()
        let inPipe = Pipe()
        p.standardOutput = outPipe
        p.standardError = errPipe
        p.standardInput = inPipe
        do {
            try p.run()
        } catch {
            return ProcessResult(status: -1, stdout: "", stderr: "无法启动进程：" + error.localizedDescription)
        }
        if let stdin, let data = stdin.data(using: .utf8) {
            inPipe.fileHandleForWriting.write(data)
        }
        try? inPipe.fileHandleForWriting.close()
        let outBox = DataBox()
        let errBox = DataBox()
        let readGroup = DispatchGroup()
        DispatchQueue.global().async(group: readGroup) {
            outBox.data = outPipe.fileHandleForReading.readDataToEndOfFile()
        }
        DispatchQueue.global().async(group: readGroup) {
            errBox.data = errPipe.fileHandleForReading.readDataToEndOfFile()
        }
        let killer = DispatchWorkItem {
            if p.isRunning { p.terminate() }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
        p.waitUntilExit()
        killer.cancel()
        readGroup.wait()
        let out = String(data: outBox.data, encoding: .utf8) ?? ""
        let err = String(data: errBox.data, encoding: .utf8) ?? ""
        return ProcessResult(status: p.terminationStatus, stdout: out, stderr: err)
    }
}

public final class LiveProcess {
    public let process = Process()
    private let errPipe = Pipe()
    private let outPipe = Pipe()
    private let lock = NSLock()
    private var errData = Data()
    public var onExit: ((Int32, String) -> Void)?
    public private(set) var exited = false
    public let label: String

    public init(executable: String, args: [String], env: [String: String]? = nil, label: String = "") throws {
        self.label = label
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = args
        var environment = ProcessInfo.processInfo.environment
        if let env { for (k, v) in env { environment[k] = v } }
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = outPipe
        process.standardError = errPipe
        errPipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            if d.isEmpty {
                h.readabilityHandler = nil
                return
            }
            self?.append(d)
        }
        process.terminationHandler = { [weak self] proc in
            guard let self else { return }
            self.errPipe.fileHandleForReading.readabilityHandler = nil
            let rest = self.errPipe.fileHandleForReading.readDataToEndOfFile()
            if !rest.isEmpty { self.append(rest) }
            self.exited = true
            let cb = self.onExit
            let text = self.stderrText()
            let status = proc.terminationStatus
            DispatchQueue.main.async { cb?(status, text) }
        }
    }

    public func start() throws { try process.run() }
    public var isRunning: Bool { process.isRunning }
    public var pid: Int32 { process.processIdentifier }
    public func terminate() {
        if process.isRunning { process.terminate() }
    }
    public func interrupt() {
        if process.isRunning { kill(process.processIdentifier, SIGINT) }
    }
    public func stderrText() -> String {
        lock.lock()
        defer { lock.unlock() }
        return String(data: errData, encoding: .utf8) ?? ""
    }
    private func append(_ d: Data) {
        lock.lock()
        errData.append(d)
        lock.unlock()
    }
}
