import Foundation

public enum LaunchMode: String, CaseIterable, Codable, Sendable {
    case standard, slow, software

    public var arguments: [String] {
        switch self {
        case .standard: return []
        case .slow: return ["--anr-timeout", "30"]
        case .software: return ["--anr-timeout", "30", "--renderer", "software"]
        }
    }
}

public enum LaunchIssue: String, Equatable, Sendable {
    case nativeCrash, unresponsive, noEntry, abi, downgrade, signature, library, jnaDarwin, invalidAPK, other

    case graphics, share, document, settings, missingHandler, soLoader, shutdownTimeout
    case fileChanged, instanceBusy, unavailable, startupTimeout, earlyExit

    public func retryMode(current:LaunchMode) -> LaunchMode? {
        switch self {
        case .unresponsive where current == .standard: return .slow
        case .graphics where current != .software: return .software
        default: return nil
        }
    }

    static func graphicsFailure(_ lower:String) -> Bool {
        ["egl_bad_alloc","egl_bad_config","egl_bad_match","egl_context_lost",
         "failed to initialize egl","failed to create egl context","gpu initialization failed",
         "failed to create renderer","failed to initialize gpu","egl_not_initialized"].contains(where:lower.contains)
    }

    static let darwinLookup = "UnsatisfiedLinkError: Native library (com/sun/jna/darwin-arm64/libjnidispatch.so) not found"

    public static func detect(_ text: String, status: Int32) -> Self {
        let output = text.lowercased()
        if output.contains("fatal signal") || output.contains("sigsegv") || output.contains("sigabrt") || output.contains("sigbus") {
            return .nativeCrash
        }
        if output.contains("install_failed_version_downgrade") || output.contains("version downgrade") { return .downgrade }
        if output.contains("install_failed_update_incompatible") || output.contains("signatures do not match") { return .signature }
        if output.contains("no-launcher-activity") || output.contains("no entry activity") { return .noEntry }
        if output.contains("unsupported abi") || output.contains("no_matching_abis") ||
            output.contains("without cpu emulation") { return .abi }
        if output.contains("isn't a zip archive") || output.contains("not an apk") { return .invalidAPK }
        if text.contains(darwinLookup) { return .jnaDarwin }
        if output.contains("soloaderdsonotfounderror") || output.contains("couldn't find dso to load:") { return .soLoader }
        if output.contains("unsatisfiedlinkerror") { return .library }
        if status == 3 || output.contains("droidsim-run anr") { return .unresponsive }
        // An unresolved optional intent by itself is not a crash. Match the exception line.
        if let failure = output.split(separator:"\n").last(where: { $0.contains("activitynotfoundexception:") }) {
            if failure.contains("act=android.settings.") { return .settings }
            if failure.contains("act=android.intent.action.chooser") || failure.contains("act=android.intent.action.send") { return .share }
            if failure.contains("act=android.intent.action.open_document") || failure.contains("act=android.intent.action.create_document") ||
                failure.contains("act=android.intent.action.get_content") { return .document }
            return .missingHandler
        }
        if graphicsFailure(output) { return .graphics }
        return .other
    }
}

// Capture engine markers while draining the pipe. A busy app can push the entire
// startup sequence out of the byte tail between two UI updates.
public final class LaunchTrace: @unchecked Sendable {
    private let lock = NSLock()
    private var ready: Int?
    private let origin: ContinuousClock.Instant
    private var beginning = Data()
    private var pending = Data()
    private var events: [String] = []
    private var fault: String?
    private var fatal: String?
    private var jnaFailure: String?
    private var important: [String:String] = [:]
    private var decoderFailure: String?
    public init(origin:ContinuousClock.Instant = .now) { self.origin=origin }

    public var readyMS:Int? { lock.withLock { ready } }
    public var isReady: Bool { readyMS != nil }

    public func ingest(_ bytes: Data) {
        lock.withLock {
            beginning.append(bytes.prefix(8192 - beginning.count))
            pending.append(bytes)
            let lines = pending.split(separator:10,omittingEmptySubsequences:false)
            for part in lines.dropLast() {
                let line = String(decoding: part.prefix(2048), as: UTF8.self)
                if ready == nil, line.contains("DROIDSIM-RUN idle") || line.contains("window-frame first-content") {
                    let d=origin.duration(to:.now).components
                    ready=Int(d.seconds*1000 + d.attoseconds/1_000_000_000_000_000)
                    important["ready"]=line
                }
                if line.contains("#00 "), line.contains(".so+0x") { important["frame0"] = line }
                if line.contains("DROIDSIM-UNIMPL libc.syscall(") { important["syscall"] = line }
                if line.contains("ActivityNotFoundException:") { important["intent"] = line }
                if line.contains("SoLoaderDSONotFoundError") || line.contains("couldn't find DSO to load:") { important["so"] = line }
                if line.contains("droidsim-am: quit"), line.contains("activities did not finish within") { important["quit"] = line }
                if important["graphics"] == nil, line.contains("EGL") || line.contains("egl") || line.contains("failed") || line.contains("Failed"), LaunchIssue.graphicsFailure(line.lowercased()) { important["graphics"] = line }
                if decoderFailure == nil && line.contains("FfmpegDecoderException") { decoderFailure = line }
                if line.contains(LaunchIssue.darwinLookup) && jnaFailure == nil { jnaFailure = line }
                if line.contains("fault relayed to the app"), fault == nil { fault = line }
                if line.contains("Fatal signal") || line.contains("SIGSEGV") || line.contains("SIGABRT") || line.contains("SIGBUS") {
                    if fatal == nil { fatal = line }
                } else if line.contains("DROIDSIM-RUN") || line.contains("Caused by:") ||
                          line.contains("FATAL EXCEPTION") || line.contains("UnsatisfiedLinkError") ||
                          line.contains("INSTALL_FAILED_") || line.contains("droidsim_launcher: crash report") {
                    if events.count < 24 { events.append(line) }
                }
            }
            pending = Data(lines.last?.suffix(2048) ?? Data())
        }
    }

    public func report(tail: Data) -> String {
        lock.withLock {
            if tail.count <= 32768 && tail.starts(with: beginning) {
                return String(decoding:tail,as:UTF8.self)
            }
            let highlights = (events + important.keys.sorted().compactMap { important[$0] } + [fault,fatal,jnaFailure,decoderFailure].compactMap { $0 }).joined(separator:"\n")
            return String(decoding:beginning,as:UTF8.self) + "\n…\n" + highlights +
                "\n…\n" + String(decoding:tail.suffix(24576),as:UTF8.self)
        }
    }
}
