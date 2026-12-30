import Foundation
import CryptoKit

public struct APK: Identifiable, Sendable, Codable {
    public let url: URL
    public var id: String { url.path }
    public var package: String?, version: String?, code: String?, minSDK: String?, abi: String?, label: String?
    public var icon: Data?, installed: Bool?
    public let size: Int
    public var activities: [String] = []
    public internal(set) var markers: [String] = []
    public mutating func inspectLibraries(_ list:String) {
        let names = Set(list.split(separator:"\n").compactMap { path -> String? in
            let parts = path.split(separator:"/")
            guard parts.count == 3, parts[0] == "lib" else { return nil }
            return String(parts[2])
        })
        for (lib,tag) in [("libflutter.so","Flutter"),("libreactnative.so","React Native"),
                          ("libreactnativejni.so","React Native"),("libhermes.so","Hermes"),
                          ("libunity.so","Unity"),("libbreakpad.so","Breakpad")] {
            if names.contains(lib), !markers.contains(tag) { markers.append(tag) }
        }
    }
    public var hasActivities: Bool?
    public var separateData = false
    public var named: NamedInstance?
    // MCP snapshots get new temporary paths. Preserve their named identity without aapt2.
    var testOwner:String?
    public var primary: APK {
        var file = self
        file.separateData = false
        file.named = nil
        return file
    }
    public var modified: Date?
    public var added: Date?
    public var name: String { label ?? url.lastPathComponent }
    public var instance: String {
        let owner = package ?? testOwner ?? id
        let key: String
        if let named { key = "named:" + named.id.uuidString + ":" + owner }
        else { key = separateData ? "file:" + owner + ":" + id : owner }
        let hash = SHA256.hash(data: Data(key.utf8))
        return "pn-" + hash.prefix(12).map { String(format:"%02x", $0) }.joined()
    }
    public func matches(_ text: String) -> Bool {
        text.isEmpty || [name,id,package ?? ""].contains { $0.localizedCaseInsensitiveContains(text) }
    }
    public init(url: URL, size: Int, metadata: String = "") {
        self.url = url
        self.size = size
        for line in metadata.components(separatedBy: .newlines) {
            func value(_ key: String) -> String? {
                guard let part = line.range(of: key + "'") else { return nil }
                let s = String(line[part.upperBound...].prefix { $0 != "'" })
                return s.isEmpty ? nil : s
            }
            if line.hasPrefix("package:") {
                package = value("name=")
                code = value("versionCode=")
                version = value("versionName=")
            } else if line.hasPrefix("application:") {
                label = value("label=")
            } else if line.hasPrefix("application-label:") {
                label = value(":")
            } else if line.hasPrefix("native-code:") {
                abi = line.dropFirst(12).replacingOccurrences(of: "'", with: "").trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("minSdkVersion:") || line.hasPrefix("sdkVersion:") {
                minSDK = value(":")
            }
        }
    }
}

public actor Scanner {
    struct Stamp: Equatable, Codable {
        let size:Int
        let modified:Date
        let added:Date?
        let tool:String?
        let change:String
    }
    struct Entry:Codable { let stamp:Stamp; var file:APK }
    var cache:[URL:Entry]=[:]
    private let storage:URL?
    private var loaded=false
    private let limit=16*1024*1024
    public init() { storage=nil }
    public init(storage:URL?) { self.storage=storage }

    public func clearCache() throws {
        if let storage, unlink(storage.path) != 0 && errno != ENOENT { throw PackageFailure.move }
        loaded=true
        cache.removeAll()
    }
    private func load() {
        guard !loaded,let storage else { return }
        loaded=true
        let fd=open(storage.path,O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC)
        guard fd>=0 else { return }
        let handle=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        defer { try? handle.close() }
        var state=stat()
        guard fstat(fd,&state)==0,state.st_mode & S_IFMT == S_IFREG,state.st_uid==getuid(),state.st_nlink==1,state.st_size<=limit,
              let data=try? handle.read(upToCount:limit+1),data.count<=limit,
              let rows=try? PropertyListDecoder().decode([Entry].self,from:data) else { return }
        for var row in rows {
            guard row.file.url.isFileURL, row.file.testOwner==nil, row.file.named==nil, !row.file.separateData,
                  row.file.size==row.stamp.size, row.file.modified==row.stamp.modified else { continue }
            row.file.installed=nil
            cache[row.file.url]=row
        }
    }
    private func persist() {
        guard let storage else { return }
        let encoder=PropertyListEncoder()
        var bytes=0
        var rows=[Entry]()
        for entry in cache.values {
            guard let size=try? encoder.encode(entry).count,bytes+size<=limit else { continue }
            bytes+=size
            rows.append(entry)
        }
        guard let data=try? encoder.encode(rows),data.count<=limit else { return }
        do {
            try FileManager.default.createDirectory(at:storage.deletingLastPathComponent(),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            try data.write(to:storage,options:.atomic)
        } catch { /* The catalog also works without a disk cache. */ }
    }
    // Finder may supply a file outside the catalog. Never enumerate or cache its siblings.
    public func single(_ url:URL, tool:String?) async throws -> APK {
        var before=stat()
        guard url.isFileURL, url.pathExtension.lowercased()=="apk",
              lstat(url.path,&before)==0, before.st_mode & S_IFMT == S_IFREG else {
            throw Failure.unavailable(url.lastPathComponent)
        }
        let stamp=Stamp(size:Int(before.st_size),modified:try url.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate ?? .distantPast,
                        added:nil,tool:tool,change:"")
        let apk=try await parse(url,stamp:stamp,strict:true)
        var after=stat()
        guard lstat(url.path,&after)==0, before.st_dev==after.st_dev, before.st_ino==after.st_ino,
              before.st_ctimespec.tv_sec==after.st_ctimespec.tv_sec,
              before.st_ctimespec.tv_nsec==after.st_ctimespec.tv_nsec else { throw Failure.unavailable(url.lastPathComponent) }
        return apk
    }
    private func parse(_ url:URL,stamp:Stamp,strict:Bool) async throws -> APK {
        let tool=stamp.tool
        let archive = try? Archive(url)
        let validated = (try? archive?.read("AndroidManifest.xml",limit:4194304)) != nil
        if strict && !validated { throw Failure.unavailable("AndroidManifest.xml") }
        let raw = if let tool, validated { (try? await Runner().run(Command(tool, ["dump","badging",url.path]), timeout: 8)) ?? "" } else { "" }
        var apk = APK(url: url, size: stamp.size, metadata: raw)
        apk.modified = stamp.modified == .distantPast ? nil : stamp.modified
        apk.added = stamp.added
        if let tool, apk.package != nil {
            let cmd = Command(tool, ["dump","xmltree",url.path,"--file","AndroidManifest.xml"])
            if let data = try? await Runner().bytes(cmd,timeout:8,limit:2097153), data.count <= 2097152 {
                apk.inspectManifest(String(decoding:data,as:UTF8.self))
            }
        }
        if apk.abi != nil, let archive {
            apk.inspectLibraries(archive.members.lazy.map(\.name).filter { $0.hasSuffix(".so") }.joined(separator:"\n"))
        }
        if let archive {
            for name in APK.iconCandidates(raw, members:archive.members.lazy.map(\.name)) {
                guard let bytes = try? archive.read(name,limit:524288), thumbnail(bytes,104) != nil else { continue }
                apk.icon = bytes
                break
            }
        }
        if apk.icon == nil, let archive, let tool,validated {
            let artwork=LauncherArtwork(archive:archive,tool:tool)
            for xml in LauncherArtwork.candidates(raw,members:archive.members.lazy.map(\.name)) {
                try Task.checkCancellation()
                if let image=try? await artwork.render(xml) { apk.icon=image; break }
            }
        }
        try Task.checkCancellation()
        return apk
    }
    public func scan(_ folder: URL, tool: String?, engine: Engine? = nil, force: Bool = false,
                     checkInstalled:Bool=false, changedInstance:String?=nil, cachedOnly:Bool=false,
                     progress:(@Sendable ([APK]) async -> Void)?=nil) async throws -> [APK] {
        load()
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey,.contentModificationDateKey,.addedToDirectoryDateKey,.creationDateKey]
        let urls = try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])
        var next:[URL:Entry]=[:]
        var pending:[(URL,Stamp)]=[]
        var checks=Set<URL>()
        for url in urls where url.pathExtension.lowercased() == "apk" {
            try Task.checkCancellation()
            var state=stat()
            guard lstat(url.path,&state)==0,state.st_mode & S_IFMT == S_IFREG,
                  let info = try? url.resourceValues(forKeys: keys), info.isRegularFile == true, info.isSymbolicLink != true else { continue }
            let stamp=Stamp(size:Int(state.st_size),modified:info.contentModificationDate ?? .distantPast,
                            added:info.addedToDirectoryDate ?? info.creationDate,tool:tool,
                            change:"\(state.st_dev)-\(state.st_ino)-\(state.st_ctimespec.tv_sec)-\(state.st_ctimespec.tv_nsec)")
            if !force,let item=cache[url],item.stamp==stamp {
                next[url]=item
                if checkInstalled || (changedInstance != nil && item.file.instance==changedInstance) { checks.insert(url) }
            } else { pending.append((url,stamp)); checks.insert(url) }
        }
        if cachedOnly { return next.values.map(\.file) }
        let dirty = !pending.isEmpty || cache.count != next.count
        if !next.isEmpty && !pending.isEmpty { await progress?(next.values.map(\.file)) }
        for (url,stamp) in pending {
            try Task.checkCancellation()
            let apk = try await parse(url,stamp:stamp,strict:false)
            next[url]=Entry(stamp:stamp,file:apk)
            if next.count==1 || next.count%5==0 { await progress?(next.values.map(\.file)) }
        }
        try Task.checkCancellation()
        if dirty {
            cache=next
            persist()
        }
        if !checks.isEmpty { await progress?(next.values.map(\.file)) }
        for url in checks {
            try Task.checkCancellation()
            guard var item=next[url] else { continue }
            let dir = (engine?.runRoot.path ?? NSHomeDirectory()+"/.apksim/run") + "/" + item.file.instance
            if !fm.fileExists(atPath: dir) { item.file.installed=false }
            else if let engine { item.file.installed=try? await engine.installed(item.file) }
            next[url]=item
        }
        try Task.checkCancellation()
        cache=next
        return next.values.map(\.file)
    }
    public func copy(_ urls: [URL], into folder: URL) throws {
        for url in urls where url.isFileURL && url.pathExtension.lowercased() == "apk" {
            let info = try url.resourceValues(forKeys: [.isRegularFileKey,.isSymbolicLinkKey])
            guard info.isRegularFile == true, info.isSymbolicLink != true else { throw Failure.unavailable(url.path) }
            try FileManager.default.copyItem(at: url, to: folder.appendingPathComponent(url.lastPathComponent))
        }
    }
}

