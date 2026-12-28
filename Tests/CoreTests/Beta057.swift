import Foundation
import Testing
@testable import Core

private struct MediaFixture {
    let root=URL(fileURLWithPath:"/private/tmp/pn-media-"+UUID().uuidString,isDirectory:true)
    let guest:GuestFiles
    var folder:URL { root.appendingPathComponent("Mac") }
    init() throws {
        guest=try GuestFiles("pn-0123456789abcdef01234567",root:root)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        try FileManager.default.createDirectory(at:guest.folder,withIntermediateDirectories:true)
    }
    func erase() { try? FileManager.default.removeItem(at:root) }
    func create(_ filename:String,size:Int64=16) throws -> URL {
        let file=folder.appendingPathComponent(filename)
        try Data().write(to:file)
        let handle=try FileHandle(forWritingTo:file)
        try handle.truncate(atOffset:UInt64(size))
        try handle.close()
        return file
    }
}

@Test func mediaRoutesAndComparison() throws {
    let f=try MediaFixture()
    defer { f.erase() }
    let movie=try f.create("Test.mp4"), photo=try f.create("Image.png"), plain=try f.create("Note.txt")
    try f.guest.send(plain)
    try f.guest.send(photo)
    var comparison=MediaComparison()
    let files=try MediaFile.scan(f.folder)
    #expect(files.count==2)
    let first=try comparison.compare(files,with:f.guest.inventory())
    #expect(first[photo.path] == .identical("Pictures"))
    #expect(first[movie.path] == .absent)
    let old=f.guest.folder.appendingPathComponent("Test.mp4")
    try FileManager.default.copyItem(at:movie,to:old)
    let legacy=try comparison.compare(files,with:f.guest.inventory())
    #expect(legacy[movie.path] == .identical("Download"))
    try Data(repeating:1,count:16).write(to:old)
    let changed=try comparison.compare(files,with:f.guest.inventory())
    #expect(changed[movie.path] == .different("Download"))
    try f.guest.send(movie)
    let current=try f.guest.inventory()
    #expect(current.count==4)
    #expect(try comparison.compare(files,with:current)[movie.path] == .identical("Movies"))
    let imported=try #require(current.first{$0.directory=="Movies"})
    let out=f.root.appendingPathComponent("copy.mp4")
    try f.guest.export(imported,to:out)
    #expect(try Data(contentsOf:out)==Data(contentsOf:movie))
    #expect(throws:HostError.exists) { try f.guest.export(imported,to:out) }
    #expect(throws:HostError.self) { try f.guest.export(MediaFile.picked(movie),to:f.root.appendingPathComponent("other.mp4")) }
    #expect(try f.guest.inventory().contains{$0.directory=="Download" && $0.name=="Note.txt"})
}

@Test func mediaLargeTransfer() throws {
    let f=try MediaFixture()
    defer { f.erase() }
    let url=try f.create("Large.mp4",size:212_900_000)
    let files=try MediaFile.scan(f.folder)
    let small=TransferLimits(automatic:128)
    #expect(try f.guest.importMedia(files,automatic:true,limits:small).failures[url.path] == .limit)
    let result=try f.guest.importMedia(files,automatic:true)
    #expect(result.bytes==212_900_000 && result.copied==1)
    let snapshot=try f.guest.inventory()
    #expect(snapshot.first?.directory=="Movies")
    #expect(snapshot.first?.size==212_900_000)
    let above=try f.create("Over.mp4",size:1_073_741_825)
    #expect(throws:HostError.limit) { try f.guest.send(above) }
}

@Test func mediaCancellationAndReplacement() async throws {
    let f=try MediaFixture()
    defer { f.erase() }
    let source=try f.create("Test.wav",size:1_048_576)
    let items=try MediaFile.scan(f.folder)
    let task=Task.detached { try f.guest.importMedia(items) { _ in
        withUnsafeCurrentTask { $0?.cancel() }
    } }
    do { _=try await task.value; Issue.record("Cancellation ignored") }
    catch is CancellationError {}
    let dir=f.guest.storage.appendingPathComponent("Music")
    #expect(try FileManager.default.contentsOfDirectory(atPath:dir.path).isEmpty)
    try Data(repeating:7,count:1_048_576).write(to:source,options:.atomic)
    #expect(try f.guest.importMedia(items).failures[source.path] == .changed)
    #expect(try f.guest.inventory().isEmpty)
}

@Test func mediaGuestBoundaries() throws {
    let f=try MediaFixture()
    defer { f.erase() }
    let file=try f.create("test.jpg")
    let fm=FileManager.default
    try fm.createSymbolicLink(at:f.guest.storage.appendingPathComponent("Pictures"),withDestinationURL:f.folder)
    try fm.createSymbolicLink(at:f.guest.folder.appendingPathComponent("link.jpg"),withDestinationURL:file)
    try fm.linkItem(at:file,to:f.guest.folder.appendingPathComponent("hard.jpg"))
    #expect(try f.guest.inventory().isEmpty)
    #expect(try MediaFile.scan(f.folder).isEmpty)
    #expect(throws:HostError.self) { try f.guest.receive("hard.jpg",to:f.root.appendingPathComponent("copy.jpg")) }
}

@Test func mediaAlarmAndDuplicateRouting() throws {
    let f=try MediaFixture()
    defer { f.erase() }
    let alarms=f.folder.appendingPathComponent("Alarms")
    try FileManager.default.createDirectory(at:alarms,withIntermediateDirectories:true)
    let sound=alarms.appendingPathComponent("PN.wav")
    try Data("test".utf8).write(to:sound)
    let manual=try MediaFile.picked(sound)
    #expect(manual.directory=="Alarms")
    let items=try MediaFile.scan(f.folder)
    #expect(items.map(\.directory)==["Alarms"])
    try f.guest.send(sound)
    let result=try f.guest.importMedia(items,automatic:true)
    #expect(result.existing==1 && result.bytes==0 && result.skipped==0)
    #expect(try f.guest.inventory().map(\.directory)==["Alarms"])
    #expect(TransferLimits().policy != TransferLimits(automatic:128).policy)
    #expect(TransferLimits().policy != TransferLimits(batch:256).policy)
    #expect(TransferLimits().policy == TransferLimits(manual:128).policy)
}
