#if PN_HISTORY_TEST
import AppKit
import Core

@MainActor func mockInstallation(_ m:Model) async throws {
    let dir=URL(fileURLWithPath:"/private/tmp/pn-install-"+UUID().uuidString,isDirectory:true)
    let fm=FileManager.default
    try fm.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
    defer { try? fm.removeItem(at:dir) }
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
    service.useFixture(dir.path)
    await m.check()
    guard m.engine == nil,SetupStep.missing(m.tools)==[.pack,.adb,.build] else { throw Failure.unavailable("initial inventory") }
    m.page="tools"
    try await Task.sleep(for:.milliseconds(350))
    m.testInstall.toggle()
    try await Task.sleep(for:.milliseconds(700))
    guard NSApp.windows.contains(where:{$0.attachedSheet != nil}) else { throw Failure.unavailable("installer sheet") }
    m.testConfirm.toggle()
    for _ in 0..<100 {
        try await Task.sleep(for:.milliseconds(150))
        if !m.setupRunning && service.managed.count==3 { break }
    }
    guard m.engine != nil,service.managed.count==3 else { throw Failure.unavailable("fixture install "+m.progress) }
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
    print("PASS mock install, remove, no launch while absent, install again, conflict, reinstall and missing receipt")
}
#endif
