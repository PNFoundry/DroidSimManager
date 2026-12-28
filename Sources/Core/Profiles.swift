import Foundation

public struct NamedInstance: Codable, Equatable, Identifiable, Sendable {
    public let id:UUID
    public var name:String
    public var profile:String
    public var mode:LaunchMode
    public var activity:String?

    public init(id:UUID = UUID(), name:String, profile:String, mode:LaunchMode = .standard, activity:String? = nil) {
        self.id=id
        self.name=name.trimmingCharacters(in:.whitespacesAndNewlines)
        self.profile=profile
        self.mode=mode
        self.activity=activity
    }

    public func allowed(in others:[Self]) -> Bool {
        !name.isEmpty && name.count <= 40 && name.utf8.count <= 160 &&
        name.rangeOfCharacter(from:.controlCharacters) == nil &&
        !others.contains { $0.id != id && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
    }
}

public struct InstanceLibrary {
    private static let key = "pn.namedInstances.v1"
    public private(set) var entries:[String:[NamedInstance]] = [:]
    private let defaults:UserDefaults
    public private(set) var readable = true

    public init(defaults:UserDefaults = .standard) {
        self.defaults=defaults
        guard let data=defaults.data(forKey:Self.key) else { return }
        guard let decoded = try? JSONDecoder().decode([String:[NamedInstance]].self,from:data) else {
            readable=false
            return
        }
        entries=decoded
    }

    public func list(_ file:APK) -> [NamedInstance] { entries[file.primary.instance] ?? [] }

    @discardableResult public mutating func save(_ entry:NamedInstance, for file:APK) -> Bool {
        var items=list(file)
        guard readable, entry.allowed(in:items) else { return false }
        if let idx=items.firstIndex(where:{ $0.id == entry.id }) { items[idx]=entry }
        else { items.append(entry) }
        var updated=entries
        updated[file.primary.instance]=items
        guard let data=try? JSONEncoder().encode(updated) else { return false }
        defaults.set(data,forKey:Self.key)
        entries=updated
        return true
    }
}

public enum CatalogInterval {
    public static let maximum = 86400 * 365
    public static func parse(_ raw:String) -> Int? {
        let value=raw.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        guard let unit=value.last, let scale = ["s":1,"m":60,"h":3600][String(unit)] else { return nil }
        let number=value.dropLast()
        guard number.utf8.allSatisfy({ (48...57).contains($0) }), let n=Int(number),
              n > 0, n <= maximum / scale else { return nil }
        return n * scale
    }
    public static func label(_ seconds:Int) -> String {
        if seconds % 3600 == 0 { return "\(seconds/3600)h" }
        if seconds % 60 == 0 { return "\(seconds/60)m" }
        return "\(seconds)s"
    }
}

public enum DisplayWidth: Int, CaseIterable, Sendable {
    case narrow = 1080, medium = 1600, wide = 2208
    public var pixels:String { "\(rawValue) × 1840" }
}

public struct DisplaySize: Decodable, Equatable, Sendable {
    public let width:Int
    public let height:Int
    public var pixels:String { "\(width) × \(height)" }
}

extension Engine {
    public func display(_ instance:String, resizingTo width:DisplayWidth? = nil) async throws -> DisplaySize {
        if let width {
            _ = try await call(["ctl",instance,"resize",String(width.rawValue),"1840"],timeout:5)
            try await Task.sleep(for:.milliseconds(350))
        }
        let data = try await call(["ctl",instance,"display"],timeout:5)
        return try JSONDecoder().decode(DisplaySize.self,from:Data(data.utf8))
    }
}
