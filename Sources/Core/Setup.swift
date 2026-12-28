import Foundation

/// Only fixed package names and argv arrays. Never execute commands copied from a guide.
public enum SetupStep:String,CaseIterable,Identifiable,Sendable {
    case cli="Android CLI", pack="apksim", adb="ADB", build="aapt2"
    public var id:String { rawValue }
    public static func missing(_ tools:Tools) -> [Self] {
        allCases.filter {
            switch $0 {
            case .cli: return tools.cli==nil
            case .pack: return tools.pack==nil
            case .adb: return tools.adb==nil
            case .build: return tools.aapt==nil
            }
        }
    }
    public func commands(_ tools:Tools) -> [Command] {
        if self == .cli {
            guard let brew=tools.brew else { return [] }
            return [Command(brew,["tap","android/tap"]),Command(brew,["install","android-cli"])]
        }
        guard let cli=tools.cli else { return [] }
        if self == .pack { return [Engine(cli,toolHome:tools.toolHome).command(["version"])] }
        guard (tools.sdkRoot as NSString).isAbsolutePath else { return [] }
        return [Command(cli,["--no-metrics","--sdk="+tools.sdkRoot,"sdk","install","--no-downgrade",
                             self == .adb ? "platform-tools":"build-tools/36.1.0"],toolHome:tools.toolHome)]
    }
}
