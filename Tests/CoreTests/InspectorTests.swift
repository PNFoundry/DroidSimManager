import Testing
import Foundation
@testable import Core

@Test func pathRules() {
    for name in ["/tmp/foo","x/../../y","a\\b","x//y","a/./b","C:stuff","a\nb","foo\0bar",".."] {
        #expect(!Archive.safe(name))
    }
    #expect(Archive.safe("res/values-ru/имя.xml"))
}

@Test func xmlConversion() throws {
    let source = """
    N: android=http://schemas.android.com/apk/res/android (line=1)
      E: manifest (line=1)
        A: package="org.demo"
        E: uses-permission (line=3)
          A: http://schemas.android.com/apk/res/android:name(0x0001)="android.permission.INTERNET"
        E: application (line=5)
          A: http://schemas.android.com/apk/res/android:label(0x0002)="A & B <C>" (Raw: "A & B <C>")
          E: activity-alias (line=9)
            A: http://schemas.android.com/apk/res/android:name(0x0001)=".Alias"
            E: intent-filter (line=10)
              A: http://schemas.android.com/apk/res/android:autoVerify(0x0003)=true
              E: action (line=11)
                A: http://schemas.android.com/apk/res/android:name(0x0001)="android.intent.action.VIEW"
              E: data (line=12)
                A: http://schemas.android.com/apk/res/android:scheme(0x0004)="https"
              E: data (line=13)
                A: http://schemas.android.com/apk/res/android:host(0x0005)="example.invalid"
    """
    let m = try Manifest(tree:source)
    #expect(m.xml.contains("A &amp; B &lt;C&gt;"))
    #expect(m.sections[.activities]?.count == 1)
    #expect(m.sections[.permissions]?.first?.contains("INTERNET") == true)
    #expect(m.sections[.links]?.first?.contains("autoVerify requested") == true)
    #expect(m.sections[.links]?.first?.contains("example.invalid") == true)
    #expect(XMLParser(data:Data(m.xml.utf8)).parse())
    #expect(throws:ArchiveError.self) { try Manifest(tree:"bad") }
}

@Test(.enabled(if:ProcessInfo.processInfo.environment["PN_STATIC"] == "1"))
func inspectSDKFixture() async throws {
    let url = URL(fileURLWithPath:try #require(ProcessInfo.processInfo.environment["PN_PROBE"]))
    let r = try await Inspection.inspect(url)
    let m = try #require(r.manifest)
    #expect(m.package=="dev.pn.hostprobe" && m.targetSDK=="36")
    #expect(r.apk.minSDK=="26" && r.apk.version=="1.1")
    #expect(r.verified==true && r.signature.contains("certificate SHA-256 digest"))
    #expect(r.sha256.count == 64)
    let reference = try await Runner().run(Command("/usr/bin/shasum",["-a","256",url.path]))
    #expect(reference.hasPrefix(r.sha256))
    #expect(XMLParser(data:Data(m.xml.utf8)).parse())
    #expect(m.sections[.links]?.count==2 && m.sections[.filters]?.count==3)
    #expect(m.sections[.permissions]?.count==2)
    for group in [InspectorPage.activities,.services,.receivers,.providers] {
        #expect(m.sections[group]?.count==1)
    }
    #expect(r.dex.map(\.name)==["classes.dex"])
    let resource = try #require(r.resources.first { $0.name=="res/raw/demo.txt" })
    if case .text(let s) = try await r.preview(resource) { #expect(s.contains("Hello PN")) }
    else { Issue.record("Missing preview") }
    let table = try #require(r.resources.first { $0.name=="resources.arsc" })
    if case .text(let s) = try await r.preview(table) { #expect(s.contains("string/hello")) }
    else { Issue.record("Missing resources") }
    print("Inspector:",r.members.count,"entries, SHA-256",r.sha256)
}

@Test func archiveGuards() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
    defer { try? FileManager.default.removeItem(at:dir) }
    let path = dir.appendingPathComponent("AndroidManifest.xml")
    let archive = dir.appendingPathComponent("probe.zip")
    let data = Data(String(repeating:"bounded manifest ",count:200).utf8)
    try data.write(to:path)
    _ = try await Runner().run(Command("/usr/bin/zip",["-qj",archive.path,path.path]))
    let z = try Archive(archive)
    #expect(try z.read("AndroidManifest.xml",limit:9999)==data)
    #expect(throws:ArchiveError.self) { try z.read("AndroidManifest.xml",limit:100) }
    let bytes = try Data(contentsOf:archive)
    let directory = try #require(bytes.range(of:Data([80,75,1,2]))?.lowerBound)
    for (delta,byte) in [(46,UInt8(47)),(27,127),(41,160),(8,1)] {
        var edited = bytes
        edited[directory+delta] = byte
        try edited.write(to:archive)
        #expect(throws:ArchiveError.self) { try Archive(archive) }
    }
    var overlap = bytes
    overlap[28] = 0xff
    overlap[29] = 0xff
    try overlap.write(to:archive)
    #expect(throws:ArchiveError.self) { try Archive(archive).read("AndroidManifest.xml",limit:9999) }
    var broken = bytes
    broken[directory+16] ^= 0x10
    try broken.write(to:archive)
    #expect(throws:ArchiveError.self) { try Archive(archive).read("AndroidManifest.xml",limit:9999) }
    try bytes.prefix(28).write(to:archive)
    #expect(throws:ArchiveError.self) { try Archive(archive) }
}

@Test(.enabled(if:ProcessInfo.processInfo.environment["PN_INTEGRATION"]=="1"))
func inspectNativePlaceholder() async throws {
    let dir = try #require(ProcessInfo.processInfo.environment["PN_VARIANTS"])
    let url = URL(fileURLWithPath:dir).appendingPathComponent("wrongABI.apk")
    let report = try await Inspection.inspect(url)
    #expect(report.libraries.map(\.name)==["lib/x86/libtest.so"])
    #expect(report.apk.abi=="x86")
}

@Test func outputLimits() async throws {
    let c = Command("/usr/bin/printf",["%s","123456789"])
    await #expect(throws:ArchiveError.self) { try await Runner().bytes(c,timeout:3,limit:8) }
    let bytes = try await Runner().bytes(c,timeout:3,limit:8,rejectTruncation:false)
    #expect(String(decoding:bytes,as:UTF8.self)=="23456789")
}

@Test func standaloneAPK() async throws {
    let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:false)
    defer { try? FileManager.default.removeItem(at:dir) }
    let file=dir.appendingPathComponent("Standalone test.APK")
    let manifest=dir.appendingPathComponent("AndroidManifest.xml")
    try Data("fixture".utf8).write(to:manifest)
    _ = try await Runner().run(Command("/usr/bin/zip",["-qj",file.path,manifest.path]))
    let scanner=Core.Scanner()
    let apk=try await scanner.single(file,tool:nil)
    #expect(apk.url==file)
    #expect(await scanner.cache.isEmpty)
    let link=dir.appendingPathComponent("link.apk")
    try FileManager.default.createSymbolicLink(at:link,withDestinationURL:file)
    await #expect(throws:Failure.self) { try await scanner.single(link,tool:nil) }
    try Data("broken".utf8).write(to:file)
    await #expect(throws:Failure.self) { try await scanner.single(file,tool:nil) }
    await #expect(throws:Failure.self) { try await scanner.single(manifest,tool:nil) }
}
