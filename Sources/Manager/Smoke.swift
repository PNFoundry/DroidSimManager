#if PN_UI_TEST
import SwiftUI
import Core

@MainActor
func smoke(_ m: Model, since start: ContinuousClock.Instant) async {
    let dir = URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent(".build")
    let log = dir.appendingPathComponent("smoke-results.txt")
    var report = ""
    func note(_ text:String) {
        report += "\(start.duration(to:.now))  \(text)\n"
        try? report.write(to:log,atomically:true,encoding:.utf8)
    }
    func snap(_ name:String) async throws {
        try await Task.sleep(for:.milliseconds(500))
        guard let view = NSApp.windows.first(where: { $0.title.contains("DroidSim") })?.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in:view.bounds) else { throw Failure.unavailable("window") }
        view.cacheDisplay(in:view.bounds,to:rep)
        try rep.representation(using:.png,properties:[:])?.write(to:dir.appendingPathComponent(name+".png"))
        note(name)
    }
    func until(_ test:()->Bool) async throws {
        for _ in 0..<150 {
            if test() { return }
            try await Task.sleep(for:.milliseconds(100))
        }
        throw Failure.timeout("UI")
    }
    do {
        note("window task")
        m.folder = nil
        try await snap("first")
        await m.check()
        note(m.components.map { $0.id + " " + ($0.version ?? "?") }.joined(separator:" / "))
        m.page = "tools"
        try await snap("tools")
        m.inspect(dir.appendingPathComponent("host/HostProbe.apk"))
        try await until { !m.inspector.loading }
        guard let info = m.inspector.result, info.manifest?.package=="dev.pn.hostprobe",
              info.verified == true, m.sessions.isEmpty else { throw Failure.unavailable("static inspector") }
        try await snap("inspector-overview")
        m.inspector.section = .manifest
        try await snap("inspector-xml")
        m.inspector.query = "permission"
        try await snap("inspector-search")
        for page in [InspectorPage.permissions,.filters,.links,.signature,.files,.resources] {
            m.inspector.section = page
            try await Task.sleep(for:.milliseconds(220))
        }
        note("PASS inspection before session creation")
        guard m.engine != nil, m.profiles.contains("phone-small") else { throw Failure.unavailable("engine") }
        m.page = "catalog"
        m.profile = "phone-small"
        let scanStart = ContinuousClock.now
        m.folder = dir.appendingPathComponent("sample")
        m.refresh()
        try await until { !m.scanning }
        note("scan \(scanStart.duration(to:.now))")
        guard let file = m.files.first(where: { $0.url.lastPathComponent == "PN Тест & Demo.apk" }), file.package == "dev.pn.counter", file.matches("Counter"), !file.matches("zzz") else {
            throw Failure.unavailable("catalog")
        }
        try await snap("catalog")
        m.launch(file)
        guard let s = m.sessions.first else { throw Failure.unavailable("launch") }
        try await until { s.phase == .running }
        note("running")
        try await until { s.log.lines.contains { $0.contains("PNCounter") } }
        note("logs " + (s.log.lines.first { $0.contains("PNCounter") } ?? ""))
        try await snap("running")
        if let path=ProcessInfo.processInfo.environment["PN_VARIANTS"] {
            let builds=try await Core.Scanner().scan(URL(fileURLWithPath:path),tool:m.tools.aapt)
            guard var newer=file.newer(in:builds),newer.code=="2",newer.url.lastPathComponent=="newer.apk" else { throw Failure.unavailable("newer version") }
            newer.separateData=true
            var settings=HostOptions()
            settings.fixedSize=true
            let mediaURL=URL(fileURLWithPath:path).appendingPathComponent("media-test")
            try FileManager.default.createDirectory(at:mediaURL,withIntermediateDirectories:true)
            try FileManager.default.copyItem(at:dir.deletingLastPathComponent().appendingPathComponent("Fixture/PN-Test.mp4"),to:mediaURL.appendingPathComponent("PN-Test.mp4"))
            m.launch(newer,host:settings,profileOverride:"phone")
            guard let second=m.sessions.first,s.id != second.id else { throw Failure.unavailable("parallel launch") }
            try await until { second.phase == .running }
            let fixed=try await second.engine.call(["ctl",second.id,"window"])
            note("fixed "+String(fixed.prefix(180)))
            guard let p=s.processID,let q=second.processID else { throw Failure.unavailable("session PID") }
            let roots=[s.id:p,second.id:q]
            let a=ResourceSample.sample(roots,previous:[:])
            try await Task.sleep(for:.seconds(2))
            let b=ResourceSample.sample(roots,previous:a)
            guard b.count==2,b.values.allSatisfy({$0.cpu != nil && $0.bytes>0}) else { throw Failure.unavailable("session metrics") }
            note("PASS parallel v1/v2 · "+b.values.map{String($0.bytes)+" bytes "+String($0.cpu ?? 0)+"%"}.joined(separator:" / "))
            try await snap("parallel056")
            try await until { !second.transferring }
            let guest=try GuestFiles(second.id,root:second.engine.runRoot)
            guard try guest.inventory().isEmpty else { throw Failure.unavailable("unexpected auto-copy") }
            let disk=try InstanceDisk(root:second.engine.runRoot,id:second.id,package:"dev.pn.counter")
            let downloads=guest.folder
            try FileManager.default.createDirectory(at:downloads,withIntermediateDirectories:true)
            let data=disk.base.appendingPathComponent("Android/data/dev.pn.counter/files/Counter/Video")
            try FileManager.default.createDirectory(at:data,withIntermediateDirectories:true)
            let tree=try disk.scan()
            guard let target=tree.folders.first(where:{$0.name=="Video"}) else {throw Failure.unavailable("nested folder")}
            let original=mediaURL.appendingPathComponent("PN-Test.mp4")
            try disk.add(MediaFile.picked(original),to:target)
            guard let video=try disk.list(target).first else {throw Failure.unavailable("nested video")}
            let exported=mediaURL.appendingPathComponent("roundtrip.mp4")
            try disk.export(video,from:target,to:exported)
            guard try Data(contentsOf:exported)==Data(contentsOf:original) else { throw Failure.unavailable("media export") }
            let manual=mediaURL.appendingPathComponent("test.txt")
            try Data("test".utf8).write(to:manual)
            second.sendMedia([try MediaFile.picked(manual)])
            try await until { !second.transferring }
            guard try guest.inventory().contains(where:{$0.name=="test.txt" && $0.directory=="Download"}) else { throw Failure.unavailable("manual import") }
            m.storage.selected=second.id
            m.page="media"
            try await until { m.storage.trees[second.id]?.files==2 }
            try await snap("storage058")
            m.storage.opened=target.id
            try await snap("folder058")
            m.storage.opened=nil
            m.page=s.id
            note("PASS nested storage, no automatic copy, manual Download, inventory and export")
            second.requestStop()
            await second.waitForStop()
            guard let attempt=second.attempt else { throw Failure.unavailable("attempt") }
            let reviews=Reviews.shared
            for status in [ReviewStatus.unstable,.works,.note] {
                guard reviews.save(ObservationEntry(attempt,id:attempt.id,status:status,note:"Test " + status.rawValue,name:newer.name)) else { throw Failure.unavailable("save") }
            }
            guard reviews.latest(newer)?.status == .works,reviews.latest(file)==nil else { throw Failure.unavailable("latest rating") }
            let legacy=UserDefaults(suiteName:UUID().uuidString)!
            let destination=mediaURL.appendingPathComponent("test-journal.json")
            let old=["u"+attempt.id.uuidString:["rating":"partial","note":"Legacy","date":123] as [String:Any]]
            legacy.set(try JSONSerialization.data(withJSONObject:old),forKey:"pn.functionalReviews.v1")
            let test=Reviews(url:destination,defaults:legacy)
            test.migrate([attempt]);test.migrate([attempt])
            guard var row=test.latest(newer),row.status == .partial else {throw Failure.unavailable("migration")}
            row.note="=Test"
            guard test.save(row),test.csv(test.entries).contains("'=Test") else {throw Failure.unavailable("edit CSV")}
            let reloaded=Reviews(url:destination,defaults:legacy)
            guard reloaded.entries.count==1,reloaded.entries[0].note=="=Test" else {throw Failure.unavailable("journal reload")}
            reloaded.delete(row.id)
            guard Reviews(url:destination,defaults:legacy).entries.isEmpty else { throw Failure.unavailable("delete") }
            note("PASS migration, edit, CSV, reload and delete")
            m.files.append(newer)
            m.page="matrix"
            try await snap("matrix058")
            m.page="catalog"
            try await snap("status058")
            m.focusReview=reviews.latest(newer)?.id
            m.page="matrix"
            try await snap("journal058")
            m.page="catalog"
            guard s.phase == .running,second.phase == .stopped else { throw Failure.unavailable("independent stop") }
        }
        m.page = "catalog"
        try await snap("back")
        guard s.phase == .running else { throw Failure.unavailable("session") }
        m.page = s.id
        s.openADB()
        try await until { s.endpoint != nil }
        s.send("dumpsys activity activities")
        try await until { s.console.contains("dev.pn.counter") }
        try await snap("adb")
        s.restart()
        try await until { s.phase == .running }
        try await until { s.log.lines.contains { $0.contains("PNCounter") } }
        note("restart " + (s.log.lines.first { $0.contains("PNCounter") } ?? ""))
        s.requestStop()
        await s.waitForStop()
        guard s.phase == .stopped else { throw Failure.unavailable("stop") }
        note("stop")
        await m.history.clear()
        guard m.history.items.isEmpty,Reviews.shared.entries.count==3 else { throw Failure.unavailable("independent history") }
        note("PASS journal survives history clear")

        guard let variants = ProcessInfo.processInfo.environment["PN_VARIANTS"] else {
            throw Failure.unavailable("test directory")
        }
        let builds = try await Core.Scanner().scan(URL(fileURLWithPath:variants),tool:m.tools.aapt)
        guard var variant = builds.first(where: { $0.url.lastPathComponent == "noLauncher.apk" }),
              variant.package == "dev.pn.counter", variant.activities.contains(".Counter") else {
            throw Failure.unavailable("fixture entry")
        }
        variant.separateData = true
        m.launch(variant)
        guard let failure = m.sessions.first, failure.id != s.id else { throw Failure.unavailable("instance isolation") }
        try await until { failure.phase == .failed(2) }
        guard failure.issue == .noEntry else { throw Failure.unavailable("no-entry diagnosis") }
        try await snap("launch-failure")
        m.launch(variant,mode:.software,activity:".Counter")
        guard let retry = m.sessions.first else { throw Failure.unavailable("retry") }
        try await until { retry.phase == .running }
        note("PASS separate file, explicit Activity, software")
        note("PASS quit requested while running")
    } catch {
        note("FAIL \(error) \(m.sessions.first?.error ?? "") \(m.sessions.first?.diagnostic.suffix(600) ?? "")")
        await m.shutdown()
    }
    NSApp.terminate(nil)
}
#endif
