import Testing
import Foundation
import Darwin
@testable import Core

private struct Stub: Executing {
    func run(_ cmd: Command, timeout: Double) async throws -> String {
        if cmd.args.last == "--names" { return "phone\nphone-small\nbad name\n--arg" }
        return "1.1.17205650"
    }
}

@Test func discovery() {
    var tools = Tools(home: "/nonexistent", bins: [], sdk: "/none")
    tools.locatePack("1.2.3", home: "/nonexistent")
    #expect(tools.cli == nil && tools.adb == nil && tools.pack == nil)
    #expect(Tools.version("droidsim 0.1.0-bazel (API 37)") == "0.1.0-bazel")
    #expect(Tools.version("bad") == nil)
}
@Test func arguments() async throws {
    let engine = Engine("/bin/false", executor: Stub())
    let file = APK(url: URL(fileURLWithPath:"/tmp/Тест ' & $(a).apk"), size: 10)
    #expect(engine.launch(file,profile:"phone").args == ["--no-metrics","apksim","--",file.id,"--instance",file.instance,"--profile","phone","--window"])
    let profiles = try await engine.profiles()
    #expect(profiles == ["phone","phone-small"])
}
@Test func metadata() {
    let input = "package: name='pn.demo' versionCode='1' versionName='1.0'\nminSdkVersion:'26'\napplication: label='Hello' icon=''\nnative-code: 'x86'"
    let a = APK(url: URL(fileURLWithPath:"/a"), size: 0, metadata:input)
    let b = APK(url: URL(fileURLWithPath:"/b"), size: 1, metadata:input)
    #expect(a.name == "Hello" && a.matches("DEMO") && a.package == "pn.demo")
    #expect(a.abi == "x86" && a.minSDK == "26" && a.code == "1" && a.version == "1.0")
    #expect(a.instance == b.instance)
}
@Test func catalog() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at:folder, withIntermediateDirectories:false)
    defer { try? FileManager.default.removeItem(at:folder) }
    let scan = Scanner()
    let empty = try await scan.scan(folder, tool:nil)
    #expect(empty.isEmpty)
    let file = folder.appendingPathComponent("Тест & one.APK")
    try Data("bad".utf8).write(to:file)
    let list = try await scan.scan(folder,tool:"/usr/bin/false")
    #expect(list.first?.name == file.lastPathComponent)
    try FileManager.default.removeItem(at:file)
    let after = try await scan.scan(folder,tool:nil)
    #expect(after.isEmpty)
    await #expect(throws: (any Error).self) { try await scan.scan(file,tool:nil) }
}
@Test func states() {
    #expect(Phase.running.active && Phase.stopping.active && Phase.starting.active)
    #expect(Phase.ended(0) == .stopped && Phase.ended(3) == .failed(3))
}
@Test func routing() throws {
    #expect(!Bridge.supported(cli:"2.0",pack:"0.1.0-bazel"))
    #expect(Bridge.supported(cli:"1.1.17205650",pack:"0.1.0-bazel"))
    let p = try Bridge.freePort()
    let b = Bridge(adb:"adb",port:p)
    #expect(try b.shell("getprop ro.droidsim").args == ["-s","127.0.0.1:\(p)","shell","getprop","ro.droidsim"])
    #expect(throws: Failure.self) { try b.shell("getprop ; whoami") }
    #expect(throws: Failure.self) { try b.shell("kill-server") }
    let fd = socket(AF_INET, SOCK_STREAM, 0)
    defer { close(fd) }
    var a = sockaddr_in()
    a.sin_family = sa_family_t(AF_INET)
    // Reserve an independent ephemeral port. The earlier discovery socket is already closed.
    a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    a.sin_addr.s_addr = inet_addr("127.0.0.1")
    var length = socklen_t(a.sin_len)
    let bound = withUnsafeMutablePointer(to:&a) { ptr in
        ptr.withMemoryRebound(to:sockaddr.self,capacity:1) {
            bind(fd,$0,length) == 0 && getsockname(fd,$0,&length) == 0
        }
    }
    try #require(bound)
    let occupied = UInt16(bigEndian:a.sin_port)
    #expect(occupied != 0 && p != 0)
    #expect(throws: Failure.self) { try Bridge.freePort(occupied) }
}
@Test func logs() {
    var logs = LogBuffer()
    let line = Data("12-19 00:01:50 1 11 I Tag: тест\n".utf8)
    for _ in 0..<10000 { logs.add(line) }
    #expect(logs.lines.count == 1500)
    #expect(logs.filtered("тест","I").count == 1500)
    #expect(logs.filtered("","E").isEmpty)
    let buffer = Buffer(limit: 100)
    for _ in 0..<10000 { buffer.append(line) }
    #expect(buffer.read().count == 100)
}
@Test func settings() throws {
    let key = UUID().uuidString
    let db = try #require(UserDefaults(suiteName:key))
    defer { db.removePersistentDomain(forName:key) }
    let url = URL(fileURLWithPath:"/tmp/Тест A")
    Settings(db).folder = url
    #expect(Settings(db).folder?.path == url.path)
}
@Test func processes() async throws {
    await #expect(throws: Failure.self) { try await Runner().run(Command("/usr/bin/false",[])) }
    await #expect(throws: Failure.self) { try await Runner().run(Command("/bin/sleep",["5"]),timeout:0.1) }
    let job = try await Runner().start(Command("/bin/sleep",["10"]))
    #expect(getpgid(job.pid) == job.pid)
    job.stop()
    try await Task.sleep(for:.milliseconds(300))
    #expect(!job.running)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["PN_INTEGRATION"] == "1"))
func realEngine() async throws {
    let t = Tools()
    let e = Engine(try #require(t.cli))
    let version = try await e.cliVersion()
    print("Android",version,try await e.call(["version"]))
    let simVersion = try await e.call(["version"])
    try #require(Bridge.supported(cli:Tools.version(version),pack:Tools.version(simVersion)))
    let profiles = try await e.profiles()
    #expect(profiles.contains("phone"))
    let folder = URL(fileURLWithPath:try #require(ProcessInfo.processInfo.environment["PN_SAMPLE"]))
    let list = try await Scanner().scan(folder,tool:t.aapt)
    let apk = try #require(list.first { $0.url.lastPathComponent == "PN Тест & Demo.apk" })
    try #require(apk.package == "dev.pn.counter")
    let id = "pntest-" + UUID().uuidString.prefix(10).lowercased()
    for n in 1...2 {
        let job = try await Runner().start(e.command([apk.id,"--instance",id,"--window","--timeout","60","--profile","phone"]))
        defer { job.stop() }
        for _ in 0..<80 {
            if job.output.text.contains("DROIDSIM-RUN idle") || !job.running { break }
            try await Task.sleep(for:.milliseconds(250))
        }
        let pong = try await e.call(["ctl",id,"ping"])
        try #require(pong == "pong")
        let log = try await Runner().start(e.log(id))
        defer { log.stop() }
        for _ in 0..<30 {
            if log.output.text.contains("PNCounter: starts=\(n)") { break }
            try await Task.sleep(for:.milliseconds(250))
        }
        #expect(log.output.text.contains("PNCounter: starts=\(n)"))
        if n == 1 {
            let b = Bridge(adb:try #require(t.adb),port:try Bridge.freePort())
            let ad = try await Runner().start(e.bridge(id,b.port))
            defer { ad.stop() }
            for _ in 0..<40 {
                if ad.output.text.contains("DROIDSIM-ADBD listening") { break }
                try await Task.sleep(for:.milliseconds(250))
            }
            print(ad.output.text,ad.pid,getpgid(ad.pid))
            try await b.connect(ad)
            let dump = try await b.send("dumpsys activity activities", ad)
            #expect(dump.contains("dev.pn.counter"))
            await b.disconnect(ad)
        }
        _ = try await e.call(["ctl",id,"quit"])
        for _ in 0..<30 where job.running { try await Task.sleep(for:.milliseconds(150)) }
        #expect(job.code == 0)
    }
    _ = try await e.call(["reset",id])
}

@Test func launchEvidenceSurvivesBurst() {
    let capture = LaunchTrace()
    capture.ingest(Data("DROIDSIM-RUN id".utf8))
    capture.ingest(Data("le component=test\nFatal signal 11 (SIG".utf8))
    capture.ingest(Data("SEGV), code 2\n".utf8))
    for _ in 0..<32 { capture.ingest(Data((String(repeating:"a",count:12000)+"\n").utf8)) }
    let report = capture.report(tail:Data("DROIDSIM-RUN anr process=test\n".utf8))
    #expect(capture.isReady)
    #expect(LaunchIssue.detect(report,status:3) == .nativeCrash)
    #expect(report.utf8.count < 65536)
    #expect(LaunchIssue.detect("DROIDSIM-RUN anr",status:3) == .unresponsive)
    #expect(LaunchIssue.detect("INSTALL_FAILED_VERSION_DOWNGRADE",status:2) == .downgrade)
    #expect(LaunchIssue.detect("DROIDSIM-RUN no-launcher-activity",status:2) == .noEntry)
}

@Test func manifestAndIsolation() {
    var a = APK(url:URL(fileURLWithPath:"/tmp/first.apk"),size:123,metadata:"package: name='pn.example'")
    var b = APK(url:URL(fileURLWithPath:"/tmp/second.apk"),size:123,metadata:"package: name='pn.example'")
    #expect(a.instance == b.instance)
    let original = a.instance
    a.separateData = true
    b.separateData = true
    #expect(a.instance != b.instance && a.instance != original)
    a.inspectManifest("""
    E: manifest (line=1)
      E: application (line=2)
        E: activity-alias (line=3)
          A: android:name(0x01010003)=".Open"
          A: android:exported(0x01010010)=true
        E: activity (line=4)
          A: android:name(0x01010003)=".Private"
          A: android:exported(0x01010010)=false
    """)
    #expect(a.hasActivities == true)
    #expect(a.activities == [".Open"])
    b.inspectManifest("E: manifest (line=1)\n  E: application (line=2)\n")
    #expect(b.hasActivities == false)
    let engine = Engine("/bin/false")
    let run = engine.launch(a,profile:"phone",mode:.software,activity:".Open")
    #expect(run.args.suffix(6) == ["--anr-timeout","30","--renderer","software","--activity",".Open"])
    #expect(!engine.launch(a,profile:"phone",activity:".Private").args.contains("--activity"))
    #expect(!run.args.contains("--fresh"))
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["PN_INTEGRATION"] == "1"))
func realLaunchModes() async throws {
    let tools = Tools()
    let engine = Engine(try #require(tools.cli))
    let fixture = URL(fileURLWithPath:try #require(ProcessInfo.processInfo.environment["PN_VARIANTS"]))
    let items = try await Scanner().scan(fixture,tool:tools.aapt)
    let app = try #require(items.first { $0.url.lastPathComponent == "noLauncher.apk" })
    try #require(app.package == "dev.pn.counter" && app.activities.contains(".Counter"))
    let instance = "pnlaunch-" + UUID().uuidString.prefix(10).lowercased()
    func probe(_ mode:LaunchMode, explicit:Bool, slow:Bool) async throws -> String {
        let base = engine.launch(app,profile:"phone",mode:mode,activity:explicit ? ".Counter" : nil)
        var args = base.args.map { $0 == app.instance ? instance : $0 }
        args += ["--exit-after-launch","--timeout","35"]
        if slow { args += ["--","--es","mode","anr"] }
        return try await Runner().run(Command(base.path,args), timeout:45)
    }
    do {
        _ = try await probe(.standard,explicit:false,slow:false)
        Issue.record("Missing launcher unexpectedly succeeded")
    } catch Failure.exit(let code,let output) {
        #expect(code == 2 && LaunchIssue.detect(output,status:code) == .noEntry)
    }
    let forced = try await probe(.software,explicit:true,slow:false)
    #expect(forced.contains("DROIDSIM-RUN idle") || forced.contains("resumed and idle"))
    do {
        _ = try await probe(.standard,explicit:true,slow:true)
        Issue.record("Expected an ANR")
    } catch Failure.exit(let code,_) { #expect(code == 3) }
    let slow = try await probe(.slow,explicit:true,slow:true)
    #expect(slow.contains("resumed and idle"))
    _ = try await engine.call(["reset",instance])
}

@Test func commandHistoryKeepsDraftAndStopsAtEdges() {
    var history=CommandHistory()
    #expect(history.navigate(previous:true,draft:"draft")=="draft")
    history.append("getprop ro.droidsim")
    history.append("dumpsys battery")
    history.append("dumpsys battery")
    #expect(history.navigate(previous:true,draft:"pm")=="dumpsys battery")
    #expect(history.navigate(previous:true,draft:"")=="getprop ro.droidsim")
    #expect(history.navigate(previous:true,draft:"")=="getprop ro.droidsim")
    #expect(history.navigate(previous:false,draft:"")=="dumpsys battery")
    #expect(history.navigate(previous:false,draft:"")=="pm")
    #expect(history.navigate(previous:false,draft:"pm")=="pm")
}

@Test func adbHelpCommandsUseOnlySelectedEndpoint() throws {
    let bridge=Bridge(adb:"adb",port:5557)
    for line in ["getprop ro.product.model","getprop ro.build.version.release","dumpsys battery","dumpsys window","pm list packages","pm list packages -3","settings get system screen_brightness"] {
        let expected=["-s","127.0.0.1:5557","shell"]+line.split(separator:" ").map(String.init)
        #expect(try bridge.shell(line).args==expected)
    }
    #expect(throws:Failure.self) { try bridge.shell("adb shell getprop") }
    #expect(throws:Failure.self) { try bridge.shell("dumpsys battery | grep status") }
}
