import Foundation

public struct Inspection: Sendable {
    public let apk: APK
    public let sha256: String
    public let manifest: Manifest?
    public let manifestError: String?
    public let signature: String
    public let verified: Bool?
    public let members: [Member]
    public let dex, libraries, resources: [Member]
    public let aapt: String?
    private let modified: Date?

    public static func libraryPaths(_ url:URL) throws -> [String] {
        try Archive(url).members.map(\.name).filter { $0.hasSuffix(".so") }
    }

    public static func readManifest(_ url:URL, tools:Tools = Tools()) async throws -> (manifest:Manifest?,problem:String) {
        let zip=try Archive(url)
        _=try zip.read("AndroidManifest.xml",limit:4194304)
        let result=await decode(url,tools:tools)
        try zip.unchanged()
        return (result.manifest,result.problem)
    }

    private static func decode(_ url:URL,tools:Tools) async -> (manifest:Manifest?,detail:String?,problem:String) {
        var manifest: Manifest?, errorText: String?
        var problem="aapt2 missing. Install Android SDK Build Tools."
        if let aapt = tools.aapt {
            do {
                let cmd = Command(aapt,["dump","xmltree",url.path,"--file","AndroidManifest.xml"])
                let tree = try await Runner().bytes(cmd,timeout:15,limit:8388609)
                guard tree.count<=8388608 else { throw ArchiveError.limit }
                manifest = try Manifest(tree:String(decoding:tree,as:UTF8.self))
            } catch {
                errorText = error.localizedDescription
                switch error {
                case ArchiveError.limit: problem="Manifest exceeds safe XML size or nesting limits."
                case ArchiveError.corrupt: problem="Unsupported or malformed aapt2 XML tree."
                case Failure.timeout: problem="aapt2 timed out while reading the manifest."
                default: problem="aapt2 could not read this manifest. Check APK Inspector."
                }
            }
        } else { errorText = "aapt2 · Android SDK Build Tools" }
        return (manifest,errorText,manifest == nil ? problem : "")
    }

    public static func inspect(_ url:URL, tools:Tools = Tools()) async throws -> Inspection {
        let zip = try Archive(url)
        _ = try zip.read("AndroidManifest.xml",limit:4194304)
        let modified = try url.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate
        let sha = try zip.sha256()
        let (manifest,errorText,_)=await decode(url,tools:tools)
        try Task.checkCancellation()
        var metadata=""
        if let aapt=tools.aapt {
            if let bytes = try? await Runner().bytes(Command(aapt,["dump","badging",url.path]),timeout:12,limit:1048577),
               bytes.count<=1048576 { metadata = String(decoding:bytes,as:UTF8.self) }
        }
        var apk = APK(url:url,size:zip.size,metadata:metadata)
        if apk.package == nil { apk.package = manifest?.package }
        if apk.abi == nil {
            let names = Set(zip.members.compactMap { item -> String? in
                let parts = item.name.split(separator:"/")
                guard parts.count==3, parts[0]=="lib", parts[2].hasSuffix(".so") else { return nil }
                return String(parts[1])
            })
            if !names.isEmpty { apk.abi = names.sorted().joined(separator:" ") }
        }
        var verified:Bool?, signature = "apksigner.jar · Android SDK Build Tools + Android Studio JBR"
        let jbr = "/Applications/Android Studio.app/Contents/jbr/Contents/Home/bin/java"
        if let aapt = tools.aapt {
            let jar = URL(fileURLWithPath:aapt).deletingLastPathComponent().appendingPathComponent("lib/apksigner.jar").path
            if FileManager.default.isExecutableFile(atPath:jbr), FileManager.default.isReadableFile(atPath:jar) {
                let cmd = Command(jbr,["-Xmx256m","-jar",jar,"verify","--verbose","--print-certs",url.path])
                do {
                    let result = try await Runner().run(cmd,timeout:45)
                    signature = String(result.prefix(24576))
                    if result.contains("Verifies") { verified = true }
                } catch {
                    signature = error.localizedDescription
                    if signature.contains("DOES NOT VERIFY") { verified = false }
                }
            }
        }
        try Task.checkCancellation()
        try zip.unchanged()
        let files = zip.members
        return Inspection(apk:apk,sha256:sha,manifest:manifest,manifestError:errorText,signature:signature,
                          verified:verified,members:files,dex:files.filter { $0.name.lowercased().hasSuffix(".dex") },
                          libraries:files.filter { $0.name.hasSuffix(".so") },resources:files.filter(\.isResource),
                          aapt:tools.aapt,modified:modified)
    }

    public enum Preview: Sendable { case image(Data), text(String) }
    public func preview(_ item:Member) async throws -> Preview {
        let url = URL(fileURLWithPath:apk.id)
        let zip = try Archive(url)
        guard zip.size == apk.size, try url.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate == modified,
              item.isResource else { throw ArchiveError.changed }
        let name = item.name
        if name == "resources.arsc", let aapt {
            let data = try await Runner().bytes(Command(aapt,["dump","resources",url.path]),timeout:8,limit:1048577)
            guard data.count <= 1048576 else { throw ArchiveError.limit }
            return .text(String(decoding:data,as:UTF8.self))
        }
        let data = try zip.read(name,limit:2097152)
        let ext = name.split(separator:".").last?.lowercased()
        if ["jpg","jpeg","png","webp","gif"].contains(ext) { return .image(data) }
        if ext=="xml", name.hasPrefix("res/"), let aapt, data.starts(with:[3,0]) {
            let cmd = Command(aapt,["dump","xmltree",url.path,"--file",name])
            let tree = try await Runner().bytes(cmd,timeout:8,limit:524289)
            guard tree.count <= 524288 else { throw ArchiveError.limit }
            return .text(String(decoding:tree,as:UTF8.self))
        }
        if !data.prefix(512).contains(0), let text = String(data:data.prefix(131072),encoding:.utf8) { return .text(text) }
        return .text(data.prefix(512).map { String(format:"%02x",$0) }.joined(separator:" "))
    }
}
