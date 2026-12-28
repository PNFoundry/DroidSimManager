import Foundation

public enum InspectorPage: String, CaseIterable, Sendable {
    case overview, manifest, permissions, activities, services, receivers, providers, filters, links, signature, files, dex, libraries, resources
}

public struct Manifest: Sendable {
    public let xml: String
    public let sections: [InspectorPage:[String]]
    public let targetSDK: String?
    public let package: String?

    private final class Node {
        let name: String
        let indent: Int
        var attributes: [(String,String)] = []
        var children: [Node] = []
        init(_ name:String,_ indent:Int) { self.name=name; self.indent=indent }
        func attr(_ key:String) -> String? { attributes.first { $0.0 == "android:"+key }?.1 }
        var detail: String {
            attributes.filter { $0.0 != "android:name" }.map { $0.0.replacingOccurrences(of:"android:",with:"") + "=" + $0.1 }.joined(separator:"  ")
        }
        func write(_ depth:Int,_ output:inout String) throws {
            let pad = String(repeating:"  ",count:depth)
            output += pad + "<" + name
            for (key,value) in attributes {
                let escaped = value.replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"\"",with:"&quot;")
                    .replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:">",with:"&gt;")
                output += " " + key + "=\"" + escaped + "\""
            }
            guard output.utf8.count < 8_388_608 else { throw ArchiveError.limit }
            if children.isEmpty { output += " />\n"; return }
            output += ">\n"
            for child in children { try child.write(depth+1,&output) }
            output += pad + "</" + name + ">\n"
        }
    }

    // aapt2's decoded tree preserves typed values and numeric resource references.
    // Reconstruct display XML without reparsing APK-controlled DTDs or entities.
    public init(tree:String) throws {
        guard tree.utf8.count <= 8_388_608 else { throw ArchiveError.limit }
        var namespaces = ["http://schemas.android.com/apk/res/android":"android"]
        var root:Node?, stack:[Node] = [], nodes = 0
        let identifier = try NSRegularExpression(pattern:#"^[A-Za-z_][A-Za-z0-9._-]{0,255}$"#)
        func valid(_ name:String) -> Bool {
            identifier.firstMatch(in:name,range:NSRange(name.startIndex...,in:name)) != nil
        }
        for row in tree.split(separator:"\n") {
            try Task.checkCancellation()
            let line = row.drop(while:{$0==" "})
            let depth = row.utf8.count - line.utf8.count
            if line.hasPrefix("N: "), let pair = line.dropFirst(3).split(separator:" ").first {
                let ns = pair.split(separator:"=",maxSplits:1)
                if ns.count==2,valid(String(ns[0])),namespaces.count<32 { namespaces[String(ns[1])] = String(ns[0]) }
            } else if line.hasPrefix("E: ") {
                nodes += 1
                guard nodes<=40000,let tag = line.dropFirst(3).split(separator:" ").first,valid(String(tag)) else { throw ArchiveError.corrupt }
                let node = Node(String(tag),depth)
                while let last=stack.last,last.indent>=depth { stack.removeLast() }
                guard stack.count<64 else { throw ArchiveError.limit }
                if let parent = stack.last { parent.children.append(node) }
                else if root==nil { root=node }
                else { throw ArchiveError.corrupt }
                stack.append(node)
            } else if line.hasPrefix("A: "),let node=stack.last {
                let parts = line.dropFirst(3).split(separator:"=",maxSplits:1,omittingEmptySubsequences:false)
                guard parts.count==2,node.attributes.count<256 else { throw ArchiveError.corrupt }
                var key = String(parts[0].prefix(while:{$0 != "("}))
                if let colon = key.lastIndex(of:":") {
                    let prefix = String(key[..<colon])
                    let name = String(key[key.index(after:colon)...])
                    guard let ns=namespaces[prefix] ?? namespaces.values.first(where:{$0==prefix}), valid(name) else { throw ArchiveError.corrupt }
                    key = ns + ":" + name
                } else if !valid(key) { throw ArchiveError.corrupt }
                guard !node.attributes.contains(where:{$0.0==key}) else { throw ArchiveError.corrupt }
                var value = String(parts[1])
                if let raw = value.range(of:" (Raw: \"",options:.backwards),value.hasSuffix("\")") {
                    value = String(value[..<raw.lowerBound])
                }
                if value.hasPrefix("\""),value.hasSuffix("\""),value.count>=2 { value = String(value.dropFirst().dropLast()) }
                node.attributes.append((key,value))
            }
        }
        guard let root,root.name=="manifest" else { throw ArchiveError.corrupt }
        for (uri,prefix) in namespaces.sorted(by:{$0.key>$1.key}) {
            guard !root.attributes.contains(where:{$0.0=="xmlns:"+prefix}) else { throw ArchiveError.corrupt }
            root.attributes.insert(("xmlns:"+prefix,uri),at:0)
        }
        var xml = "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n"
        try root.write(0,&xml)
        self.xml = xml
        package = root.attributes.first(where:{$0.0=="package"})?.1
        targetSDK = root.children.first(where:{$0.name=="uses-sdk"})?.attr("targetSdkVersion")
        var groups:[InspectorPage:[String]] = [:]
        for permission in root.children where ["uses-permission","uses-permission-sdk-23","permission","permission-group","uses-permission-sdk-m"].contains(permission.name) {
            groups[.permissions,default:[]].append((permission.attr("name") ?? "?") + "\n" + permission.name + "  " + permission.detail)
        }
        let kinds:[String:InspectorPage] = ["activity":.activities,"activity-alias":.activities,"provider":.providers,"receiver":.receivers,"service":.services]
        for app in root.children where app.name=="application" {
            for component in app.children {
                guard let group=kinds[component.name] else { continue }
                let name = component.attr("name") ?? "?"
                let title = String(name.prefix(512))
                let filters = component.children.filter { $0.name=="intent-filter" }
                groups[group,default:[]].append(title + "\n" + component.name + "  " + component.detail + "  filters=\(filters.count)")
                for filter in filters {
                    let actions = filter.children.filter { $0.name=="action" }.compactMap { $0.attr("name") }
                    let data = filter.children.filter { $0.name=="data" }
                    let lines = filter.children.map { $0.name + "  " + ($0.attr("name") ?? $0.detail) }
                    groups[.filters,default:[]].append(([title+"  "+filter.detail]+lines).joined(separator:"\n"))
                    if actions.contains("android.intent.action.VIEW"), !data.isEmpty {
                        let web = data.contains { ["http","https"].contains($0.attr("scheme") ?? "") }
                        let verify = filter.attr("autoVerify") == "true"
                        let kind = web ? (verify ? "App Link · autoVerify requested" : "Web link") : "Deep link / VIEW"
                        // Multiple data tags contribute to one filter. Do not invent URI combinations.
                        groups[.links,default:[]].append(([kind+" · "+title]+lines).joined(separator:"\n"))
                    }
                }
            }
        }
        sections = groups
    }
}
