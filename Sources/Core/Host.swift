import Foundation
import Darwin

public struct HostOptions: Codable, Equatable, Sendable {
    public var fixedSize: Bool?
    public var muted = false
    public var syncAppearance = false
    public var denyAll = false
    public var notify = false
    public init() {}
    public var arguments:[String] {
        var result = [denyAll ? "--deny-permissions" :
            "--deny-permissions=CAMERA,RECORD_AUDIO,ACCESS_FINE_LOCATION,ACCESS_COARSE_LOCATION,BLUETOOTH_CONNECT,BLUETOOTH_SCAN,READ_CONTACTS"]
        if fixedSize == true { result.append("--fixed-size") }
        if muted { result += ["--audio","null"] }
        if notify && !denyAll { result.append("--desktop-notifications") }
        return result
    }
    public static func load(_ id:String, defaults:UserDefaults = .standard) -> Self {
        guard let data = defaults.data(forKey:"host."+id),var value = try? JSONDecoder().decode(Self.self,from:data)
        else { return Self() }
        value.notify = false
        return value
    }
    public func save(_ id:String, defaults:UserDefaults = .standard) {
        var copy = self
        copy.notify = false
        defaults.set(try? JSONEncoder().encode(copy),forKey:"host."+id)
    }
}

public enum HostError: Error, LocalizedError {
    case unavailable, file, exists, text, space, changed, limit
    public var errorDescription:String? {
        switch self {
        case .space: return "Not enough disk space."
        case .changed: return "File changed. Refresh and retry."
        case .limit: return "Transfer limit exceeded."
        case .unavailable: return "apksim · unavailable or unsafe instance directory"
        case .file: return "Use a regular file. No links, directories or hidden files."
        case .exists: return "A file with this name already exists."
        case .text: return "Use 1–1024 bytes of single-line text without control characters."
        }
    }
}

public enum HostInput {
    public static func allowed(_ text:String) -> Bool {
        !text.isEmpty && text.utf8.count <= 1024 && !text.hasPrefix("-") &&
            text.rangeOfCharacter(from:.controlCharacters) == nil
    }
    // Only explicit user-provided, fully qualified HTTPS URLs can leave the manager.
    public static func web(_ text:String) -> URL? {
        guard text.utf8.count<=2048, text.hasPrefix("https://"),
              text.rangeOfCharacter(from:.whitespacesAndNewlines) == nil,
              !text.contains("\\"), let c = URLComponents(string:text),c.user==nil,c.password==nil,
              c.port==nil, let host=c.host,host.contains("."),
              host.range(of:#"^[a-zA-Z0-9.-]+$"#,options:.regularExpression) != nil,
              c.percentEncodedHost==host,!host.hasSuffix(".local"),!host.contains(".."),
              c.query==nil,c.fragment==nil else { return nil }
        return c.url
    }
}

public struct GuestFiles: Sendable {
    public let folder:URL
    public init(_ id:String, root:URL = URL(fileURLWithPath:NSHomeDirectory()+"/.apksim/run")) throws {
        guard id.range(of:#"^pn-[a-f0-9]{24}$"#,options:.regularExpression) != nil else { throw HostError.unavailable }
        folder = root.appendingPathComponent(id).appendingPathComponent("sdcard/Download",isDirectory:true)
    }
    private func directory() throws -> Int32 {
        let d = open(folder.path,O_RDONLY|O_DIRECTORY|O_NOFOLLOW_ANY|O_CLOEXEC)
        guard d>=0 else { throw HostError.unavailable }
        return d
    }
    public func dataDirectory(reportedPath:String) throws -> URL {
        let root = folder.deletingLastPathComponent().deletingLastPathComponent()
        guard root.path == reportedPath else { throw HostError.unavailable }
        let fd = open(root.path,O_RDONLY|O_DIRECTORY|O_NOFOLLOW_ANY|O_CLOEXEC)
        guard fd >= 0 else { throw HostError.unavailable }
        close(fd)
        return root
    }
    public func validatedFolder() throws -> URL {
        close(try directory())
        return folder
    }
}
