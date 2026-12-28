import Foundation
import Testing
@testable import Core

private let fm=FileManager.default
private func layout() throws -> (URL,PackageStore,Tools) {
    let home=URL(fileURLWithPath:"/private/tmp/pn-"+UUID().uuidString,isDirectory:true)
    try fm.createDirectory(at:home,withIntermediateDirectories:true)
    func fixture(_ path:String) throws {
        let url=home.appendingPathComponent(path)
        try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try Data("fixture".utf8).write(to:url)
        try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:url.path)
    }
    let pack=".android/cli/packs/1.2.3/apksim/"
    try fixture(pack+"lib/apksim/tools/apksim")
    try fm.createDirectory(at:home.appendingPathComponent(pack+"bin"),withIntermediateDirectories:true)
    try fm.createSymbolicLink(atPath:home.appendingPathComponent(pack+"bin/apksim").path,withDestinationPath:"../lib/apksim/tools/apksim")
    for path in ["platform-tools/adb","platform-tools/source.properties","build-tools/36.1.0/aapt2","build-tools/36.1.0/source.properties"] {
        try fixture("Library/Android/sdk/"+path)
    }
    var tools=Tools(home:home.path,bins:[],sdk:nil)
    tools.locatePack("1.2.3",home:home.path)
    return (home,PackageStore(home:home),tools)
}
@Test func removeRestartRestore() throws {
    let (home,store,tools)=try layout()
    defer { try? fm.removeItem(at:home) }
    let packages=store.installed(tools)
    try #require(packages.map(\.step)==[.pack,.adb,.build])
    let sample=home.appendingPathComponent("untouched.apk")
    try Data("unrelated".utf8).write(to:sample)
    for p in packages {
        #expect((store.usage(p) ?? 0)>0)
        _=try store.remove(p)
    }
    var after=Tools(home:home.path,bins:[],sdk:nil)
    after.locatePack("1.2.3",home:home.path)
    #expect(after.pack==nil && after.adb==nil && after.aapt==nil)
    let reopened=PackageStore(home:home)
    let backups=reopened.backups()
    try #require(backups.count==3)
    for p in backups { try reopened.restore(p) }
    #expect(store.backups().isEmpty)
    #expect(store.installed(tools)==packages)
    #expect(try Data(contentsOf:sample)==Data("unrelated".utf8))
}
@Test func rejectConflictingRestoreAndExternalTools() throws {
    let (home,store,tools)=try layout()
    defer { try? fm.removeItem(at:home) }
    var other=tools
    other.adb="/opt/homebrew/bin/adb"; other.aapt="/external/aapt2"; other.pack="/tmp/bin/apksim"
    #expect(store.installed(other).isEmpty)
    let original=try #require(store.installed(tools).first)
    let saved=try store.remove(original)
    try fm.copyItem(at:saved.location,to:original.location)
    #expect(throws:PackageFailure.occupied) { try store.restore(saved) }
    #expect(throws:PackageFailure.changed) { try store.remove(original) }
    let replacement=try #require(store.installed(tools).first)
    _=try store.remove(replacement)
    try store.restore(saved)
    #expect(store.installed(tools).first==original)
    #expect(store.backups().count==1)
}
@Test func noLinkedRemovalOrResidualTraversal() throws {
    let (home,store,tools)=try layout()
    defer { try? fm.removeItem(at:home) }
    let adb=try #require(store.installed(tools).first { $0.step == .adb })
    let link=home.appendingPathComponent("other")
    try fm.moveItem(at:adb.location,to:link)
    try fm.createSymbolicLink(at:adb.location,withDestinationURL:link)
    #expect(throws:PackageFailure.changed) { try store.remove(adb) }
    #expect(store.installed(tools).count==2)
    #expect(store.residuals(["../../other","pn-invalid"]).isEmpty)
    #expect(fm.fileExists(atPath:link.appendingPathComponent("adb").path))
}

@Test func externalAndReplacedPackagesAreProtected() throws {
    let (home,store,tools)=try layout()
    defer { try? fm.removeItem(at:home) }
    let suite="pn.ledger."+UUID().uuidString
    let db=try #require(UserDefaults(suiteName:suite))
    defer { db.removePersistentDomain(forName:suite) }
    let ledger=PackageLedger(db)
    let installed=store.installed(tools)
    try #require(installed.count==3)
    #expect(throws:PackageFailure.unsafe) { try store.removeOwned(installed,ledger:ledger) }
    ledger.record(installed[0])
    #expect(throws:PackageFailure.unsafe) { try store.removeOwned(installed,ledger:ledger) }
    #expect(store.installed(tools)==installed)
    try store.removeOwned([installed[0]],ledger:ledger)
    let saved=try #require(store.backups().first)
    #expect(PackageLedger(db).owns(saved))
    try store.restore(saved)
    #expect(throws:PackageFailure.occupied) { try store.requireAbsent(.pack,cliVersion:"1.2.3") }
    let exe=installed[0].original.appendingPathComponent("lib/apksim/tools/apksim")
    try Data("changed".utf8).write(to:exe,options:.atomic)
    try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:exe.path)
    let current=try #require(store.installed(tools).first)
    #expect(!ledger.owns(current))
    #expect(throws:PackageFailure.unsafe) { try store.removeOwned([current],ledger:ledger) }
    #expect(throws:PackageFailure.changed) { try store.removeOwned([installed[0]],ledger:ledger) }
}

