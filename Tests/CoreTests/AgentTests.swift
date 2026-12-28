import Testing
import Foundation
@testable import Core

@Test func catalogDatesStatusAndPin() {
    var a=APK(url:URL(fileURLWithPath:"/A.apk"),size:1)
    var b=APK(url:URL(fileURLWithPath:"/B.apk"),size:2)
    let c=APK(url:URL(fileURLWithPath:"/C.apk"),size:3)
    a.added=Date(timeIntervalSince1970:2); b.added=Date(timeIntervalSince1970:1)
    b.modified=a.added; a.modified=b.added
    func order(_ mode:Int,_ pin:Bool=false)->[String] {
        CatalogOrder.sorted([c,b,a],by:mode,phases:[(b.id,.failed(1)),(c.id,.stopped),(c.id,.running)],pin:pin).map(\.name)
    }
    #expect(order(4)==["A.apk","B.apk","C.apk"])
    #expect(order(5)==["B.apk","A.apk","C.apk"])
    #expect(order(6)==["C.apk","B.apk","A.apk"])
    #expect(order(0,true)==["C.apk","A.apk","B.apk"])
    #expect(order(0)==["A.apk","B.apk","C.apk"])
    #expect(CatalogOrder.sorted([a,b,c],by:0,phases:[(a.id,.running)],pin:true,reverse:true).map(\.name)==["A.apk","C.apk","B.apk"])
    #expect(CatalogOrder.sorted([a,b,c],by:1,phases:[],pin:false,reverse:true).map(\.name)==["A.apk","B.apk","C.apk"])
    let recent=RecentLaunches(history:[],sessions:[(a.id,.now,false),(b.id,.distantPast,true)])
    #expect(recent.ordered([a,b],pin:false).first?.id==a.id)
    #expect(recent.ordered([a,b],pin:true).first?.id==b.id)
    #expect(recent.ordered([a,b],pin:false,reverse:true).first?.id==b.id)
}

@Test func agentScopeAndArguments() throws {
    #expect(!AgentTool.app_inspect.control && AgentTool.device_view_tree.control && AgentTool.logs_read.control)
    #expect(!AgentTool.apps_list.valid(["path":"/private"]))
    #expect(!AgentTool.instance_launch.valid(["app":"../file","profile":"phone"]))
    #expect(!AgentTool.instance_launch.valid(["app":"apk1","profile":"--fresh"]))
    #expect(!AgentTool.device_tap.valid(["app":"apk1","x":false,"y":1]))
    #expect(!AgentTool.device_tap.valid(["app":"apk1","x":1.5,"y":1]))
    #expect(!AgentTool.device_text.valid(["app":"apk1","text":"line\nbreak"]))
    #expect(AgentTool.device_text.valid(["app":"apk1","text":"Привет, Agent"]))
    #expect(!AgentTool.instance_resize.valid(["app":"apk1","width":1]))
    #expect(AgentTool.instance_resize.valid(["app":"apk1","width":1600]))
    #expect(!AgentTool.instance_stop.valid(["app":"apk1","instance":"another"]))
    #expect(AgentTool(rawValue:"shell")==nil && AgentTool(rawValue:"reset")==nil)
    for tool in AgentTool.allCases {
        let schema=try #require(tool.schema["inputSchema"] as? JSONObject)
        #expect(schema["additionalProperties"] as? Bool == false)
    }
}

@Test func previousInstanceAndSortSettings() throws {
    let suite="pn.test."+UUID().uuidString
    let db=try #require(UserDefaults(suiteName:suite))
    defer { db.removePersistentDomain(forName:suite) }
    var file=APK(url:URL(fileURLWithPath:"/example.apk"),size:1,metadata:"package: name='dev.pn.demo'")
    let previous=Data("""
    {"\(file.instance)":[{"id":"9058DFA3-99D9-4906-AC64-1CA864BD7766","name":"Книга","profile":"foldable","mode":"standard"}]}
    """.utf8)
    db.set(previous,forKey:"pn.namedInstances.v1")
    db.set(3,forKey:"catalogSort")
    let entry=try #require(InstanceLibrary(defaults:db).list(file).first)
    #expect(entry.name=="Книга" && entry.profile=="foldable")
    file.named=entry
    #expect(file.instance=="pn-8039975cc10fa2b33910c830")
    #expect(db.data(forKey:"pn.namedInstances.v1")==previous)
    #expect(db.integer(forKey:"catalogSort")==3)
}

