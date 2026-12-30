#if PN_HISTORY_TEST
import AppKit
import Core

@MainActor func mockInstallation(_ m:Model,preview:() async throws -> Void) async throws {
    let parent=URL(fileURLWithPath:"/private/tmp/pn-install-"+UUID().uuidString,isDirectory:true)
    let dir=parent.appendingPathComponent(".pn-droidsim-123456abcdef",isDirectory:true)
    let fm=FileManager.default
    try fm.createDirectory(at:dir,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
    defer { try? fm.removeItem(at:parent) }
    let bin=dir.appendingPathComponent(".android/bin/android-cli")
    try fm.createDirectory(at:bin.deletingLastPathComponent(),withIntermediateDirectories:true)
    let script="""
    #!/bin/sh
    set -eu
    case "$HOME" in /private/tmp/pn-install-*) ;; *) exit 30;; esac
    test "$ANDROID_USER_HOME" = "$HOME/.android"
    test "$ANDROID_HOME" = "$HOME/Library/Android/sdk"
    case "$*" in
      "--no-metrics --version") echo 1.2.3 ;;
      "--no-metrics apksim -- version")
        p="$HOME/.android/cli/packs/1.2.3/apksim"
        if ! test -d "$p"; then
          mkdir -p "$p/bin" "$p/lib/apksim/tools"
          cp "$0" "$p/lib/apksim/tools/apksim"
          ln -s ../lib/apksim/tools/apksim "$p/bin/apksim"
        fi
        echo 'droidsim 0.1.0-bazel' ;;
      "--no-metrics apksim -- profiles --names") echo phone ;;
      "--no-metrics --sdk=$ANDROID_HOME sdk install --no-downgrade "*)
        case "$6" in platform-tools) name=adb ;; build-tools/36.1.0) name=aapt2 ;; *) exit 10 ;; esac
        if test -f "$HOME/offline"; then echo "synthetic network failure"; exit 12; fi
        mkdir -p "$ANDROID_HOME/$6"
        echo 'Pkg.Revision=37.0.3' > "$ANDROID_HOME/$6/source.properties"
        cp "$0" "$ANDROID_HOME/$6/$name" ;;
      version) echo 'Version 1.0.0' ;;
      *) exit 50 ;;
    esac
    """
    try script.write(to:bin,atomically:true,encoding:.utf8)
    try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:bin.path)
    m.folder=nil
    m.retireSessions()
    let service=m.maintenance
    service.useFixture(dir.path,active:false)
    m.tools.cli=bin.path
    try fm.setAttributes([.posixPermissions:0o755],ofItemAtPath:dir.path)
    guard let repair=Maintenance.pendingRepair else {throw Failure.unavailable("missing permission review")}
    await service.perform(.environment,m)
    guard service.privateHome==nil,Maintenance.pendingRepair==repair else {throw Failure.unavailable("silent permission change")}
    await service.perform(.environment,m,repair:repair)
    guard service.privateHome==dir.path,Maintenance.valid(dir.path),m.tools.toolHome==dir.path else {
        throw Failure.unavailable("confirmed switch "+m.progress)
    }
    print("PASS 0755 explicit recovery and switch to manager environment")
    guard m.engine == nil,SetupStep.missing(m.tools)==[.pack,.adb,.build] else { throw Failure.unavailable("initial inventory") }
    m.page="tools"
    try await Task.sleep(for:.milliseconds(350))
    m.testInstall.toggle()
    try await Task.sleep(for:.milliseconds(700))
    guard NSApp.windows.contains(where:{$0.attachedSheet != nil}) else { throw Failure.unavailable("installer sheet") }
    let pending=dir.appendingPathComponent("Counter.apk")
    m.awaitingTools=pending
    m.testConfirm.toggle()
    for _ in 0..<100 {
        try await Task.sleep(for:.milliseconds(150))
        if !m.setupRunning && service.managed.count==3 { break }
    }
    guard m.engine != nil,service.managed.count==3 else { throw Failure.unavailable("fixture install "+m.progress) }
    try await Task.sleep(for:.milliseconds(500))
    guard m.incoming?.url==pending, m.sessions.isEmpty else { throw Failure.unavailable("APK return after setup") }
    m.incoming=nil
    try await Task.sleep(for:.milliseconds(400))
    await service.perform(.remove(service.managed),m)
    guard m.engine==nil,service.copies.count==3,service.managed.isEmpty else { throw Failure.unavailable("fixture removal") }
    m.launch(APK(url:dir.appendingPathComponent("unavailable.apk"),size:1))
    guard m.sessions.isEmpty,m.page=="tools" else { throw Failure.unavailable("missing engine guard") }
    let flag=dir.appendingPathComponent("offline")
    try Data().write(to:flag)
    await m.install(SetupStep.missing(m.tools))
    guard m.interruptedStep=="ADB",!m.setupRunning,service.managed.count==1 else { throw Failure.unavailable("interrupted setup") }
    try fm.removeItem(at:flag)
    await m.install(SetupStep.missing(m.tools))
    guard m.interruptedStep==nil else { throw Failure.unavailable("retry") }
    print("PASS interrupted setup and retry")
    guard service.visibleCopies.isEmpty,service.managed.count==3,let pack=service.managed.first,let copy=service.copies.first else { throw Failure.unavailable("fixture second install") }
    await service.perform(.restore(copy),m)
    guard service.copies.count==3,service.managed.contains(pack) else { throw Failure.unavailable("conflict overwrote package") }
    await m.install([pack.step],replacing:pack)
    guard service.managed.count==3,service.copies.count==4 else { throw Failure.unavailable("fixture reinstall") }
    let sample=service.managed[0]
    service.ledger.forget(sample)
    await service.perform(.remove([sample]),m)
    guard service.managed.count==2,service.packages.count==3,service.copies.count==4 else { throw Failure.unavailable("external package changed") }
    try await preview()
    let moved=dir.deletingLastPathComponent().appendingPathComponent("pn-tmp-"+UUID().uuidString)
    try fm.moveItem(at:dir,to:moved)
    defer { try? fm.moveItem(at:moved,to:dir) }
    guard !m.validateEnvironment(),m.engine==nil else {throw Failure.unavailable("missing environment")}
    try await Task.sleep(for:.milliseconds(500))
    guard !fm.fileExists(atPath:dir.path),m.tools.pack==nil,m.tools.adb==nil,m.tools.aapt==nil,
          service.managed.isEmpty,m.engine==nil else {throw Failure.unavailable("stale environment")}
    try fm.moveItem(at:moved,to:dir)
    await m.check()
    guard m.engine != nil else {throw Failure.unavailable("restored environment")}
    print("PASS external move, no CLI bootstrap and restored environment")
    print("PASS mock install, remove, no launch while absent, install again, conflict, reinstall and missing receipt")
}
#endif
