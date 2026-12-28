import Testing
import Foundation
import CryptoKit
@testable import Core

@Test func customIntervals() {
    #expect(CatalogInterval.parse("1s")==1)
    #expect(CatalogInterval.parse(" 5M ")==300)
    #expect(CatalogInterval.parse("24h")==86400)
    #expect(CatalogInterval.label(3600)=="1h")
    for value in ["","s","0s","-1h","+1m","1.5m","123","5m2s","2d","999999999999999999999h"] {
        #expect(CatalogInterval.parse(value) == nil)
    }
}

@Test func persistentInstances() throws {
    let suite="pn.test."+UUID().uuidString
    let defaults=try #require(UserDefaults(suiteName:suite))
    defer { defaults.removePersistentDomain(forName:suite) }
    var library=InstanceLibrary(defaults:defaults)
    let file=APK(url:URL(fileURLWithPath:"/x.apk"),size:1,metadata:"package: name='dev.test'")
    var old=file
    old.separateData=true
    for (app,key) in [(file,"dev.test"),(old,"file:dev.test:/x.apk")] {
        let hash=SHA256.hash(data:Data(key.utf8)).prefix(12).map { String(format:"%02x",$0) }.joined()
        #expect(app.instance=="pn-"+hash)
    }
    var a=file
    var b=file
    var slot=NamedInstance(name:"one",profile:"phone")
    a.named=slot
    let stable=a.instance
    let saved = library.save(slot,for:file)
    #expect(saved)
    let duplicateRejected = !library.save(NamedInstance(name:" ONE ",profile:"tablet"),for:file)
    #expect(duplicateRejected)
    let emptyRejected = !library.save(NamedInstance(name:"",profile:"phone"),for:file)
    #expect(emptyRejected)
    slot.name="Two"
    slot.profile="foldable"
    slot.mode = .software
    let updated = library.save(slot,for:a)
    #expect(updated)
    b.named=NamedInstance(name:"Three",profile:"foldable")
    a.named=slot
    #expect(stable==a.instance)
    #expect(Set([file.instance,old.instance,a.instance,b.instance]).count == 4)
    #expect(a.primary.instance == file.instance)
    #expect(InstanceLibrary(defaults:defaults).list(old) == [slot])
    let record=Attempt(apk:a,mode:.software,profile:"foldable",activity:nil,tools:"test",date:Date(),outcome:.ended,
        code:0,readyMS:1500,durationMS:7000,issue:nil,evidence:Evidence(""),crash:false,stage:"running")
    #expect(record.summary.contains("· named") && !record.summary.contains("Two"))
    let other=APK(url:URL(fileURLWithPath:"/a.apk"),size:1)
    #expect(library.list(other).isEmpty)
    #expect(RecentLaunches(history:[record],sessions:[]).ordered([other,file],named:library.entries).first?.id==file.id)
}

@Test(.enabled(if:ProcessInfo.processInfo.environment["PN_STATIC"] == "1"))
func adaptiveProbe() async throws {
    let url=URL(fileURLWithPath:try #require(ProcessInfo.processInfo.environment["PN_PROBE"]))
    let files=try await Scanner().scan(url.deletingLastPathComponent(),tool:Tools().aapt)
    let apk=try #require(files.first { $0.url.lastPathComponent==url.lastPathComponent && $0.package=="dev.pn.hostprobe" })
    let data=try #require(apk.icon)
    let image=try #require(thumbnail(data,104))
    #expect(image.width==104 && image.height==104)
    try data.write(to:URL(fileURLWithPath:".build/rendered-probe.png"))
}

@Test(.enabled(if:ProcessInfo.processInfo.environment["PN_INTEGRATION"] == "1"))
func concurrentProfiles() async throws {
    let tools=Tools()
    let engine=Engine(try #require(tools.cli))
    let folder=URL(fileURLWithPath:try #require(ProcessInfo.processInfo.environment["PN_SAMPLE"]))
    let files=try await Scanner().scan(folder,tool:tools.aapt)
    var a=try #require(files.first { $0.package=="dev.pn.counter" && $0.url.lastPathComponent=="PN Тест & Demo.apk" })
    var b=a
    a.named=NamedInstance(name:"A",profile:"phone-small")
    b.named=NamedInstance(name:"B",profile:"foldable")
    func start(_ file:APK) async throws -> Job {
        var cmd=engine.launch(file,profile:try #require(file.named?.profile))
        cmd=Command(cmd.path,cmd.args + ["--timeout","75","--deny-permissions","--audio","null"])
        let job=try await Runner().start(cmd)
        for _ in 0..<100 {
            if job.output.text.contains("first-content") { return job }
            if !job.running { break }
            try await Task.sleep(for:.milliseconds(200))
        }
        job.stop()
        throw Failure.unavailable("counter did not start")
    }
    func stop(_ job:Job,_ file:APK) async throws {
        _=try await engine.call(["ctl",file.instance,"quit"])
        for _ in 0..<40 where job.running { try await Task.sleep(for:.milliseconds(150)) }
        try #require(job.code==0)
    }
    let first=try await start(a)
    defer { first.stop() }
    let second=try await start(b)
    defer { second.stop() }
    let initial=try await engine.display(a.instance)
    let original=try await engine.display(b.instance)
    #expect(original.width==2208 && original.height==1840)
    for width in DisplayWidth.allCases {
        let size=try await engine.display(b.instance,resizingTo:width)
        print("Foldable",width.pixels,"observed",size.pixels)
        #expect(abs(size.width-width.rawValue)<5)
        #expect(try await engine.display(a.instance)==initial)
    }
    try await stop(first,a)
    #expect(try await engine.call(["ctl",b.instance,"ping"])=="pong")
    let again=try await start(a)
    defer { again.stop() }
    for (file,count) in [(a,2),(b,1)] {
        let job=try await Runner().start(engine.log(file.instance))
        defer { job.stop() }
        for _ in 0..<40 where !job.output.text.contains("PNCounter: starts=\(count)") {
            try await Task.sleep(for:.milliseconds(200))
        }
        #expect(job.output.text.contains("PNCounter: starts=\(count)"))
    }
    try await stop(second,b)
    try await stop(again,a)
    for file in [a,b] { _=try await engine.call(["reset",file.instance]) }
}

@Test func iconSafety() throws {
    let path=try LauncherArtwork.path("M1,1h5v5h-5ZM2,2Q3,2 4,3T5,4C5,4 4,5 4,4S2,2 2,2Z")
    #expect(!path.isEmpty)
    let circle=try LauncherArtwork.path("M1,5 a4,4 0 1,1 8,0 A4,4 0 1,1 1,5 Z")
    #expect(abs(circle.boundingBoxOfPath.height-8)<0.001)
    #expect(circle.contains(CGPoint(x:5,y:5)))
    let ellipse=try LauncherArtwork.path("M0,0 A5,3 45 0,1 8,4")
    #expect(hypot(ellipse.currentPoint.x-8,ellipse.currentPoint.y-4)<0.001)
    for invalid in ["M0,0A5,5 0 2,0 1,1","M0,0A0.00001,2 0 1,1 6,4","","L0,0","M1,1L1","M1,1Z42","M1,1L1e30,5","M0,1"+String(repeating:"l1,0",count:4200)] {
        #expect(throws:ArchiveError.self) { try LauncherArtwork.path(invalid) }
    }
    #expect(LauncherArtwork.xmlName("application-icon-320:'res/../bad.xml'")==nil)
}
