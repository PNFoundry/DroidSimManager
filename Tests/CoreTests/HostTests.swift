import Testing
import Foundation
@testable import Core

@Test func instanceOptions() throws {
    let name = UUID().uuidString
    let db = try #require(UserDefaults(suiteName:name))
    defer { db.removePersistentDomain(forName:name) }
    var value = HostOptions()
    #expect(!value.notify && !value.syncAppearance)
    #expect(value.arguments.joined().contains("RECORD_AUDIO"))
    value.muted = true
    value.notify = true
    value.syncAppearance = true
    value.save("one",defaults:db)
    let restored = HostOptions.load("one",defaults:db)
    #expect(restored.muted && restored.syncAppearance && !restored.notify)
    #expect(HostOptions.load("two",defaults:db) == HostOptions())
    let cmd = Engine("/bin/false").launch(APK(url:URL(fileURLWithPath:"/example.apk"),size:1),profile:"phone",host:value)
    #expect(cmd.args.suffix(3)==["--audio","null","--desktop-notifications"])
    value.denyAll=true
    #expect(value.arguments==["--deny-permissions","--audio","null"])
}

@Test func outboundSafety() {
    #expect(HostInput.allowed("PN-Тест & hello"))
    #expect(!HostInput.allowed("line\nbreak") && !HostInput.allowed("--help"))
    #expect(!HostInput.allowed(String(repeating:"x",count:1025)))
    #expect(HostInput.web("https://example.invalid/path") != nil)
    for address in ["file:///tmp/unsafe","https://user:pass@example.org","http://example.org",
                    "https://example.org:9000","https://example.org/a?token=test","https://localhost",
                    "https://example.org/#password","javascript:alert(1)"] {
        #expect(HostInput.web(address)==nil)
    }
}

@Test func fileExchange() throws {
    let fm = FileManager.default
    let root = URL(fileURLWithPath:"/private/tmp").appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at:root) }
    let id = "pn-0123456789abcdef01234567"
    let guest = try GuestFiles(id,root:root)
    try fm.createDirectory(at:guest.folder,withIntermediateDirectories:true)
    let folder = root.appendingPathComponent(id)
    #expect(try guest.dataDirectory(reportedPath:folder.path).path == folder.path)
    #expect(throws:HostError.self) { try guest.dataDirectory(reportedPath:root.path) }
    let source = root.appendingPathComponent("данные 1.txt")
    try Data("PN".utf8).write(to:source)
    try guest.send(source)
    #expect(throws:HostError.self) { try guest.send(source) }
    let target=root.appendingPathComponent("out.txt")
    try guest.receive(source.lastPathComponent,to:target)
    #expect(try Data(contentsOf:target)==Data("PN".utf8))
    #expect(throws:HostError.self) { try guest.receive("../../test",to:target) }
    #expect(throws:HostError.self) { try GuestFiles("../tmp",root:root) }
    let link=guest.folder.appendingPathComponent("link.txt")
    try fm.createSymbolicLink(at:link,withDestinationURL:source)
    #expect(throws:HostError.self) { try guest.receive("link.txt",to:target) }
    #expect(throws:HostError.self) { try guest.send(link) }
    try fm.removeItem(at:guest.folder)
    try fm.createSymbolicLink(at:guest.folder,withDestinationURL:root)
    #expect(throws:HostError.self) { try guest.validatedFolder() }
}

@Test(.enabled(if:ProcessInfo.processInfo.environment["PN_HOST_LIVE"]=="1"))
func liveHostProbe() async throws {
    let tools = Tools()
    let engine = Engine(try #require(tools.cli))
    let url = URL(fileURLWithPath:try #require(ProcessInfo.processInfo.environment["PN_PROBE"]))
    let checked = try await Inspection.inspect(url)
    try #require(checked.verified == true && checked.apk.package=="dev.pn.hostprobe")
    let id = "pn-" + String(UUID().uuidString.lowercased().replacingOccurrences(of:"-",with:"").prefix(24))
    let exchange = try GuestFiles(id)
    let fm = FileManager.default
    guard !fm.fileExists(atPath:exchange.folder.deletingLastPathComponent().deletingLastPathComponent().path) else {
        throw HostError.exists
    }
    try fm.createDirectory(at:exchange.folder,withIntermediateDirectories:true)
    // Like fileExchange(), use a physical path so O_NOFOLLOW_ANY never sees a /var alias.
    let temp=URL(fileURLWithPath:"/private/tmp").appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at:temp,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
    defer { try? fm.removeItem(at:temp) }
    let source=temp.appendingPathComponent("pn-import.txt")
    try Data("PN-import".utf8).write(to:source)
    let incoming=try MediaFile.picked(source)
    try #require(incoming.directory=="Download")
    try exchange.send(source)
    try #require(fm.fileExists(atPath:exchange.folder.appendingPathComponent("pn-import.txt").path))
    print("PASS synthetic guest import")
    let args = [url.path,"--instance",id,"--window","--profile","phone-small","--audio","host","--desktop-notifications","--timeout","45"] + HostOptions().arguments
    let trace = LaunchTrace()
    let run = try await Runner().start(engine.command(args),trace:trace)
    defer { run.stop() }
    for _ in 0..<90 where !trace.isReady && run.running { try await Task.sleep(for:.milliseconds(150)) }
    try #require(trace.isReady)
    _ = try await engine.call(["input",id,"tap","300","500"])
    _ = try await engine.call(["input",id,"key","A"])
    try await engine.typeText(id,"PN-Тест")
    _ = try await engine.call(["ctl",id,"input","scroll","300","500","1"])
    _ = try await engine.call(["ctl",id,"input","pinch","300","500","30","80","350"])
    let notification = try await engine.call(["dumpsys","--instance",id,"notification"])
    #expect(notification.contains("PN probe"))
    let location = try await engine.call(["path",id])
    #expect(try exchange.dataDirectory(reportedPath:location).lastPathComponent == id)
    for _ in 0..<70 where !run.output.text.contains("text matches=true") { try await Task.sleep(for:.milliseconds(150)) }
    let log=run.output.text
    for marker in ["text matches=true","key A action=0","touch action=0","generic action=8 source=8194 scroll=1.0","touch action=5 pointers=2","import=true","played=9600","notification count=1"] {
        #expect(log.contains(marker))
    }
    print("CoreAudio opened:",log.contains("backend=sdl:coreaudio"), "desktop transport:",notification.contains("desktop=osascript"))
    let dest=temp.appendingPathComponent("out.txt")
    try #require(fm.fileExists(atPath:exchange.folder.appendingPathComponent("pn-synthetic.txt").path))
    try exchange.receive("pn-synthetic.txt",to:dest)
    #expect(try Data(contentsOf:dest)==Data("PN-export".utf8))
    try await engine.appearance(id,dark:true)
    for _ in 0..<15 where !run.output.text.contains("theme=32") { try await Task.sleep(for:.milliseconds(150)) }
    #expect(run.output.text.contains("theme=32"))
    _ = try await engine.call(["ctl",id,"quit"])
    for _ in 0..<30 where run.running { try await Task.sleep(for:.milliseconds(100)) }
    try #require(run.code == 0)
    _ = try await engine.call(["reset",id])
}
