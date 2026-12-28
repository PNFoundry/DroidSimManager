import Foundation
import Testing
@testable import Core

@Test func newVersionsAndInstances() {
    let a=APK(url:URL(fileURLWithPath:"/a.apk"),size:42,metadata:"package: name='pn.a' versionCode='9'")
    let b=APK(url:URL(fileURLWithPath:"/b.apk"),size:42,metadata:"package: name='pn.a' versionCode='10'")
    #expect(a.newer(in:[b,a])?.id==b.id)
    #expect(b.newer(in:[a,b])==nil)
    #expect(a.instance==b.instance && a.separateID != b.separateID)
}
@Test func ownResources() async throws {
    let children=try (0..<2).map { _ in
        let child=Process()
        child.executableURL=URL(fileURLWithPath:"/bin/sleep")
        child.arguments=["5"]
        try child.run()
        return child
    }
    defer { for child in children { child.terminate(); child.waitUntilExit() } }
    try await Task.sleep(for:.milliseconds(80))
    let roots=["a":children[0].processIdentifier,"b":children[1].processIdentifier,"other":getpid()]
    let initial=ResourceSample.sample(roots,previous:[:])
    #expect(initial.count==2 && initial["other"]==nil)
    #expect(initial["a"]?.cpu==nil)
    #expect((initial["a"]?.bytes ?? 0)>0)
    let second=ResourceSample.sample(roots,previous:initial)
    #expect(second["a"]?.cpu != nil)
    #expect(ResourceSample.sample([:],previous:second).isEmpty)
}
@Test func mediaIsolationAndCopies() throws {
    let fm=FileManager.default
    let root=URL(fileURLWithPath:"/private/tmp/"+UUID().uuidString)
    let folder=root.appendingPathComponent("Media")
    let instance="pn-0123456789abcdef01234567"
    let guest=try GuestFiles(instance,root:root)
    let sd=root.appendingPathComponent(instance+"/sdcard")
    try fm.createDirectory(at:folder.appendingPathComponent("Alarms"),withIntermediateDirectories:true)
    defer { try? fm.removeItem(at:root) }
    #expect(try guest.importMedia(MediaFile.scan(folder)).copied==0)
    try fm.createDirectory(at:sd,withIntermediateDirectories:true)
    for name in ["Alarms/test.wav","note.mp4","data.txt","test.jpg"] {
        try Data("synthetic".utf8).write(to:folder.appendingPathComponent(name))
    }
    try fm.createSymbolicLink(at:folder.appendingPathComponent("link.jpg"),withDestinationURL:folder.appendingPathComponent("test.jpg"))
    try fm.createSymbolicLink(at:sd.appendingPathComponent("Movies"),withDestinationURL:root)
    let files=try MediaFile.scan(folder)
    #expect(files.count==3)
    let result=try guest.importMedia(files)
    #expect(result.copied==2 && result.skipped==1)
    #expect(!fm.fileExists(atPath:root.appendingPathComponent("note.mp4").path))
    #expect(try guest.importMedia(files).existing==2)
    #expect(try Data(contentsOf:sd.appendingPathComponent("Alarms/test.wav"))==Data("synthetic".utf8))
}

@Test func reviewRequiresControl() {
    #expect(AgentTool.compatibility_rate.control)
    #expect(AgentTool.compatibility_rate.valid(["app":"a1","rating":"partial","text":"Opened test screen"]))
    #expect(!AgentTool.compatibility_rate.valid(["app":"a1","rating":"unknown","text":"Opened"]))
    #expect(!AgentTool.compatibility_rate.valid(["app":"a1","rating":"works","text":"x\ny"]))
}
