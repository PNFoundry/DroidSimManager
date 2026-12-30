import Foundation
import Darwin

/// A destination is always derived from a known package, never from a saved path.
public struct LocalPackage:Identifiable,Equatable,Sendable {
    public let step:SetupStep
    public let version:String
    public let revision:String?
    public func matches(_ other:LocalPackage) -> Bool {
        step==other.step && original==other.original && revision != nil && revision==other.revision
    }
    public let location:URL
    public let original:URL
    public let identity:String
    public let savedAt:Date?
    public var id:String { location.path }
    public var title:String {
        switch step {
        case .pack: return "apksim · CLI "+version
        case .build: return "Build Tools "+version+" · aapt2"
        case .adb: return "Platform Tools · ADB "+(revision ?? "")
        case .cli: return "Android CLI"
        }
    }
}

public enum PackageFailure:Error { case unsafe, occupied, changed, move }

public struct EnvironmentRepair:Equatable,Sendable {
    public let path:String
    private let device:dev_t
    private let inode:ino_t
    private let birth:Int
    private let nanos:Int

    private static func eligible(_ s:stat)->Bool {
        s.st_uid==getuid() && s.st_mode & S_IFMT == S_IFDIR && s.st_mode & 0o7777 == 0o755
    }

    public init?(path:String) {
        let name=URL(fileURLWithPath:path).lastPathComponent
        guard name.range(of:#"^\.pn-droidsim-[0-9a-f]{12}$"#,options:.regularExpression) != nil else {return nil}
        var s=stat()
        guard lstat(path,&s)==0,Self.eligible(s) else {return nil}
        self.path=path
        device=s.st_dev;inode=s.st_ino
        birth=s.st_birthtimespec.tv_sec;nanos=s.st_birthtimespec.tv_nsec
    }

    public func apply() throws {
        let fd=open(path,O_RDONLY|O_DIRECTORY|O_NOFOLLOW_ANY|O_CLOEXEC)
        guard fd>=0 else {throw PackageFailure.unsafe}
        defer {close(fd)}
        var s=stat()
        guard fstat(fd,&s)==0,Self.eligible(s),device==s.st_dev,inode==s.st_ino,
              birth==s.st_birthtimespec.tv_sec,nanos==s.st_birthtimespec.tv_nsec else {throw PackageFailure.changed}
        guard fchmod(fd,0o700)==0 else {throw PackageFailure.unsafe}
    }
}

public struct PackageStore:Sendable {
    let home:URL
    public init() { home=URL(fileURLWithPath:NSHomeDirectory(),isDirectory:true) }
    public init(home:URL) { self.home=home }
    public var vault:URL { home.appendingPathComponent("Library/Application Support/dev.pn.droidsim.manager/Removed",isDirectory:true) }
    private var sdk:URL { home.appendingPathComponent("Library/Android/sdk",isDirectory:true) }
    private func root(_ step:SetupStep,_ version:String) -> URL? {
        guard Tools.version(version)==version,version.utf8.count<64 else { return nil }
        switch step {
        case .pack: return home.appendingPathComponent(".android/cli/packs/"+version+"/apksim",isDirectory:true)
        case .build: return sdk.appendingPathComponent("build-tools/"+version,isDirectory:true)
        case .adb: return version=="1.0" ? sdk.appendingPathComponent("platform-tools",isDirectory:true) : nil
        case .cli: return nil
        }
    }
    private func directory(_ url:URL) throws -> Int32 {
        let fd=open(url.path,O_RDONLY|O_DIRECTORY|O_NOFOLLOW_ANY|O_CLOEXEC)
        guard fd>=0 else { throw PackageFailure.unsafe }
        var state=stat()
        guard fstat(fd,&state)==0,state.st_uid==getuid() else { close(fd); throw PackageFailure.unsafe }
        return fd
    }
    private func snapshot(_ step:SetupStep,_ version:String,saved:URL?=nil,at:Date?=nil) -> LocalPackage? {
        guard let original=root(step,version) else { return nil }
        let url=saved ?? original
        guard let fd=try? directory(url) else { return nil }
        defer { close(fd) }
        var state=stat(),tool=stat()
        let marker=step == .pack ? "lib/apksim/tools/apksim" : step == .adb ? "adb":"aapt2"
        let file=openat(fd,marker,O_RDONLY|O_NONBLOCK|O_NOFOLLOW_ANY|O_CLOEXEC)
        guard file>=0 else { return nil }
        defer { close(file) }
        guard fstat(fd,&state)==0,fstat(file,&tool)==0,tool.st_mode & S_IFMT == S_IFREG,
              tool.st_uid==getuid(),tool.st_mode & 0o111 != 0 else { return nil }
        if step == .pack {
            let bin=url.appendingPathComponent("bin/apksim")
            guard (try? FileManager.default.destinationOfSymbolicLink(atPath:bin.path))=="../lib/apksim/tools/apksim" else { return nil }
        } else {
            var props=stat()
            guard fstatat(fd,"source.properties",&props,AT_SYMLINK_NOFOLLOW)==0,
                  props.st_mode & S_IFMT == S_IFREG else { return nil }
        }
        let identity="\(state.st_dev)-\(state.st_ino)-\(tool.st_ino)-\(tool.st_size)-\(tool.st_mtimespec.tv_sec)-\(tool.st_mtimespec.tv_nsec)"
        var revision:String? = step == .adb ? nil : version
        if step == .adb {
            let source=openat(fd,"source.properties",O_RDONLY|O_CLOEXEC|O_NOFOLLOW|O_NONBLOCK)
            if source>=0 {
                let file=FileHandle(fileDescriptor:source,closeOnDealloc:true)
                defer { try? file.close() }
                if let data=try? file.read(upToCount:16384),let props=String(data:data,encoding:.utf8) {
                    for line in props.components(separatedBy:.newlines) {
                        let parts=line.components(separatedBy:"=").map { $0.trimmingCharacters(in:.whitespaces) }
                        if parts.count==2,parts[0]=="Pkg.Revision" { revision=Tools.version(parts[1]) }
                    }
                }
            }
        }
        return LocalPackage(step:step,version:version,revision:revision,location:url,original:original,identity:identity,savedAt:at)
    }
    public func installed(_ tools:Tools) -> [LocalPackage] {
        var result=[LocalPackage]()
        if let pack=tools.pack {
            let path=URL(fileURLWithPath:pack)
            let version=path.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().lastPathComponent
            if let p=snapshot(.pack,version),p.original.appendingPathComponent("bin/apksim").path==pack { result.append(p) }
        }
        guard tools.sdkRoot==sdk.path else { return result }
        if let p=snapshot(.adb,"1.0"),p.original.appendingPathComponent("adb").path==tools.adb { result.append(p) }
        if let bin=tools.aapt,let p=snapshot(.build,URL(fileURLWithPath:bin).deletingLastPathComponent().lastPathComponent),
           p.original.appendingPathComponent("aapt2").path==bin { result.append(p) }
        return result
    }
    // Never adopt an existing installation merely because its version changed.
    public func installationTarget(_ step:SetupStep,tools:Tools,cliVersion:String?) throws -> URL? {
        guard step != .cli else { return nil }
        if step != .pack && tools.sdkRoot != sdk.path { return nil }
        try requireAbsent(step,cliVersion:cliVersion)
        return root(step,step == .pack ? cliVersion ?? "" : step == .build ? "36.1.0" : "1.0")
    }
    public func receiptCandidate(_ step:SetupStep,target:URL) -> LocalPackage? {
        let version = step == .adb ? "1.0" : step == .pack ? target.deletingLastPathComponent().lastPathComponent : target.lastPathComponent
        guard let item=snapshot(step,version),item.original.path==target.path else { return nil }
        return item
    }
    public func managedInstallations(_ ledger:PackageLedger) -> [LocalPackage] {
        inventory().filter {ledger.owns($0)}
    }
    public func inventory() -> [LocalPackage] {
        var items=[LocalPackage]()
        for (step,base) in [(SetupStep.pack,home.appendingPathComponent(".android/cli/packs")),(.build,sdk.appendingPathComponent("build-tools"))] {
            guard let fd=try? directory(base) else { continue }
            defer { close(fd) }
            for version in ((try? FileManager.default.contentsOfDirectory(atPath:base.path)) ?? []).prefix(512) {
                if let p=snapshot(step,version) { items.append(p) }
            }
        }
        if let p=snapshot(.adb,"1.0") { items.append(p) }
        return items
    }
    public func backups() -> [LocalPackage] {
        guard let fd=try? directory(vault) else { return [] }
        defer { close(fd) }
        let names=(try? FileManager.default.contentsOfDirectory(atPath:vault.path)) ?? []
        return names.compactMap { name -> LocalPackage? in
            let parts=name.components(separatedBy:"_")
            guard parts.count==4, let step=SetupStep(rawValue:parts[0]),let time=Int(parts[2]),
                  time>0,time<99999999999,UUID(uuidString:parts[3]) != nil else { return nil }
            return snapshot(step,parts[1],saved:vault.appendingPathComponent(name,isDirectory:true),
                            at:Date(timeIntervalSince1970:Double(time)))
        }.sorted { ($0.savedAt ?? .distantPast) > ($1.savedAt ?? .distantPast) }
    }
    private func verify(_ item:LocalPackage) throws {
        if item.savedAt != nil {
            guard item.location.deletingLastPathComponent().path==vault.path,
                  backups().contains(item) else { throw PackageFailure.changed }
        } else if snapshot(item.step,item.version) != item { throw PackageFailure.changed }
    }
    private func ensureVault() throws {
        var fd=try directory(home)
        defer { close(fd) }
        for name in ["Library","Application Support","dev.pn.droidsim.manager","Removed"] {
            guard mkdirat(fd,name,0o700)==0 || errno==EEXIST else { throw PackageFailure.unsafe }
            let child=openat(fd,name,O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC)
            guard child>=0 else { throw PackageFailure.unsafe }
            close(fd); fd=child
            var state=stat()
            guard fstat(fd,&state)==0,state.st_uid==getuid() else { throw PackageFailure.unsafe }
        }
    }
    private func transfer(_ item:LocalPackage,to dest:URL) throws {
        let src=item.location
        let a=try directory(src.deletingLastPathComponent())
        defer { close(a) }
        let b=try directory(dest.deletingLastPathComponent())
        defer { close(b) }
        try verify(item)
        guard renameatx_np(a,src.lastPathComponent,b,dest.lastPathComponent,UInt32(RENAME_EXCL))==0 else {
            throw errno==EEXIST || errno==ENOTEMPTY ? PackageFailure.occupied : PackageFailure.move
        }
    }
    @discardableResult func remove(_ item:LocalPackage) throws -> LocalPackage {
        guard item.savedAt==nil else { throw PackageFailure.unsafe }
        try ensureVault()
        let time=Int(Date().timeIntervalSince1970)
        let name=[item.step.rawValue,item.version,String(time),UUID().uuidString].joined(separator:"_")
        let dest=vault.appendingPathComponent(name,isDirectory:true)
        try transfer(item,to:dest)
        guard let copy=snapshot(item.step,item.version,saved:dest,at:Date(timeIntervalSince1970:Double(time))),copy.identity==item.identity else { throw PackageFailure.changed }
        return copy
    }
    public func restore(_ item:LocalPackage) throws {
        guard item.savedAt != nil else { throw PackageFailure.unsafe }
        try transfer(item,to:item.original)
    }
    public func trashBackup(_ item:LocalPackage) throws {
        guard item.savedAt != nil else { throw PackageFailure.unsafe }
        try verify(item)
        try FileManager.default.trashItem(at:item.location,resultingItemURL:nil)
    }
    public func usage(_ item:LocalPackage) -> Int64? {
        guard (try? verify(item)) != nil else { return nil }
        return Self.size(item.location)
    }
    private static func size(_ root:URL) -> Int64? {
        let keys:Set<URLResourceKey>=[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]
        var failed=false
        guard let iterator=FileManager.default.enumerator(at:root,includingPropertiesForKeys:Array(keys),options:[],errorHandler:{ _,_ in failed=true; return false }) else { return nil }
        var bytes:Int64=0, count=0
        for case let file as URL in iterator {
            count+=1
            guard count<=50000,!Task.isCancelled,let info=try? file.resourceValues(forKeys:keys) else { return nil }
            if info.isSymbolicLink==true { iterator.skipDescendants(); continue }
            if info.isRegularFile==true,let n=info.fileSize { bytes+=Int64(n) }
        }
        return failed ? nil : bytes
    }
    public func residuals(_ ids:[String]) -> [URL] {
        ids.compactMap { id in
            guard id.range(of:#"^pn-[a-f0-9]{24}$"#,options:.regularExpression) != nil else { return nil }
            let url=home.appendingPathComponent(".apksim/run/"+id,isDirectory:true)
            guard let fd=try? directory(url) else { return nil }
            close(fd)
            return url
        }
    }
}

public struct PackageLedger {
    private let defaults:UserDefaults
    private let key="pn.installs.v1"
    public init(_ defaults:UserDefaults = .standard) { self.defaults=defaults }
    private var entries:[String:String] { defaults.dictionary(forKey:key) as? [String:String] ?? [:] }
    private func keyFor(_ p:LocalPackage) -> String { p.original.path+"|"+p.identity }
    public func owns(_ p:LocalPackage) -> Bool { entries[keyFor(p)] != nil }
    public func record(_ p:LocalPackage) {
        var items=entries
        items[keyFor(p)]=ISO8601DateFormatter().string(from:Date())
        defaults.set(items,forKey:key)
    }
    public func forget(_ p:LocalPackage) {
        var items=entries
        items.removeValue(forKey:keyFor(p))
        defaults.set(items,forKey:key)
    }
    public func installedAt(_ p:LocalPackage) -> String? { entries[keyFor(p)] }
}

extension PackageStore {
    // The receipt and current filesystem snapshot must agree in either environment.
    public func removeOwned(_ items:[LocalPackage],ledger:PackageLedger) throws {
        guard !items.isEmpty,items.allSatisfy({ ledger.owns($0) && $0.savedAt==nil }) else { throw PackageFailure.unsafe }
        for item in items { try verify(item) }
        var completed=[LocalPackage]()
        do {
            for item in items { completed.append(try remove(item)) }
        } catch {
            for entry in completed.reversed() { try? restore(entry) }
            throw error
        }
    }
    public func requireAbsent(_ step:SetupStep,cliVersion:String?) throws {
        if step == .cli { return }
        let version = step == .pack ? cliVersion : step == .build ? "36.1.0" : "1.0"
        guard let version,let target=root(step,version) else { throw PackageFailure.unsafe }
        var parent=target.deletingLastPathComponent()
        var state=stat()
        guard lstat(target.path,&state) != 0,errno==ENOENT else { throw PackageFailure.occupied }
        while parent.path != home.path {
            if lstat(parent.path,&state)==0 { break }
            guard errno==ENOENT,parent.path.hasPrefix(home.path+"/") else { throw PackageFailure.unsafe }
            parent=parent.deletingLastPathComponent()
        }
        let fd=try directory(parent)
        close(fd)
    }
}

extension PackageStore {
    /// An opt-in whole-environment cleanup must not subsume unrelated SDKs or instances.
    public func permitsWholeEnvironment(ledger:PackageLedger,instances:Set<String>) -> Bool {
        guard home.lastPathComponent.range(of:#"^\.pn-droidsim-[0-9a-f]{12}$"#,options:.regularExpression) != nil else { return false }
        let installed=managedInstallations(ledger)
        func only(_ dir:URL,_ allowed:Set<String>)->Bool {
            var s=stat()
            if lstat(dir.path,&s) != 0 { return errno==ENOENT }
            guard let fd=try? directory(dir) else { return false }
            defer { close(fd) }
            guard let names=try? FileManager.default.contentsOfDirectory(atPath:dir.path) else { return false }
            return names.allSatisfy { $0==".DS_Store" || allowed.contains($0) }
        }
        let android=home.appendingPathComponent(".android")
        let packs=android.appendingPathComponent("cli/packs")
        let cliPacks=installed.filter{$0.step == .pack}
        let builds=installed.filter{$0.step == .build}
        var sdkNames:Set<String>=["build-tools",".temp",".knownPackages"]
        if installed.contains(where:{$0.step == .adb}) { sdkNames.insert("platform-tools") }
        guard only(home,["Library",".android",".apksim"]),
              only(home.appendingPathComponent("Library"),["Android","Application Support","Caches","Preferences"]),
              only(home.appendingPathComponent("Library/Android"),["sdk"]),
              only(home.appendingPathComponent(".apksim/run"),instances),
              only(sdk,sdkNames),only(sdk.appendingPathComponent("build-tools"),Set(builds.map(\.version))),
              only(vault,Set(backups().filter{ledger.owns($0)}.map{$0.location.lastPathComponent})) else { return false }
        if let fd=try? directory(packs) {
            defer { close(fd) }
            guard let names=try? FileManager.default.contentsOfDirectory(atPath:packs.path) else { return false }
            for name in names where name != "lock" && name != ".DS_Store" {
                guard Tools.version(name)==name,
                      only(packs.appendingPathComponent(name),cliPacks.contains(where:{$0.version==name}) ? ["apksim"]:[]) else { return false }
            }
        } else if FileManager.default.fileExists(atPath:packs.path) { return false }
        return true
    }
}
