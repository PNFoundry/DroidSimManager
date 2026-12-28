import Foundation
import Darwin

public enum Failure: Error, LocalizedError {
    case unavailable(String), exit(Int32, String), timeout(String), unsafeEndpoint, invalidCommand
    public var errorDescription: String? {
        switch self {
        case .unavailable(let name): return "Unavailable · \(name)"
        case .exit(let code, let text): return "Exit \(code) · \(text.suffix(1800))"
        case .timeout(let name): return "Timeout · \(name)"
        case .unsafeEndpoint: return "ADB · could not verify private loopback endpoint"
        case .invalidCommand: return "ADB · getprop, dumpsys, pm list packages, settings get"
        }
    }
}

public struct Command: Equatable {
    public let path: String
    public let args: [String]
    public let toolHome:String?
    public init(_ path: String, _ args: [String],toolHome:String?=nil) { self.path = path; self.args = args; self.toolHome=toolHome }
    public var prefix:String {
        guard let toolHome else { return "" }
        return ["HOME":toolHome,"ANDROID_USER_HOME":toolHome+"/.android","ANDROID_HOME":toolHome+"/Library/Android/sdk","ANDROID_SDK_ROOT":toolHome+"/Library/Android/sdk"].sorted { $0.key<$1.key }.map {
            $0.key+"='"+$0.value.replacingOccurrences(of:"'",with:"'\\''")+"' "
        }.joined()
    }
    public var display: String {
        prefix + ([path] + args).map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }.joined(separator: " ")
    }
}

// One writer drains the pipe independently of SwiftUI. The consumer may be paused indefinitely.
public final class Buffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    private var overflow = false
    var truncated: Bool { lock.withLock { overflow } }
    let limit: Int
    public init(limit: Int = 262144) { self.limit = limit }
    public func append(_ bytes: Data) {
        lock.withLock {
            data.append(bytes)
            if data.count > limit { overflow = true; data = Data(data.suffix(limit)) }
        }
    }
    public func read(clear: Bool = false) -> Data {
        lock.withLock {
            defer { if clear { data.removeAll() } }
            return data
        }
    }
    public var text: String { String(decoding: read(), as: UTF8.self) }
}

public final class Job: @unchecked Sendable {
    public let output: Buffer
    private let process = Process()
    private let drained = DispatchGroup()
    private let stream = Pipe()
    public var pid: pid_t { process.processIdentifier }
    public var running: Bool { process.isRunning }
    public var code: Int32? { running ? nil : process.terminationStatus }
    public var finished: Bool { !running && drained.wait(timeout: .now()) == .success }

    init(_ cmd: Command, limit: Int, trace: LaunchTrace?) throws {
        output = Buffer(limit: limit)
        process.executableURL = URL(fileURLWithPath: cmd.path)
        process.arguments = cmd.args
        var env = ["PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin",
                   "ANDROID_CLI_APKSIM": "1", "HOMEBREW_NO_AUTO_UPDATE": "1", "HOMEBREW_NO_AUTOREMOVE":"1", "LANG": "en_US.UTF-8"]
        for key in ["HOME","USER","LOGNAME","TMPDIR","ANDROID_HOME","ANDROID_SDK_ROOT"] {
            env[key] = ProcessInfo.processInfo.environment[key]
        }
        if let root=cmd.toolHome {
            env["HOME"]=root
            env["ANDROID_USER_HOME"]=root+"/.android"
            env["ANDROID_HOME"]=root+"/Library/Android/sdk"
            env["ANDROID_SDK_ROOT"]=env["ANDROID_HOME"]
        }
        process.environment = env
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = stream
        process.standardError = stream
        try process.run()
        drained.enter()
        DispatchQueue.global(qos: .utility).async { [stream, output, drained] in
            defer { drained.leave() }
            while true {
                let chunk = stream.fileHandleForReading.availableData
                if chunk.isEmpty { return }
                trace?.ingest(chunk)
                output.append(chunk)
            }
        }
    }
    public func stop() {
        guard running else { return }
        // Only signal a group led by our own still-live child.
        let target = getpgid(pid) == pid ? -pid : pid
        kill(target, SIGTERM)
        DispatchQueue.global().asyncAfter(deadline: .now() + 1) { [process, pid] in
            if process.isRunning && (target > 0 || getpgid(pid) == pid) { kill(target, SIGKILL) }
        }
    }
    deinit { stop() }
}

public protocol Executing {
    func run(_ cmd: Command, timeout: Double) async throws -> String
}
public struct Runner: Executing {
    public init() {}
    public func start(_ cmd: Command, limit: Int = 262144, trace: LaunchTrace? = nil) async throws -> Job {
        try Task.checkCancellation()
        let child = try await Task.detached(priority: .userInitiated) { try Job(cmd, limit: limit, trace: trace) }.value
        if Task.isCancelled { child.stop(); throw CancellationError() }
        return child
    }
    public func bytes(_ cmd: Command, timeout: Double, limit: Int, rejectTruncation: Bool = true) async throws -> Data {
        let job = try await start(cmd, limit: limit)
        defer { job.stop() }
        let end = ContinuousClock.now.advanced(by: .seconds(timeout))
        while !job.finished {
            if rejectTruncation && job.output.truncated { throw ArchiveError.limit }
            if ContinuousClock.now >= end { throw Failure.timeout(cmd.path) }
            try await Task.sleep(for: .milliseconds(40))
        }
        if rejectTruncation && job.output.truncated { throw ArchiveError.limit }
        guard job.code == 0 else { throw Failure.exit(job.code ?? -1, job.output.text) }
        return job.output.read()
    }
    public func run(_ cmd: Command, timeout: Double = 15) async throws -> String {
        let data = try await bytes(cmd, timeout: timeout, limit: 262144, rejectTruncation: false)
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
