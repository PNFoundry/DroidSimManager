import Foundation
import ImageIO

public func thumbnail(_ bytes:Data,_ limit:Int) -> CGImage? {
    guard let source = CGImageSourceCreateWithData(bytes as CFData,nil),
          let props = CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
          let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int,
          (1...8192).contains(w),(1...8192).contains(h),w*h<=16777216 else { return nil }
    let options = [kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:limit] as [CFString:Any]
    return CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary)
}

extension APK {
    public var intelOnly: Bool {
        let abis = Set((abi ?? "").split(whereSeparator:\.isWhitespace))
        return !abis.isEmpty && abis.isSubset(of:["x86","x86_64"])
    }

    // Prefer resources named by aapt2. A newer XML entry must not hide an older bitmap.
    static func iconCandidates(_ metadata:String, members:some Sequence<String>) -> [String] {
        var named:[String] = []
        for line in metadata.split(separator:"\n") {
            if line.hasPrefix("application-icon-"), let start=line.firstIndex(of:"'") {
                named.append(String(line[line.index(after:start)...].prefix { $0 != "'" }))
            } else if line.hasPrefix("launchable-activity:") || line.hasPrefix("application:"),
                      let start=line.range(of:" icon='") {
                named.append(String(line[start.upperBound...].prefix { $0 != "'" }))
            }
        }
        let stems = Set(named.suffix(24).map { ($0 as NSString).lastPathComponent as NSString }.map(\.deletingPathExtension))
        var result:[String] = []
        func add(_ path:String) {
            guard result.count < 12, path.hasPrefix("res/"), !path.contains(".."),
                  ["png","webp","jpg","jpeg"].contains((path as NSString).pathExtension.lowercased()),
                  !result.contains(path) else { return }
            result.append(path)
        }
        for path in named.reversed() { add(path) }
        let defaults = ["ic_launcher","ic_launcher_round","app_icon","ic_app","ic_app_icon","launcher_icon","icon_launcher","launcher","ic_launcher_foreground"]
        var fallback:[(String,Int)] = []
        for path in members where path.hasPrefix("res/mipmap") || path.hasPrefix("res/drawable") {
            let parts=path.split(separator:"/")
            guard parts.count==3, let dot=parts[2].lastIndex(of:"."),
                  ["png","webp","jpg","jpeg"].contains(parts[2][parts[2].index(after:dot)...].lowercased()) else { continue }
            let name=String(parts[2][..<dot])
            guard stems.contains(name) || defaults.contains(name) else { continue }
            let rank = (stems.contains(name) ? 0 : (defaults.firstIndex(of:name) ?? defaults.count)+1)*10
            let density = ["xxxhdpi","xxhdpi","xhdpi","hdpi","mdpi"].firstIndex { parts[1].contains($0) } ?? 5
            fallback.append((path,rank+density))
            if fallback.count==64 { break }
        }
        for (path,_) in fallback.sorted(by:{ $0.1 < $1.1 }) { add(path) }
        return result
    }
}

public struct RecentLaunches {
    private let active:Set<String>
    private var dates:[String:Date] = [:]
    public init(history:[Attempt], sessions:[(path:String,started:Date,active:Bool)]) {
        active = Set(sessions.filter(\.active).map(\.path))
        for item in history { dates[item.instance] = max(dates[item.instance] ?? .distantPast,item.date) }
        for s in sessions { dates[s.path] = max(dates[s.path] ?? .distantPast,s.started) }
    }
    public func ordered(_ files:[APK], named:[String:[NamedInstance]] = [:], pin:Bool = true, reverse:Bool = false) -> [APK] {
        let ranked = files.map { file in
            var separate = file
            separate.separateData = true
            var date = max(dates[file.id] ?? .distantPast, dates[separate.instance] ?? .distantPast,
                           dates[file.instance] ?? .distantPast)
            for entry in named[file.instance] ?? [] {
                separate.named = entry
                date = max(date,dates[separate.instance] ?? .distantPast)
            }
            return (file,active.contains(file.id),date)
        }
        return ranked.sorted { a,b in
            if pin && a.1 != b.1 { return a.1 }
            if a.2 != b.2 { return reverse ? a.2 < b.2 : a.2 > b.2 }
            let order = a.0.name.localizedStandardCompare(b.0.name)
            return order == .orderedSame ? a.0.id < b.0.id : order == .orderedAscending
        }.map(\.0)
    }
}

extension Phase {
    public var rank:Int {
        switch self {
        case .running: return 0
        case .starting: return 1
        case .stopping: return 2
        case .failed: return 3
        case .stopped: return 4
        }
    }
    public var key:String { ["running","starting","stopping","failed","stopped"][rank] }
}

public enum CatalogOrder {
    public static func sorted(_ files:[APK], by order:Int, phases:[(String,Phase)], pin:Bool, reverse:Bool = false, history:[Attempt] = []) -> [APK] {
        // Model sessions are newest first. An active instance outranks any completed one.
        var states:[String:Phase]=[:]
        for (path,phase) in phases {
            if let prior=states[path], !phase.active || prior.rank <= phase.rank { continue }
            states[path]=phase
        }
        var ranks:[String:Int]=[:]
        if order==6 {
            for file in files {
                if let phase=states[file.id], phase.active { ranks[file.id]=phase.rank }
                else if let ok=Compatibility(file,history:history).latestSuccessful { ranks[file.id]=ok ? 3:4 }
                else if case .failed = states[file.id] { ranks[file.id]=4 }
                else { ranks[file.id]=5 }
            }
        }
        return files.sorted { left,right in
            let active=states[left.id]?.active ?? false
            if pin && active != (states[right.id]?.active ?? false) { return active }
            let (a,b) = reverse ? (right,left) : (left,right)
            let x=ranks[a.id] ?? 5, y=ranks[b.id] ?? 5
            switch order {
            case 1 where a.size != b.size: return a.size>b.size
            case 2: return a.id<b.id
            case 6 where x != y: return x<y
            case 5 where a.modified != b.modified: return (a.modified ?? .distantPast) > (b.modified ?? .distantPast)
            case 4 where a.added != b.added: return (a.added ?? .distantPast) > (b.added ?? .distantPast)
            default:
                let cmp=a.name.localizedStandardCompare(b.name)
                return cmp == .orderedSame ? a.id<b.id : cmp == .orderedAscending
            }
        }
    }
}