@Test func privateScopeAndCache() async throws {
    let (home,store,tools)=try layout()
    defer { try? fm.removeItem(at:home) }
    var scoped=Tools.scoped(home.path)
    scoped.locatePack("1.2.3")
    scoped.cli="/test/android"
    #expect(scoped.pack==tools.pack && scoped.aapt==tools.aapt && scoped.adb==tools.adb)
    for step in [SetupStep.adb,.build,.pack] {
        let c=try #require(step.commands(scoped).first)
        #expect(c.toolHome==home.path)
        #expect(c.display.contains("ANDROID_USER_HOME="))
    }
    let before=ProcessInfo.processInfo.environment["HOME"]
    for (name,value) in [("HOME",home.path),("ANDROID_USER_HOME",home.path+"/.android"),("ANDROID_HOME",home.path+"/Library/Android/sdk")] {
        let child=try await Runner().run(Command("/usr/bin/printenv",[name],toolHome:home.path))
        #expect(child==value)
    }
    #expect(ProcessInfo.processInfo.environment["HOME"]==before)
    let cache=home.appendingPathComponent("cache.plist")
    let scanner=Core.Scanner(storage:cache)
    let f=home.appendingPathComponent("file.apk")
    try Data("example".utf8).write(to:f)
    _=try await scanner.scan(home,tool:nil)
    try await scanner.clearCache()
    #expect(!fm.fileExists(atPath:cache.path) && fm.fileExists(atPath:f.path))
    #expect(try await scanner.scan(home,tool:nil,cachedOnly:true).isEmpty)
    #expect(store.installed(tools).count==3)
}

@Test(.enabled(if:ProcessInfo.processInfo.environment["PN_PRIVATE_PROBE"]=="1"))
func realPrivateCycle() async throws {
    // Disposable local clones of the already-installed reference toolchain. Never distributed.
    let original=NSHomeDirectory()
    let home=URL(fileURLWithPath:"/private/tmp/pn-"+UUID().uuidString.prefix(10),isDirectory:true)
    try fm.createDirectory(at:home,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
    defer { try? fm.removeItem(at:home) }
    let version="1.1.17205650"
    for path in [".android/bin/android-cli",".android/cli/bundles",".android/cli/packs/"+version+"/apksim",
                 "Library/Android/sdk/platform-tools","Library/Android/sdk/build-tools/36.1.0"] {
        let file=home.appendingPathComponent(path)
        try fm.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
        try fm.copyItem(at:URL(fileURLWithPath:original+"/"+path),to:file)
    }
    let suite="pn.private."+UUID().uuidString
    let db=try #require(UserDefaults(suiteName:suite))
    defer { db.removePersistentDomain(forName:suite) }
    let ledger=PackageLedger(db)
    let store=PackageStore(home:home)
    var tools=Tools.scoped(home.path)
    let cli=try #require(tools.cli)
    let engine=Engine(cli,toolHome:home.path)
    try #require(Tools.version(try await engine.cliVersion())==version)
    tools.locatePack(version)
    let installed=store.installed(tools)
    try #require(installed.count==3)
    for package in installed { ledger.record(package) }
    let instance="pnprivate-"+UUID().uuidString.prefix(8).lowercased()
    let sample=URL(fileURLWithPath:fm.currentDirectoryPath).appendingPathComponent(".build/sample/PN Тест & Demo.apk")
    let apk=try await Inspection.inspect(sample,tools:tools)
    try #require(apk.apk.package=="dev.pn.counter")
    func launch() async throws {
        let path=try await engine.call(["path",instance])
        try #require(path==engine.runRoot.appendingPathComponent(instance).path)
        let result=try await engine.call([sample.path,"--instance",instance,"--profile","phone","--window","--deny-permissions","--audio","null","--exit-after-launch","--timeout","35"],timeout:50)
        try #require(result.contains("resumed and idle") || result.contains("DROIDSIM-RUN idle"))
    }
    try await launch()
    try store.removeOwned(installed,ledger:ledger)
    var missing=Tools.scoped(home.path)
    missing.locatePack(version)
    #expect(SetupStep.missing(missing)==[.pack,.adb,.build])
    #expect(fm.fileExists(atPath:engine.runRoot.appendingPathComponent(instance).path))
    for p in store.backups() { try store.restore(p) }
    try #require(store.installed(tools)==installed)
    try await launch()
    print("PASS isolated CLI, separate engine data, protected receipts, removal, rediscovery, restore, second launch")
}

@Test func inventoryFindsSecondaryToolsWithoutSelectingThem() throws {
    let (home,_,tools)=try layout()
    defer { try? fm.removeItem(at:home) }
    let bin=home.appendingPathComponent("bin")
    try fm.createDirectory(at:bin,withIntermediateDirectories:false)
    try fm.copyItem(at:URL(fileURLWithPath:try #require(tools.adb)),to:bin.appendingPathComponent("adb"))
    let duplicate=Tools(home:home.path,bins:[bin.path],sdk:nil)
    #expect(duplicate.adb==bin.appendingPathComponent("adb").path)
    let rows=duplicate.locations(home:home.path,bins:[bin.path])
    let existing=try #require(tools.adb)
    #expect(rows["ADB"]?.contains(existing)==true)
    let scoped=Tools.scoped(home.path)
    #expect(scoped.adb==tools.adb)
    #expect(scoped.locations(home:home.path,bins:[bin.path])["ADB"]?.count==1)
}
