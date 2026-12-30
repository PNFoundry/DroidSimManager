import SwiftUI
import Core

struct DiskRecord:Identifiable,Codable,Sendable {
    let id:String
    let package:String
    var name:String,version:String,profile:String,slot:String
    var first:Date?,last:Date?
    var agent:Bool
    init(_ apk:APK,profile:String="",agent:Bool=false) {
        id=apk.instance; package=apk.package ?? ""
        name=apk.label ?? package; version=apk.version ?? "—"
        self.profile=profile
        slot=apk.named?.name ?? (apk.separateData ? apk.url.lastPathComponent:"")
        self.agent=agent
    }
    var label:String { slot.isEmpty ? tr("Main","Основной"):slot }
}

@MainActor @Observable final class StorageModel {
    var selected=""
    var opened:String?
    var pickOnOpen=false
    func clearEnvironment() {
        selected="";opened=nil;pickOnOpen=false;records=[];other=[];trees=[:];message=""
        revision=UUID()
    }
    var records=[DiskRecord]()
    var other=[String]()
    var trees=[String:StorageTree]()
    var revision=UUID()
    var busy=false
    var cancellable:Bool { worker != nil }
    var scanning=false
    var message=""
    var progress:CopyProgress?
    private var worker:Task<String,Error>?
    private var ticket=UUID()
#if PN_UI_TEST || PN_HISTORY_TEST || PN_AGENT_TEST
    private let store=UserDefaults(suiteName:UUID().uuidString)!
#else
    private let store=UserDefaults.standard
#endif
    private func key(_ root:URL)->String { "pn.disks.v1."+root.path }
    private func saved(_ root:URL)->[String:DiskRecord] {
        guard let data=store.data(forKey:key(root)) else { return [:] }
        return (try? JSONDecoder().decode([String:DiskRecord].self,from:data)) ?? [:]
    }
    func registered(_ root:URL)->Set<String> {
        Set(saved(root).compactMap { key,value in
            value.id==key && value.first != nil && !value.agent ? key:nil
        })
    }
    func forget(_ id:String,root:URL) {
        var map=saved(root)
        map.removeValue(forKey:id)
        if let data=try? JSONEncoder().encode(map) { store.set(data,forKey:key(root)) }
    }
    func register(_ session:Session) {
        let root=session.engine.runRoot
        var map=saved(root)
        var entry=DiskRecord(session.apk,profile:session.profile)
        guard !entry.package.isEmpty else { return }
        entry.first=map[entry.id]?.first ?? Date();entry.last=Date()
        map[entry.id]=entry
        if let data=try? JSONEncoder().encode(map) { store.set(data,forKey:key(root)) }
        revision=UUID()
    }
    func load(_ m:Model) async {
        let root=m.storageRoot
        var known=saved(root)
        for file in m.files where file.package != nil {
            var separate=file.primary
            separate.separateData=true
            var builds=[file.primary,separate]
            for slot in m.instances.list(file) {
                var named=file.primary; named.named=slot; builds.append(named)
            }
            for build in builds where known[build.instance]==nil {
                known[build.instance]=DiskRecord(build,profile:build.named?.profile ?? "")
            }
        }
        for a in m.history.items.sorted(by:{$0.date<$1.date}) where a.package != "?" {
            var apk=APK(url:root,size:0)
            apk.package=a.package
            guard known[a.instance] != nil || apk.instance==a.instance else { continue }
            var record=known[a.instance] ?? DiskRecord(apk)
            if record.package==a.package && (record.last ?? .distantPast)<a.date {
                record.last=a.date;record.profile=a.profile
                record.version=String(a.version.split(separator:" ").first ?? "—")
                known[a.instance]=record
            }
        }
        for s in m.agent.sessions.values where s.engine.runRoot.path==root.path {
            known[s.id]=DiskRecord(s.apk,profile:s.profile,agent:true)
        }
        scanning=true
        defer { if !Task.isCancelled { scanning=false } }
        let map=known
        let task=Task.detached(priority:.utility) { () throws -> ([DiskRecord],[String],[String:StorageTree]) in
            var names=try InstanceDisk.inventory(root)
#if PN_UI_TEST || PN_HISTORY_TEST || PN_AGENT_TEST
            names=names.filter{map[$0]?.first != nil}
#endif
            var trees=[String:StorageTree]()
            for id in names {
                try Task.checkCancellation()
                guard let record=map[id],record.id==id, !record.package.isEmpty,
                      let disk=try? InstanceDisk(root:root,id:id,package:record.package) else { continue }
                trees[id]=try? disk.scan()
            }
            let records=names.compactMap{map[$0]}.filter{trees[$0.id] != nil}
            return (records,names.filter{trees[$0]==nil},trees)
        }
        do {
            let data=try await withTaskCancellationHandler { try await task.value } onCancel:{ task.cancel() }
            try Task.checkCancellation()
            guard m.storageRoot.path==root.path else {return}
            records=data.0;other=data.1;trees=data.2
            var mapped=saved(root)
            for item in records where !item.agent && item.last != nil { mapped[item.id]=item }
            if let encoded=try? JSONEncoder().encode(mapped) {store.set(encoded,forKey:key(root))}
            if !records.contains(where:{$0.id==selected}) { selected="" }
        } catch { if !Task.isCancelled { message=mediaError(error) } }
    }
    func cancel() { worker?.cancel() }
    func finish() async { cancel(); _=try? await worker?.value }
    func perform(_ operation:@escaping @Sendable (@escaping CopyObserver)throws->String) {
        guard !busy else { return }
        busy=true;message="";progress=nil
        let token=UUID(); ticket=token
        let callback:CopyObserver={ [weak self] value in
            Task { @MainActor in
                if self?.ticket==token && self?.busy==true { self?.progress=value }
            }
        }
        let job=Task.detached(priority:.utility) { try operation(callback) }
        worker=job
        Task {
            do { message=try await job.value }
            catch is CancellationError { message=tr("Cancelled. Finished files kept.","Отменено. Готовые файлы сохранены.") }
            catch { message=mediaError(error) }
            progress=nil;worker=nil;busy=false;revision=UUID()
        }
    }
}

extension Model {
    var storageRoot:URL { URL(fileURLWithPath:(tools.toolHome ?? NSHomeDirectory())+"/.apksim/run",isDirectory:true) }
    func live(_ id:String)->Bool { (sessions+Array(agent.sessions.values)).contains{$0.id==id && ($0.phase.active || $0.resetting)} }
}
