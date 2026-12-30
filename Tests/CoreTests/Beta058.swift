import Foundation
import Testing
@testable import Core

private struct StorageFixture {
    let root=URL(fileURLWithPath:"/private/tmp/disk-"+UUID().uuidString,isDirectory:true)
    let id="pn-0123456789abcdef01234567"
    let disk:InstanceDisk
    let fm=FileManager.default
    let nested="Android/data/dev.pn.counter/files/Test/Video"
    init() throws {
        disk=try InstanceDisk(root:root,id:id,package:"dev.pn.counter")
        for path in ["Download","Music","Android/data/dev.pn.other/files","Android/data/dev.pn.counter/cache","Android/media/dev.pn.counter",nested] {
            try fm.createDirectory(at:disk.base.appendingPathComponent(path),withIntermediateDirectories:true)
        }
    }
    func cleanup(){try? fm.removeItem(at:root)}
    func create(_ path:String,_ text:String="Test") throws -> URL {
        let target=disk.base.appendingPathComponent(path)
        try Data(text.utf8).write(to:target)
        return target
    }
}
@Test func storageNestedFoldersAndIsolation() throws {
    let f=try StorageFixture()
    defer { f.cleanup() }
    _=try f.create(f.nested+"/a.mp4")
    _=try f.create("Download/doc.txt")
    _=try f.create("Android/data/dev.pn.other/files/b")
    _=try f.create("Android/data/dev.pn.counter/cache/c")
    _=try f.create("Android/media/dev.pn.counter/d")
    try f.fm.createSymbolicLink(at:f.disk.base.appendingPathComponent("Escape"),withDestinationURL:f.root)
    let tree=try f.disk.scan()
    #expect(tree.files==3 && tree.bytes==12 && !tree.partial)
    #expect(tree.folders.count==7)
    #expect(Set(tree.largest.map(\.name))==["a.mp4","doc.txt","d"])
    #expect(tree.folders.first{$0.id==f.nested}?.bytes==4)
    #expect(tree.folders.first{$0.id=="Android/data/dev.pn.counter/files"}?.files==1)
    #expect(tree.folders.allSatisfy{!$0.id.contains("other") && !$0.id.contains("Escape")})
    #expect(try InstanceDisk.inventory(f.root)==[f.id])
    #expect(throws:HostError.self){try InstanceDisk(root:f.root,id:f.id,package:"../../private")}
}
@Test func storageNoOverwriteAndTrashStaging() throws {
    let f=try StorageFixture()
    defer { f.cleanup() }
    let folder=try #require(try f.disk.scan().folders.first{$0.id==f.nested})
    let url=try f.create("Music/a.wav")
    let input=try MediaFile.picked(url)
    try f.disk.add(input,to:folder)
    #expect(throws:HostError.exists){try f.disk.add(input,to:folder)}
    let item=try #require(try f.disk.list(folder).first)
    let out=f.root.appendingPathComponent("copy.wav")
    try f.disk.export(item,from:folder,to:out)
    #expect(try Data(contentsOf:out)==Data("Test".utf8))
    #expect(throws:HostError.self){try f.disk.stageForTrash(input,from:folder,in:f.root)}
    let staged=try f.disk.stageForTrash(item,from:folder,in:f.root)
    #expect(try f.disk.list(folder).isEmpty)
    #expect(try Data(contentsOf:staged)==Data("Test".utf8))
    #expect(f.fm.fileExists(atPath:url.path))
}
@Test func storageRejectsReplacements() throws {
    let f=try StorageFixture()
    defer { f.cleanup() }
    let original=try f.create("Download/hello.mp4")
    let folder=try #require(try f.disk.scan().folders.first{$0.id=="Download"})
    let item=try #require(try f.disk.list(folder).first)
    try Data("Changed".utf8).write(to:original,options:.atomic)
    #expect(throws:HostError.changed){try f.disk.stageForTrash(item,from:folder,in:f.root)}
    let dir=try f.disk.location(folder)
    try f.fm.moveItem(at:dir,to:f.root.appendingPathComponent("old"))
    try f.fm.createSymbolicLink(at:dir,withDestinationURL:f.root)
    #expect(throws:HostError.self){try f.disk.list(folder)}
}
@Test func storageStableIdentity() throws {
    var file=APK(url:URL(fileURLWithPath:"/private/tmp/a.apk"),size:5)
    file.package="org.telegram.messenger.web"
    let id=file.instance
    #expect(id=="pn-7c1945567d38b3934a67aeb0")
    file.version="99"
    #expect(file.instance==id)
    file.separateData=true
    #expect(file.instance != id)
    file.named=NamedInstance(name:"Test",profile:"phone")
    let named=file.instance
    file.named?.profile="foldable"
    #expect(file.instance==named && named != id)
}
