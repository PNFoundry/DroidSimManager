import Foundation

public struct Tools: Sendable {
    public let sdkRoot:String
    public private(set) var toolHome:String?
    public static func scoped(_ home:String?) -> Tools {
        guard let home else { return Tools() }
        var result=Tools(home:home,bins:[],sdk:home+"/Library/Android/sdk")
        let host=Tools()
        result.cli=host.cli
        result.brew=host.brew
        result.toolHome=home
        return result
    }
    public var cli: String?, adb: String?, brew: String?, aapt: String?, pack: String?
    public init(home: String = NSHomeDirectory(), bins: [String] = ["/opt/homebrew/bin","/usr/local/bin"],
                sdk: String? = ProcessInfo.processInfo.environment["ANDROID_HOME"] ?? ProcessInfo.processInfo.environment["ANDROID_SDK_ROOT"]) {
        let fm = FileManager.default
        let root = sdk ?? home + "/Library/Android/sdk"
        sdkRoot=root
        func find(_ name: String, _ extra: [String] = []) -> String? {
            (bins + extra).map { $0 + "/" + name }.first { fm.isExecutableFile(atPath: $0) }
        }
        cli = find("android", [home + "/.local/bin"])
        adb = find("adb", [root + "/platform-tools"])
        brew = find("brew")
        let builds = root + "/build-tools/"
        let versions = (try? fm.contentsOfDirectory(atPath: builds)) ?? []
        aapt = find("aapt2", versions.sorted { $0.localizedStandardCompare($1) == .orderedDescending }.map { builds + $0 })
    }
    public static func version(_ text: String) -> String? {
        guard let range = text.range(of: #"\d+\.\d+(?:\.\d+)*(?:-[a-zA-Z0-9]+)?"#, options: .regularExpression)
        else { return nil }
        return String(text[range])
    }
    public mutating func locatePack(_ version: String, home: String = NSHomeDirectory()) {
        guard Self.version(version) == version else { return }
        let path = (toolHome ?? home) + "/.android/cli/packs/" + version + "/apksim/bin/apksim"
        pack = FileManager.default.isExecutableFile(atPath: path) ? path : nil
    }
}

public struct Engine {
    public let path: String
    private let executor: any Executing
    public let toolHome:String?
    public var runRoot:URL { URL(fileURLWithPath:(toolHome ?? NSHomeDirectory())+"/.apksim/run",isDirectory:true) }
    public init(_ path: String, executor: any Executing = Runner(),toolHome:String?=nil) {
        self.toolHome=toolHome
        self.path = path
        self.executor = executor
    }
    public func cliVersion() async throws -> String {
        try await executor.run(Command(path, ["--no-metrics","--version"],toolHome:toolHome), timeout: 20)
    }
    public func command(_ args: [String]) -> Command {
        Command(path, ["--no-metrics","apksim","--"] + args,toolHome:toolHome)
    }
    public func call(_ args: [String], timeout: Double = 15) async throws -> String {
        try await executor.run(command(args), timeout: timeout)
    }
    public func profiles() async throws -> [String] {
        let names = try await call(["profiles","--names"]).split(whereSeparator: \.isNewline).map(String.init)
        return names.filter { $0.range(of: #"^[a-zA-Z0-9][a-zA-Z0-9._-]*$"#, options: .regularExpression) != nil }
    }
    public func launch(_ apk: APK, profile: String, mode: LaunchMode = .standard, activity: String? = nil, host: HostOptions? = nil) -> Command {
        var args = [apk.url.path, "--instance", apk.instance, "--profile", profile, "--window"] + mode.arguments
        if let activity, apk.activities.contains(activity) { args += ["--activity",activity] }
        return command(args + (host?.arguments ?? []))
    }
    public func typeText(_ id:String, _ text:String) async throws {
        guard HostInput.allowed(text) else { throw HostError.text }
        _ = try await call(["input",id,"text",text],timeout:6)
    }
    public func appearance(_ id:String,dark:Bool) async throws {
        _ = try await call(["ctl",id,"night",dark ? "yes":"no"],timeout:6)
    }
    public func log(_ id: String) -> Command { command(["logcat",id,"-t","300","-f"]) }
    public func bridge(_ id: String, _ port: UInt16) -> Command {
        command(["adbd","--instance",id,"--port",String(port),"--no-register"])
    }
    public func installed(_ apk: APK) async throws -> Bool {
        let result = try await call(["list","--instance",apk.instance,"--json"])
        guard let start = result.firstIndex(of: "["), let end = result.lastIndex(of: "]"), start < end else {
            throw Failure.unavailable("list")
        }
        struct Item: Decodable { let packageName: String; let versionCode: Int64? }
        return try JSONDecoder().decode([Item].self, from: Data(result[start...end].utf8))
            .contains { item in
                guard apk.package == nil || item.packageName == apk.package else { return false }
                if let code = apk.code, let installed = item.versionCode { return code == String(installed) }
                return true
            }
    }
}

public enum Phase: Equatable {
    case starting, running, stopping, stopped, failed(Int32)
    public var active: Bool { self == .starting || self == .running || self == .stopping }
    public static func ended(_ code: Int32) -> Self { code == 0 ? .stopped : .failed(code) }
}

public struct Settings {
    let store: UserDefaults
    public init(_ store: UserDefaults = .standard) { self.store = store }
    public var folder: URL? {
        get { store.url(forKey: "apkFolder") }
        nonmutating set { store.set(newValue, forKey: "apkFolder") }
    }
}

public struct LogBuffer {
    public private(set) var lines: [String] = []
    private var partial = Data()
    public init() {}
    public mutating func add(_ data: Data) {
        partial.append(data)
        let parts = partial.split(separator: 10, omittingEmptySubsequences: false)
        for part in parts.dropLast().suffix(1500) {
            lines.append(String(decoding: part.prefix(2048), as: UTF8.self))
        }
        partial = Data(parts.last?.suffix(2048) ?? Data())
        if lines.count > 1500 { lines.removeFirst(lines.count - 1500) }
    }
    public static func level(_ line: String) -> String {
        let cols = line.split(separator: " ", maxSplits: 5)
        return cols.count >= 5 ? String(cols[4]) : ""
    }
    public func filtered(_ query: String, _ level: String) -> [String] {
        lines.filter { (level.isEmpty || Self.level($0) == level) && (query.isEmpty || $0.localizedCaseInsensitiveContains(query)) }
    }
}

extension Tools {
    /// Inventory only. Secondary candidates are never executed by the scan.
    public func locations(home:String=NSHomeDirectory(),bins:[String]=["/opt/homebrew/bin","/usr/local/bin"]) -> [String:[String]] {
        let fm=FileManager.default
        var rows=[String:[String]]()
        func add(_ id:String,_ path:String?) {
            guard let path,!rows[id,default:[]].contains(path),fm.isExecutableFile(atPath:path) else { return }
            rows[id,default:[]].append(path)
        }
        add("Android CLI",cli); add("Homebrew",brew); add("apksim",pack); add("ADB",adb); add("aapt2",aapt)
        for dir in bins {
            add("Android CLI",dir+"/android"); add("Homebrew",dir+"/brew")
            if toolHome==nil { add("ADB",dir+"/adb"); add("aapt2",dir+"/aapt2") }
        }
        add("Android CLI",home+"/.local/bin/android")
        var sdks=[sdkRoot]
        if toolHome==nil {
            sdks.append(home+"/Library/Android/sdk")
            for key in ["ANDROID_HOME","ANDROID_SDK_ROOT"] {
                if let path=ProcessInfo.processInfo.environment[key],path.hasPrefix("/") { sdks.append(path) }
            }
        }
        func versions(_ dir:String)->[String] {
            ((try? fm.contentsOfDirectory(atPath:dir)) ?? []).filter { Tools.version($0)==$0 }
                .sorted { $0.localizedStandardCompare($1) == .orderedDescending }
        }
        for sdk in Set(sdks) {
            add("ADB",sdk+"/platform-tools/adb")
            let base=sdk+"/build-tools"
            for version in versions(base) { add("aapt2",base+"/"+version+"/aapt2") }
        }
        let base=(toolHome ?? home)+"/.android/cli/packs"
        for version in versions(base) { add("apksim",base+"/"+version+"/apksim/bin/apksim") }
        return rows
    }
}
