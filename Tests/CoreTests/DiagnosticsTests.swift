import Testing
import Foundation
@testable import Core

private let fixture = """
DROIDSIM-RUN entry component=org.demo/.Home how=MAIN/LAUNCHER
DROIDSIM-RUN renderer=gpu gl_renderer=example
DROIDSIM-RUN window-frame first-content frame=3 since_start_ms=1860
I droidsim-ndk: DROIDSIM-NDK loaded /Users/privateuser/x/libearlystartup.so (needs: libdl.so)
E AndroidRuntime: java.lang.RuntimeException: https://secret.example/path?q=sensitive
E AndroidRuntime: Caused by: java.lang.IllegalStateException: password=12345
Fatal signal 11 (SIGSEGV), code 2, fault addr 0xabcd
E ActivityManager: ANR in org.demo (PID: 900)
E ActivityManager:     at org.demo.Home.onCreate(Home.java:48)
DROIDSIM-RUN anr process=org.demo waited_ms=5002
"""

private func attempt(_ index:Int) -> Attempt {
    let apk = APK(url:URL(fileURLWithPath:"/Users/privateuser/secret.apk"),size:450,
                  metadata:"package: name='org.demo' versionCode='45' versionName='0.8'")
    return Attempt(apk:apk,mode:.software,profile:"phone",activity:".Home",
                   tools:"Android CLI 1.1.17205650, apksim 0.1.0-bazel",
                   date:Date(timeIntervalSince1970:Double(index)),outcome:.failed,
                   code:3,readyMS:2000,durationMS:6987,issue:.nativeCrash,
                   evidence:Evidence(fixture),crash:false,stage:"running")
}

@Test func evidenceWhitelist() throws {
    let evidence = Evidence(fixture)
    #expect(evidence.signals == ["SIGSEGV"])
    #expect(evidence.exceptions == ["java.lang.RuntimeException","java.lang.IllegalStateException"])
    #expect(evidence.frames == ["org.demo.Home.onCreate"])
    #expect(evidence.component == "org.demo/.Home")
    #expect(evidence.renderer == "gpu")
    #expect(evidence.libraries == ["libearlystartup.so"])
    #expect(evidence.frameMS == "1860")
    #expect(evidence.anrMS == "5002")
    let record = attempt(12)
    #expect(record.summary.contains("0.1.0-bazel"))
    #expect(record.summary.contains("nativeCrash") && record.summary.contains("exit = 3"))
    let encoded = String(decoding:try JSONEncoder().encode(record),as:UTF8.self)
    for forbidden in ["secret","sensitive","privateuser","12345","0xabcd","Home.java","Users"] {
        #expect(!encoded.contains(forbidden))
    }
}

@Test func boundedLocalHistory() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:dir) }
    let store = HistoryStore(folder:dir)
    let limit=HistoryStore.capacity
    #expect(limit>=500)
    try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
    let seed=(0..<limit).reversed().map { attempt($0) }
    try JSONEncoder().encode(seed).write(to:dir.appendingPathComponent("attempts-v1.json"))
    for n in limit..<(limit+3) { _ = try await store.append(attempt(n)) }
    let again = HistoryStore(folder:dir)
    let items = try await again.load()
    #expect(items.count == limit)
    #expect(items.first?.date.timeIntervalSince1970 == Double(limit+2))
    #expect(items.last?.date.timeIntervalSince1970 == 3)
    let attributes = try FileManager.default.attributesOfItem(atPath:dir.appendingPathComponent("attempts-v1.json").path)
    #expect(attributes[.posixPermissions] as? Int == 0o600)
    try await again.clear()
    let after = try await store.load()
    #expect(after.isEmpty)
}

@Test func crashAttribution() throws {
    let fm = FileManager.default
    let root = URL(fileURLWithPath:"/private/tmp").appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at:root) }
    let id = "pn-0123456789abcdef01234567"
    let folder = root.appendingPathComponent(id)
    try fm.createDirectory(at:folder,withIntermediateDirectories:true)
    let url = folder.appendingPathComponent("last_crash.txt")
    let valid = "droidsim crash report\ntime: 0000\ninstance:  \(id)\npid:      900\nreason: fatal signal 11 (SIGSEGV)\nexit: 1\n"
    try valid.write(to:url,atomically:true,encoding:.utf8)
    let output = "droidsim_launcher: crash report: ignored\nFatal signal 11 (SIGSEGV) pid 900"
    func match(_ text:String, after:Date = .distantPast) -> String? {
        CrashReport.read(instance:id,since:after,output:text,root:root)
    }
    #expect(match(output) == valid)
    #expect(match("droidsim_launcher: crash report: x\n12-19 01:07:56.971 900 34 E ActivityManager: ANR") == valid)
    #expect(match(output,after:.distantFuture) == nil)
    #expect(match(output+"0") == nil)
    #expect(match("pid 900") == nil)
    try valid.replacingOccurrences(of:id,with:"other").write(to:url,atomically:true,encoding:.utf8)
    #expect(match(output) == nil)
    try fm.removeItem(at:url)
    let target = root.appendingPathComponent("real")
    try valid.write(to:target,atomically:true,encoding:.utf8)
    try fm.createSymbolicLink(at:url,withDestinationURL:target)
    #expect(match(output) == nil)
}

@Test func concurrentReports() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:dir) }
    let store = HistoryStore(folder:dir)
    try await withThrowingTaskGroup(of:Void.self) { group in
        for n in 0..<10 { group.addTask { _ = try await store.append(attempt(n)) } }
        try await group.waitForAll()
    }
    let items = try await store.load()
    #expect(Set(items.map(\.id)).count == 10)
}

@Test func historyLoadErrorPreservesOriginal() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:dir) }
    try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
    let url = dir.appendingPathComponent("attempts-v1.json")
    try "not-json".write(to:url,atomically:true,encoding:.utf8)
    let store = HistoryStore(folder:dir)
    await #expect(throws: (any Error).self) { try await store.append(attempt(1)) }
    #expect(try String(contentsOf:url,encoding:.utf8) == "not-json")
}

@Test func apkMarkers() {
    var apk = APK(url:URL(fileURLWithPath:"/test.apk"),size:1)
    apk.inspectManifest("E: manifest (line=1)\nE: application (line=2)\nio.flutter.example com.google.android.gms.version")
    apk.inspectLibraries("lib/arm64-v8a/libflutter.so\nlib/x86/libflutter.so\nassets/dummy/libunity.so\nlib/arm64-v8a/libhermes.so")
    #expect(apk.markers == ["GMS","Flutter","Hermes"])
}

@Test func nativeLocationWithoutPrivateAddresses() {
    let line = "W droidsim-ndk: fault relayed to the app's handler: signal 11 code 2 addr 0xabcdef pc /Users/privateuser/lib/test/libsynthetic.so+0x161c0 sp 0xcafe"
    let trace = LaunchTrace()
    trace.ingest(Data((line+"\n").utf8))
    let parsed = Evidence(trace.report(tail:Data(repeating:32,count:40000))+"\nDROIDSIM-UNIMPL libc.syscall(132)\nDROIDSIM-UNIMPL libc.syscall(57)")
    #expect(parsed.nativeModule=="libsynthetic.so+0x161c0")
    #expect(parsed.missingSyscalls==["132","57"])
    for secret in ["0xabcdef","0xcafe","privateuser","/lib/"] { #expect(!parsed.description.contains(secret)) }
}
