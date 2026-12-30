import Foundation
import Darwin

// Only structured fields leave the session. Never archive arbitrary stdout, messages,
// file paths, intent extras, process memory addresses, or complete stack traces.
public struct Evidence: Codable, Equatable, Sendable {
    public let signals: [String]
    public let exceptions: [String]
    public let frames: [String]
    public let libraries: [String]
    public let missingLibraries: [String]?
    public let indicators: [String]
    public let nativeModule: String?
    public let missingSyscalls: [String]
    public let component: String?
    public let renderer: String?
    public let frameMS: String?
    public let anrMS: String?

    public init(_ text: String) {
        let input = text as NSString
        func tokens(_ pattern: String, _ limit: Int = 1) -> [String] {
            guard let regex = try? NSRegularExpression(pattern:pattern) else { return [] }
            var result: [String] = []
            regex.enumerateMatches(in:text,range:NSRange(location:0,length:input.length)) { match, _, stop in
                guard let range = match?.range(at:1), range.location != NSNotFound else { return }
                let token = input.substring(with:range)
                if !result.contains(token) { result.append(token) }
                if result.count >= limit { stop.pointee = true }
            }
            return result
        }
        signals = tokens(#"\b(SIG(?:SEGV|ABRT|ILL|BUS|FPE|TRAP|KILL|TERM))\b"#,4)
        exceptions = tokens(#"(?:Caused by: |AndroidRuntime:\s+|reason:\s+)([a-zA-Z_$][a-zA-Z0-9_$.]{1,180}(?:Exception|Error))\b"#,6)
        frames = tokens(#"(?m)(?:^|AndroidRuntime:|ActivityManager:)[ \t]+at ([a-zA-Z_$][\w.$<>]{1,180})\("#,6)
        libraries = tokens(#"(?:DROIDSIM-NDK loaded |dlopen failed: library ["'])(?:[^ \r\n"']*/)?(lib[a-zA-Z0-9_+.-]{1,96}\.so)\b"#,12)
        let dso=tokens(#"couldn't find DSO to load: [\"']?(lib[a-zA-Z0-9_+.-]{1,96}\.so)\b"#,6)
        let missing=tokens(#"dlopen failed: library [\"'](lib[a-zA-Z0-9_+.-]{1,96}\.so)[\"'] not found"#,6)
        missingLibraries=Array(Set(dso+missing)).sorted()
        // A module-relative offset identifies the fault site without storing process addresses.
        nativeModule = tokens(#"fault relayed [^\r\n]{0,180}\bpc (?:[^\r\n]{0,1024}/)?(lib[A-Za-z0-9_+.-]{1,96}\.so\+0x[0-9a-fA-F]{1,12})\b"#).first
            ?? tokens(#"(?m)^[ \t]*#00[ \t]+(?:0x[0-9a-fA-F]+[ \t]+)?(?:[^\r\n]{0,1024}/)?(lib[A-Za-z0-9_+.-]{1,96}\.so\+0x[0-9a-fA-F]{1,12})\b"#).first
        missingSyscalls = tokens(#"DROIDSIM-UNIMPL libc\.syscall\(([0-9]{1,5})\)"#,10)
        component = tokens(#"DROIDSIM-RUN entry component=([a-zA-Z0-9_.$]+/[a-zA-Z0-9_.$]+)\b"#).first.map { String($0.prefix(240)) }
        renderer = tokens(#"DROIDSIM-RUN renderer=(gpu|software)\b"#).first
        frameMS = tokens(#"window-frame first-content[^\n]{0,300}since_start_ms=(\d{1,9})"#).first
        anrMS = tokens(#"(?:waited_ms=|unresponsive for )(\d{1,9})"#).first
        let markers = [
            ("DROIDSIM-RUN bound ","bound"),
            ("DROIDSIM-RUN launched ","launched"),
            ("DROIDSIM-RUN idle","idle"),
            ("window-frame first-content","first-content"),
            ("FATAL EXCEPTION","Java fatal exception"),
            ("FfmpegDecoderException","FFmpeg decoder error"),
            ("Buffer render error: -2","buffer render -2"),
            ("android.media.MediaExtractor.native_finalize","MediaExtractor finalize"),
            ("DROIDSIM-AUDIO output backend=sdl:coreaudio","CoreAudio"),
            ("DROIDSIM-AUDIO output backend=null","null audio"),
            ("webview-experimental mode=chromium status=installed","Chromium WebView installed"),
            ("ANR in ","ANR"),
            ("DROIDSIM-RUN anr","ANR"),
            ("Google Play services missing","Play services missing"),
            ("DROIDSIM-UNIMPL","unimplemented service"),
            ("fb-breakpad","Breakpad"),
            ("libflutter.so","Flutter"),
            ("libreactnative.so","React Native"),
            ("Superpack","Superpack"),
            ("SoLoaderDSONotFoundError","SoLoader DSO missing"),
            ("ActivityNotFoundException:","missing Android handler"),
            ("Failed to open ringtone content://settings/system/alarm_alert","alarm ringtone unavailable"),
            ("activities did not finish within","shutdown deadline exceeded"),
            ("dlopen failed","dlopen failed"),
            (".so+0x","native frames"),
            (LaunchIssue.darwinLookup,"JNA darwin-arm64/libjnidispatch.so missing"),
            ("UnsatisfiedLinkError","UnsatisfiedLinkError")
        ]
        var found: [String] = []
        for (marker,label) in markers where text.contains(marker) && !found.contains(label) { found.append(label) }
        if nativeModule != nil, text.split(separator:"\n").contains(where:{ $0.contains("#00 ") && $0.contains(".so+0x") && $0.contains(" JNI_OnLoad") }) { found.append("JNI_OnLoad") }
        indicators = found
    }

    var description: String {
        var lines: [String] = []
        if let nativeModule { lines.append("fault_module = \(nativeModule)") }
        if !missingSyscalls.isEmpty { lines.append("unimplemented_syscalls = " + missingSyscalls.joined(separator:", ")) }
        if let component { lines.append("entry = \(component)") }
        if let renderer { lines.append("renderer = \(renderer)") }
        if let frameMS { lines.append("first_content_ms = \(frameMS)") }
        if let anrMS { lines.append("unresponsive_ms = \(anrMS)") }
        for (label,list) in [("signals",signals),("exceptions",exceptions),("stack",frames),
                             ("libraries",libraries),("missing_libraries",missingLibraries ?? []),("observed",indicators)] where !list.isEmpty {
            lines.append(label + " = " + list.joined(separator:", "))
        }
        return lines.joined(separator:"\n")
    }
}

public enum CrashReport {
    // The engine reuses last_crash.txt. Fail closed on missing identity, old files,
    // symlinks or an unrelated process. Never follow a filename supplied in app output.
    public static func read(instance:String, since:Date, output:String,
                            root:URL = URL(fileURLWithPath:NSHomeDirectory()+"/.apksim/run")) -> String? {
        guard instance.range(of:#"^pn-[a-f0-9]{24}$"#,options:.regularExpression) != nil,
              output.contains("droidsim_launcher: crash report:") else { return nil }
        let url = root.appendingPathComponent(instance).appendingPathComponent("last_crash.txt")
        let fd = open(url.path,O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        defer { try? handle.close() }
        var state = stat()
        guard fstat(fd,&state) == 0, (state.st_mode & S_IFMT) == S_IFREG,
              state.st_uid == getuid(), state.st_nlink == 1, state.st_size > 0 else { return nil }
        let mtime = Double(state.st_mtimespec.tv_sec) + Double(state.st_mtimespec.tv_nsec) / 1e9
        guard mtime >= since.timeIntervalSince1970, mtime <= Date().timeIntervalSince1970 + 1,
              let data = try? handle.read(upToCount:131072) else { return nil }
        let text = String(decoding:data,as:UTF8.self)
        let header = text.prefix(1024).split(separator:"\n").prefix(6)
        guard header.first == "droidsim crash report",
              header.contains(where: { $0.hasPrefix("instance:") && $0.dropFirst(9).trimmingCharacters(in:.whitespaces) == instance }),
              let pidLine = header.first(where: { $0.hasPrefix("pid:") }),
              let pid = Int(pidLine.dropFirst(4).trimmingCharacters(in:.whitespaces)), pid > 0,
              output.range(of:"\\bpid[= :]+\(pid)\\b|(?m:^\\d\\d-\\d\\d \\S+ +\(pid) +\\d+ )",options:[.regularExpression,.caseInsensitive]) != nil
        else { return nil }
        return text
    }
}

public enum Outcome: String, Codable, Sendable {
    case ended, stopped, failed, timedOut, noReadyMarker, notStarted
    public func classify(_ text:String, code:Int32) -> LaunchIssue? {
        if self == .timedOut { return .startupTimeout }
        if code == 0 && text.split(separator:"\n").contains(where:{
            $0.contains("droidsim-am: quit") && $0.contains("activities did not finish within")
        }) { return .shutdownTimeout }
        guard needsReview else { return nil }
        let issue = LaunchIssue.detect(text,status:code)
        return self == .noReadyMarker && issue == .other ? .earlyExit : issue
    }
    public var needsReview: Bool { self != .ended && self != .stopped }
}

public enum ProbeState:String,Codable,Sendable {
    case pong, window, empty, sizeLimit, timeout, unavailable
}

public struct Attempt: Identifiable, Codable, Sendable {
    public let id: UUID
    public let date: Date
    public let package, version, mode, profile, instance: String
    public let outcome: Outcome
    public let code: Int32?
    public let readyMS, durationMS: Int?
    public let summary: String
    public let apkBytes: Int?
    public let apkSHA256:String?
    public let conditions: String?
    public let probe:ProbeState?
    public let forcedStop:Bool?
    // Keep v1 outcome values readable by earlier builds, including exit 0 with a shutdown warning.
    public var issue: LaunchIssue? {
        guard let line = summary.split(separator:"\n").first(where:{ $0.hasPrefix("issue = ") }) else { return nil }
        return LaunchIssue(rawValue:String(line.dropFirst(8).prefix { $0 != " " }))
    }
    public var needsReview: Bool { outcome.needsReview || issue == .shutdownTimeout || forcedStop == true }
    public var isAgent:Bool {
        conditions?.components(separatedBy:" · ").first == "MCP" ||
        summary.split(separator:"\n").contains { $0 == "source = MCP" || $0.hasPrefix("source = MCP · ") }
    }
    public var reviewable:Bool { outcome != .notStarted && (outcome != .stopped || reachedContent) }
    public var reachedContent:Bool { readyMS != nil || summary.contains("first_content_ms = ") }

    public init(apk: APK, mode: LaunchMode, profile: String, activity: String?, tools: String,
                date: Date, outcome: Outcome, code: Int32?, readyMS: Int?, durationMS: Int?,
                issue: LaunchIssue?, evidence: Evidence, crash: Bool, stage: String, host: HostOptions = HostOptions(), agent:Bool = false, fingerprint:String? = nil, probe:ProbeState? = nil, forcedStop:Bool = false) {
        self.probe=probe
        self.forcedStop=forcedStop
        func field(_ value:String?) -> String {
            guard let value, !value.isEmpty,
                  value.range(of:#"^[A-Za-z0-9_.$+(), -]{1,240}$"#,options:.regularExpression) != nil else { return "?" }
            return value
        }
        apkSHA256=fingerprint.flatMap { $0.count==64 && $0.allSatisfy(\.isHexDigit) ? $0 : nil }
        apkBytes = apk.size
        id = UUID()
        self.date = date
        package = field(apk.package)
        version = field(apk.version) + " #" + field(apk.code)
        self.mode = mode.rawValue
        self.profile = field(profile)
        instance = apk.instance
        self.outcome = outcome
        self.code = code
        self.readyMS = readyMS
        self.durationMS = durationMS
        let time = ISO8601DateFormatter().string(from:date)
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let source=agent ? "MCP" : "Manager"
        conditions=[source,field(tools),field(activity ?? "auto"),host.muted ? "mute":"audio",
                    host.denyAll ? "deny-all":"default",host.notify ? "notify":"",host.syncAppearance ? "theme":"",host.fixedSize == true ? "fixed":""]
            .filter { !$0.isEmpty }.joined(separator:" · ")
        summary = [
            "PN DroidSim Manager 0.5.13 · \(time)",
            "macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion) arm64 · " + field(tools),
            "package = \(package) · \(version) · \(apk.size) bytes",
            "minSDK = \(field(apk.minSDK)) · ABI = \(field(apk.abi))",
            "APK markers = " + (apk.markers.isEmpty ? "-" : apk.markers.joined(separator:", ")),
            "instance = \(instance) · \(apk.named != nil ? "named" : apk.separateData ? "file" : "shared")",
            "profile = \(self.profile) · mode = \(mode.rawValue) · activity = \(field(activity ?? "auto"))",
            "muted = \(host.muted) · sync_theme = \(host.syncAppearance) · notifications = \(host.notify) · deny_all = \(host.denyAll)",
            "source = " + source + (host.fixedSize == true ? " · fixed_size = true" : ""),
            "stage = \(field(stage)) · outcome = \(outcome.rawValue) · exit = \(code.map(String.init) ?? "-")",
            "issue = \(issue?.rawValue ?? "-") · crash_report_matched = \(crash)",
            "ready_ms = \(readyMS.map(String.init) ?? "-") · total_ms = \(durationMS.map(String.init) ?? "-")",
            "control_probe = " + (probe?.rawValue ?? "-") + " · forced_stop = " + String(forcedStop),
            evidence.description
        ].joined(separator:"\n")
    }
}

public actor HistoryStore {
    public static let capacity=500
    private let file: URL
    public init(folder: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/dev.pn.droidsim.manager")) {
        file = folder.appendingPathComponent("attempts-v1.json")
    }
    public func load() throws -> [Attempt] {
        guard FileManager.default.fileExists(atPath:file.path) else { return [] }
        let items = try JSONDecoder().decode([Attempt].self,from:Data(contentsOf:file))
        return Array(items.prefix(Self.capacity))
    }
    public func append(_ item: Attempt) throws -> [Attempt] {
        var items = try load()
        items.insert(item,at:0)
        items = Array(items.prefix(Self.capacity))
        try persist(items)
        return items
    }
    public func clear() throws {
        try persist([])
    }
    private func persist(_ items:[Attempt]) throws {
        let dir = file.deletingLastPathComponent()
        let fm = FileManager.default
        try fm.createDirectory(at:dir,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        try JSONEncoder().encode(items).write(to:file,options:.atomic)
        try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:file.path)
    }
}
