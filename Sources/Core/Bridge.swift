import Foundation
import Darwin

public struct Bridge {
    public static func supported(cli: String?, pack: String?) -> Bool {
        cli == "1.1.17205650" && pack == "0.1.0-bazel"
    }
    public let port: UInt16
    public let adb: String
    public var serial: String { "127.0.0.1:\(port)" }
    public init(adb: String, port: UInt16) { self.adb = adb; self.port = port }
    public static func freePort(_ requested: UInt16 = 0) throws -> UInt16 {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw Failure.unsafeEndpoint }
        defer { close(fd) }
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        addr.sin_port = requested.bigEndian
        var len = socklen_t(addr.sin_len)
        let result = withUnsafeMutablePointer(to: &addr) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd,$0,len) == 0 && getsockname(fd,$0,&len) == 0
            }
        }
        guard result else { throw Failure.unsafeEndpoint }
        return UInt16(bigEndian: addr.sin_port)
    }
    public func verify(_ child: Job) async throws {
        let cmd = Command("/usr/sbin/lsof", ["-nP","-iTCP:\(port)","-sTCP:LISTEN","-Fgnp"])
        let lines = try await Runner().run(cmd, timeout: 4).components(separatedBy: "\n")
        guard child.running, lines.contains("g\(child.pid)"),
              lines.filter({ $0.hasPrefix("p") }).count == 1,
              lines.filter({ $0.hasPrefix("n") }) == ["n" + serial] else { throw Failure.unsafeEndpoint }
    }
    public func connect(_ child: Job) async throws {
        try await verify(child)
        _ = try await Runner().run(Command(adb,["connect",serial]), timeout: 6)
        let result = try await send("getprop ro.droidsim", child)
        guard result == "1" else { throw Failure.unsafeEndpoint }
    }
    public func shell(_ input: String) throws -> Command {
        let tokens = input.split(separator:" ").map(String.init)
        guard tokens.prefix(3) == ["pm","list","packages"] || tokens.prefix(2) == ["settings","get"] ||
              ["getprop","dumpsys"].contains(tokens.first ?? "") else { throw Failure.invalidCommand }
        guard tokens.allSatisfy({ $0.range(of: #"^[a-zA-Z0-9._:/-]+$"#, options:.regularExpression) != nil }) else {
            throw Failure.invalidCommand
        }
        return Command(adb, ["-s",serial,"shell"] + tokens)
    }
    public func send(_ input: String, _ child: Job) async throws -> String {
        try await verify(child)
        return try await Runner().run(shell(input), timeout: 10)
    }
    public func disconnect(_ child: Job) async {
        if (try? await verify(child)) != nil {
            _ = try? await Runner().run(Command(adb,["disconnect",serial]), timeout: 2)
        }
        child.stop()
    }
}

public struct CommandHistory {
    private var lines=[String]()
    private var cursor=0
    private var current=""
    public init() {}
    public mutating func resetCursor() { cursor=lines.count;current="" }
    public mutating func append(_ line:String) {
        if lines.last != line { lines.append(line) }
        if lines.count>100 { lines.removeFirst() }
        resetCursor()
    }
    public mutating func navigate(previous:Bool,draft:String)->String {
        if cursor==lines.count { current=draft }
        cursor=min(lines.count,max(0,cursor+(previous ? -1:1)))
        return cursor==lines.count ? current:lines[cursor]
    }
}
