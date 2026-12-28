import Testing
import Foundation
@testable import Core

@Test func legacyHostAndFixedSize() throws {
    let old=Data(#"{"muted":true,"syncAppearance":false,"notify":false,"denyAll":true}"#.utf8)
    var host=try JSONDecoder().decode(HostOptions.self,from:old)
    #expect(host.muted && host.fixedSize==nil && !host.arguments.contains("--fixed-size"))
    host.fixedSize=true
    #expect(host.arguments.contains("--fixed-size"))
    #expect(host.arguments.contains("--deny-permissions"))
}

@Test func nativeInitializationFramePrivacy() {
    let trace=LaunchTrace()
    trace.ingest(Data(String(repeating:"line\n",count:2000).utf8))
    trace.ingest(Data("DROIDSIM-UNIMPL libc.syscall(56)\nFatal signal 11 (SIGSEGV)\n  #00 0xabcdef /Users/secret/data/lib/arm64/libexample.abc.so+0x232c JNI_OnLoad\n".utf8))
    let tail=Data(String(repeating:"buffer\n",count:5000).utf8)
    trace.ingest(tail)
    let evidence=Evidence(trace.report(tail:tail))
    #expect(evidence.nativeModule=="libexample.abc.so+0x232c")
    #expect(evidence.indicators.contains("JNI_OnLoad"))
    #expect(evidence.missingSyscalls==["56"])
    #expect(!evidence.description.contains("secret") && !evidence.description.contains("abcdef"))
    #expect(Evidence("  #01 0xabcdef /libnoise.so+0x12 JNI_OnLoad").nativeModule==nil)
}

@Test func catalogResultGroups() {
    func file(_ name:String)->APK {
        APK(url:URL(fileURLWithPath:"/"+name+".apk"),size:64,metadata:"package: name='pn."+name+"' versionCode='1'")
    }
    let a=file("A"),b=file("B"),c=file("C")
    func row(_ file:APK,_ time:Double,_ status:Outcome,_ code:Int32=0,_ issue:LaunchIssue?=nil,_ ready:Int?=1)->Attempt {
        Attempt(apk:file,mode:.standard,profile:"phone",activity:nil,tools:"test",date:Date(timeIntervalSince1970:time),
                outcome:status,code:code,readyMS:ready,durationMS:2000,issue:issue,evidence:Evidence(""),crash:false,stage:"running",agent:true)
    }
    let history=[row(b,2,.failed,1,.nativeCrash),row(c,3,.stopped),row(c,1,.failed,1),row(b,1,.ended),row(a,3,.stopped,0,nil,nil)]
    let cResult=Compatibility(c,history:history)
    #expect(cResult.successes==1 && cResult.failures==1 && cResult.latestSuccessful==true)
    #expect(Compatibility(a,history:history).latestSuccessful==nil)
    #expect(Compatibility(c,history:[row(c,5,.stopped,0,.shutdownTimeout),row(c,4,.stopped,9)]).successes==0)
    for reverse in [true,false] {
        let sorted=CatalogOrder.sorted([a,b,c],by:6,phases:[],pin:false,reverse:reverse,history:history)
        #expect(sorted.map(\.id)==(reverse ? [a.id,b.id,c.id]:[c.id,b.id,a.id]))
    }
    #expect(CatalogOrder.sorted([file("z10"),file("z2")],by:0,phases:[],pin:false).first?.name=="z2.apk")
}

@Test func setupIsExplicitAndBounded() {
    var tools=Tools(home:"/missing",bins:[],sdk:"/tmp/PN Test")
    #expect(SetupStep.missing(tools)==SetupStep.allCases)
    #expect(SetupStep.cli.commands(tools).isEmpty)
    tools.cli="/test/android"
    #expect(SetupStep.pack.commands(tools)==[Command("/test/android",["--no-metrics","apksim","--","version"])])
    #expect(SetupStep.build.commands(tools).first?.args==["--no-metrics","--sdk=/tmp/PN Test","sdk","install","--no-downgrade","build-tools/36.1.0"])
    tools.adb="/test/adb"
    #expect(SetupStep.missing(tools)==[.pack,.build])
}

@Test func coldAndWarmCache() async throws {
    let fm=FileManager.default
    let dir=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at:dir,withIntermediateDirectories:true)
    defer { try? fm.removeItem(at:dir) }
    let saved=dir.appendingPathComponent("cache.plist")
    let file=dir.appendingPathComponent("item.apk")
    try Data("bad".utf8).write(to:file)
    let first=try await Core.Scanner(storage:saved).scan(dir,tool:nil)
    let date=try #require(first.first?.modified)
    let data=try Data(contentsOf:saved)
    let stamp=try #require(PropertyListDecoder().decode([Core.Scanner.Entry].self,from:data).first?.stamp)
    let warm=try await Core.Scanner(storage:saved).scan(dir,tool:nil,cachedOnly:true)
    let restored=try #require(warm.first)
    #expect(restored.id==first.first?.id && restored.url.lastPathComponent==file.lastPathComponent)
    try Data("new".utf8).write(to:file,options:.atomic)
    try fm.setAttributes([.modificationDate:date],ofItemAtPath:file.path)
    _=try await Core.Scanner(storage:saved).scan(dir,tool:nil)
    #expect(try PropertyListDecoder().decode([Core.Scanner.Entry].self,from:Data(contentsOf:saved)).first?.stamp != stamp)
    try Data("invalid cache".utf8).write(to:saved)
    #expect(try await Core.Scanner(storage:saved).scan(dir,tool:nil).count==1)
}

@Test(.enabled(if:ProcessInfo.processInfo.environment["PN_INTEGRATION"]=="1"))
func catalogBenchmark() async throws {
    let fm=FileManager.default
    let dir=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at:dir,withIntermediateDirectories:true)
    defer { try? fm.removeItem(at:dir) }
    let sample=URL(fileURLWithPath:try #require(ProcessInfo.processInfo.environment["PN_SAMPLE"])).appendingPathComponent("PN Тест & Demo.apk")
    for n in 1...29 { try fm.copyItem(at:sample,to:dir.appendingPathComponent("\(n).apk")) }
    let storage=dir.appendingPathComponent("cache.plist")
    let tool=try #require(Tools().aapt)
    for count in [0,1] {
        let scanner=Core.Scanner(storage:storage)
        let start=ContinuousClock.now
        let result=try await scanner.scan(dir,tool:tool)
        let elapsed=start.duration(to:.now)
        print("Catalog 29 Counter copies, pass",count,elapsed)
        #expect(result.count==29 && result.allSatisfy { $0.package=="dev.pn.counter" })
    }
}