@Test func boundedAgentPages() throws {
    for tool in [AgentTool.app_libraries,.app_manifest,.app_permissions] {
        #expect(!tool.control)
        #expect(tool.valid(["app":"apk1"]))
        #expect(tool.valid(["app":"apk1","page":0]))
        #expect(!tool.valid(["app":"apk1","page":false]))
        #expect(!tool.valid(["app":"apk1","page":-1]))
        #expect(!tool.valid(["app":"apk1","page":16384]))
        #expect(!tool.valid(["app":"apk1","page":1.5]))
    }
    #expect(!AgentTool.instance_launch.valid(["app":"apk1","profile":"phone","mode":"software"]))
    #expect(!AgentTool.batch_status.valid(["start":true]))
    #expect(AgentTool.attempts_list.control && AgentTool.batch_status.control && AgentTool.instance_probe.control)
    let source=String(repeating:"я",count:65535)+"🧑‍💻<tag/>"
    var rebuilt=""
    for page in 0...1 {
        let reply=try AgentReply.xmlPage(source,page:page)
        let content=try #require(reply["content"] as? [[String:String]])
        let str=try #require(content.first?["text"])
        let obj=try #require(JSONSerialization.jsonObject(with:Data(str.utf8)) as? JSONObject)
        rebuilt += try #require(obj["xml"] as? String)
        #expect((obj["nextPage"] is NSNull) == (page==1))
    }
    #expect(rebuilt==source)
    let out=try AgentReply.xmlPage(source,page:2)
    #expect(out["isError"] as? Bool == true)
}

@Test func earlyExitAndMissingDSO() throws {
    let trace=LaunchTrace()
    trace.ingest(Data("DROIDSIM-RUN id".utf8))
    #expect(!trace.isReady)
    trace.ingest(Data("le\n".utf8))
    let ms=try #require(trace.readyMS)
    trace.ingest(Data("window-frame first-content\n".utf8))
    #expect(trace.readyMS==ms)
    let report=Evidence("""
    SoLoaderDSONotFoundError: couldn't find DSO to load: libdemo.so secret
    dlopen failed: library "libfoo.so" not found
    dlopen failed: library "libok.so" has wrong architecture
    couldn't find DSO to load: /private/test.so
    """)
    #expect(report.missingLibraries==["libdemo.so","libfoo.so"])
    #expect(!report.description.contains("secret"))
    #expect(!report.description.contains("/private"))
}

@Test func grantPinsBytesAndRejectsReplacement() async throws {
    let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let stage=dir.appendingPathComponent("private")
    try FileManager.default.createDirectory(at:stage,withIntermediateDirectories:true)
    defer { try? FileManager.default.removeItem(at:dir) }
    let xml=dir.appendingPathComponent("AndroidManifest.xml")
    let url=dir.appendingPathComponent("synthetic.apk")
    try Data("fixture".utf8).write(to:xml)
    _=try await Runner().run(Command("/usr/bin/zip",["-qj",url.path,xml.path]))
    let initial=try Data(contentsOf:url)
    var file=APK(url:url,size:initial.count)
    file.modified=try url.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate
    let pin=try AgentPin(file)
    #expect(try FileManager.default.contentsOfDirectory(atPath:stage.path).isEmpty)
    let copy=try pin.snapshot(in:stage)
    #expect(copy.id != file.id)
    var a=copy, b=try pin.snapshot(in:stage)
    a.named=NamedInstance(name:"test",profile:"phone")
    b.named=a.named
    #expect(a.package==nil && a.id != b.id && a.instance==b.instance)
    b.named=NamedInstance(name:"test",profile:"phone")
    #expect(a.instance != b.instance)
    try FileManager.default.removeItem(at:b.url)
    var modified=initial
    modified[10] ^= 1
    try modified.write(to:url,options:.atomic)
    try FileManager.default.setAttributes([.modificationDate:try #require(file.modified)],ofItemAtPath:url.path)
    #expect(throws:ArchiveError.self) { try pin.snapshot(in:stage) }
    #expect(try Data(contentsOf:copy.url)==initial)
    #expect(try FileManager.default.contentsOfDirectory(atPath:stage.path).count==1)
    try FileManager.default.removeItem(at:url)
    try FileManager.default.createSymbolicLink(at:url,withDestinationURL:copy.url)
    #expect(throws:ArchiveError.self) { try pin.snapshot(in:stage) }
}

@Test func exportCSVAndLauncherFallbacks() {
    #expect(ReportCSV.cell("a,b\"c")=="\"a,b\"\"c\"")
    for value in ["=1+1","  +1","\t@SUM(A1)","-9","\n=2","＝1"] {
        #expect(ReportCSV.cell(value).hasPrefix("\"'"))
    }
    #expect(ReportCSV.batch([]).contains("probe_ms"))
    #expect(ReportCSV.matrix([]).contains("startup_failures"))
    let list=LauncherArtwork.candidates("application-icon-320:'res/other.xml'",
        members:["res/../ic_launcher.xml","res/mipmap-anydpi-v26/ic_launcher.xml","res/drawable/app_icon.xml",
                 "res/drawable/banner.xml","res/mipmap/launcher_icon.xml"])
    #expect(list==["res/other.xml","res/mipmap-anydpi-v26/ic_launcher.xml","res/drawable/app_icon.xml"])
    #expect(APK.iconCandidates("",members:["res/drawable/ic_app.png","res/drawable/random.png"])==["res/drawable/ic_app.png"])
}