extension APK {
    // aapt2 badging may omit launchers declared as activity-alias.
    // Only offer explicit, exported components from this APK to the user.
    public mutating func inspectManifest(_ xml: String) {
        guard xml.contains("E: manifest "), xml.contains("E: application ") else { return }
        for (token,tag) in [("com.google.android.gms.","GMS"),("com.google.firebase.","Firebase"),
                            ("io.flutter.","Flutter"),("com.facebook.react.","React Native")] {
            if xml.contains(token), !markers.contains(tag) { markers.append(tag) }
        }
        var component = false, exported = false, enabled = true
        var name: String?
        hasActivities = false
        activities = []
        func commit() {
            if component, exported, enabled, let name,
               name.range(of: #"^[A-Za-z_.$][A-Za-z0-9_.$]*$"#, options:.regularExpression) != nil,
               !activities.contains(name) {
                activities.append(name)
            }
        }
        for row in xml.split(separator:"\n") {
            let line = row.drop(while: { $0 == " " })
            if line.hasPrefix("E: ") {
                commit()
                component = line.hasPrefix("E: activity ") || line.hasPrefix("E: activity-alias ")
                if component { hasActivities = true }
                exported = false
                enabled = true
                name = nil
            } else if component {
                if line.contains(":name(0x01010003)=") { name = line.split(separator:"\"").dropFirst().first.map(String.init) }
                if line.contains(":exported(0x01010010)=true") { exported = true }
                if line.contains(":enabled(0x0101000e)=false") { enabled = false }
            }
        }
        commit()
    }
}

public extension APK {
    var separateID:String {
        var build=primary
        build.separateData=true
        return build.instance
    }
    func newer(in catalog:[APK]) -> APK? {
        guard let package,let current=UInt64(code ?? "") else { return nil }
        return catalog.filter { $0.package==package && (UInt64($0.code ?? "") ?? 0)>current }
            .max { (UInt64($0.code ?? "") ?? 0)<(UInt64($1.code ?? "") ?? 0) }
    }
}
