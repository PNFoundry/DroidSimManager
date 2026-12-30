import SwiftUI
import Core

struct Component: Identifiable {
    let id: String
    let path: String?
    let version: String?
    var link: String?
    var reason: String?
}

@MainActor @Observable final class Model {
#if PN_HISTORY_TEST
    var testInstall=false
    var testConfirm=false
    var testCleanup:CleanupMode?
#endif
    let storage=StorageModel()
    var focusReview:UUID?
    var page: String? = "catalog"
    let agent = AgentAccess()
    var launchOptions: APK?
    var afterChooser:APK?
    var incoming:IncomingAPK?
    var awaitingTools:URL?
    var canContinueAPK:Bool { engine != nil && !checking && !setupRunning && !servicing && !closing && !storage.busy }

#if PN_HISTORY_TEST || PN_UI_TEST || PN_AGENT_TEST
    var instances = InstanceLibrary(defaults:UserDefaults(suiteName:"pn.test."+UUID().uuidString)!)
#else
    var instances = InstanceLibrary()
#endif
#if PN_HISTORY_TEST
    var testExpandHost = false
#endif
    var tools = Tools()
    var components: [Component] = []
    var engine: Engine?
    var profiles = ["phone"]
    var profile = "phone"
    var dark = false
    var bridgeSupported = false
    var checking = false
    var closing = false
    var notice: String?
    var folder = Settings().folder
    var files: [APK] = []
    var scanning = false
    var sessions: [Session] = []
    let history = History()
    let inspector = InspectorModel()
    func inspect(_ url:URL) {
        guard !servicing,!setupRunning else { return }
        page = "inspector"
        inspector.open(url)
    }
    var versions: String {
        components.filter { ["Android CLI","apksim"].contains($0.id) }
            .map { $0.id + " " + ($0.version ?? "unknown") }.joined(separator:", ")
    }
    var installing: Job?
    var progress = ""
#if PN_UI_TEST || PN_HISTORY_TEST || PN_AGENT_TEST
    let scanner = Core.Scanner()
#else
    let scanner = Core.Scanner(storage:FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask).first?
        .appendingPathComponent("dev.pn.droidsim.manager/catalog-v1.plist"))
#endif
    private var scanTask: Task<Void,Never>?
    private var pendingChecks=Set<String>()

    private var verifiedFiles:[String:String]?
    private func fingerprint()->[String:String] {
        let paths=[tools.cli,tools.pack,tools.adb,tools.aapt,tools.toolHome.map{$0+"/.android/bin/android-cli"}]
        var result=[String:String]()
        for case let path? in paths where FileManager.default.isExecutableFile(atPath:path) {
            result[path]=Maintenance.identity(path)
        }
        return result
    }
    private var availableHome:Bool {
        guard let root=maintenance.privateHome else {return true}
        return Maintenance.recognized(root) && FileManager.default.isExecutableFile(atPath:root+"/.android/bin/android-cli")
    }
    @discardableResult func validateEnvironment()->Bool {
        guard !closing,!checking,!servicing,!setupRunning else {return false}
        guard let verifiedFiles else {return engine != nil}
        guard tools.toolHome==maintenance.privateHome, availableHome, fingerprint()==verifiedFiles else {
            scanTask?.cancel();scanning=false
            engine=nil;bridgeSupported=false;components=[]
            tools.pack=nil;tools.adb=nil;tools.aapt=nil
            if !availableHome { tools.cli=nil }
            progress=tr("Tools changed. Checking components…","Файлы изменились. Проверяем компоненты…")
            maintenance.reload(self)
            Task { await check();progress="" }
            return false
        }
        return true
    }
    func check() async {
        guard !checking else { return }
        checking = true
        defer { verifiedFiles=fingerprint(); checking=false; maintenance.reload(self); refresh() }
        tools = Tools.scoped(maintenance.privateHome)
#if PN_HISTORY_TEST
        if let root=tools.toolHome { tools.cli=root+"/.android/bin/android-cli"; tools.brew=nil }
#endif
        engine = nil
        if let source=folder, files.isEmpty, !scanning,
           let warm=try? await scanner.scan(source,tool:tools.aapt,cachedOnly:true),
           source==folder, !scanning, files.isEmpty { files=warm }
        components = [Component(id:"macOS · ARM64",path:nil,version:ProcessInfo.processInfo.operatingSystemVersionString)]
        var failure: String?
        var version: String?
        var simVersion: String?
        if let home=tools.toolHome, !Maintenance.recognized(home,remember:true) || !FileManager.default.isExecutableFile(atPath:home+"/.android/bin/android-cli") {
            failure=tr("Manager environment missing or changed. Restore the original folder or switch to system tools.","Среда менеджера удалена или изменена. Верните исходную папку из Корзины или переключитесь на системную среду.")
            tools.cli=nil; tools.adb=nil; tools.aapt=nil
        } else if let cli = tools.cli {
            let api = Engine(cli,toolHome:tools.toolHome)
            do {
                version = Tools.version(try await api.cliVersion())
                if let version { tools.locatePack(version) }
                if tools.pack != nil {
                    simVersion = Tools.version(try await api.call(["version"]))
                    let names = try await api.profiles()
                    if !names.isEmpty { profiles = names }
                    if !profiles.contains(profile) { profile = profiles.first ?? "phone" }
                    if simVersion != nil { engine = api }
                }
            } catch { failure = error.localizedDescription }
        }
        bridgeSupported = Bridge.supported(cli:version,pack:simVersion)
        let docs = "https://developer.android.com/cli"
        components.append(Component(id:"Android CLI",path:tools.cli,version:version,link:docs,reason:version == nil ? failure : nil))
        components.append(Component(id:"apksim",path:tools.pack,version:simVersion,link:docs,reason:version == nil ? nil : failure))
        for (name,path,args,link) in [
            ("ADB",tools.adb,["version"],"https://developer.android.com/tools/releases/platform-tools"),
            ("aapt2",tools.aapt,["version"],"https://developer.android.com/tools/releases/build-tools"),
            ("Homebrew",tools.brew,["--version"],"https://brew.sh")
        ] {
            let raw = if let path { try? await Runner().run(Command(path,args,toolHome:name=="Homebrew" ? nil : tools.toolHome)) } else { nil as String? }
            let line = raw?.components(separatedBy:"\n").first { $0.hasPrefix("Version ") } ?? raw ?? ""
            components.append(Component(id:name,path:path,version:Tools.version(line),link:link,reason:raw == nil ? path : nil))
        }
        if let name=interruptedStep, !setupRunning, components.contains(where:{ $0.id==name && $0.version != nil }) {
            UserDefaults.standard.removeObject(forKey:pendingKey)
        }
        if engine == nil && page == "catalog" && folder != nil && incoming == nil { page = "tools" }
    }
    let maintenance=Maintenance()
    var servicing=false
    var canService:Bool {
        !storage.busy && !closing && !checking && !setupRunning && !servicing && !inspector.loading &&
        !agent.enabled && !agent.stopping && !agent.preparing &&
        !sessions.contains { $0.phase.active || $0.resetting }
    }
    func pauseCatalog() async {
        pendingChecks.removeAll()
        scanTask?.cancel()
        await scanTask?.value
        scanning=false
    }
    func retireSessions() {
        for s in sessions { s.closing=true }
        storage.clearEnvironment()
        sessions.removeAll()
        page="tools"
    }
    var serviceBlocked:String {
        let names=sessions.filter{$0.phase.active || $0.resetting}.map{$0.apk.name}
        if !names.isEmpty { return tr("Stop active sessions · ","Остановите сеансы · ")+names.joined(separator:", ") }
        if agent.enabled || agent.stopping || agent.preparing { return tr("Revoke MCP access first.","Сначала отзовите доступ MCP.") }
        if inspector.loading {return tr("Wait for APK inspection.","Дождитесь окончания анализа APK.")}
        return tr("Stop sessions and MCP and wait for file operations and checks to finish.",
           "Завершите сеансы и MCP, дождитесь окончания операций с файлами и проверок.")
    }
    private var pendingKey:String { "pn.incomplete."+(tools.toolHome ?? tools.sdkRoot) }
    var interruptedStep:String? { UserDefaults.standard.string(forKey:pendingKey) }
    func diskSpace(_ tools:Tools) -> Int64? {
        var target=URL(fileURLWithPath:tools.sdkRoot)
        while target.path != "/" && !FileManager.default.fileExists(atPath:target.path) { target.deleteLastPathComponent() }
        return try? target.resourceValues(forKeys:[.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
    }
    var setupRunning=false
    private var cancelledSetup=false
    func cancelSetup() {
        cancelledSetup=true
        installing?.stop()
    }
    func install(_ plan:[SetupStep],replacing:LocalPackage?=nil) async {
        guard canService else { if !setupRunning { progress=serviceBlocked }; return }
        guard !plan.isEmpty else { progress=tr("No steps selected. Recheck components.","Нет шагов для установки. Повторите проверку."); return }
        setupRunning=true
        cancelledSetup=false
        progress=tr("Preparing installation…","Подготовка установки…")
        await pauseCatalog()
        defer { setupRunning=false; maintenance.reload(self); refresh() }
        do {
            if let replacing {
                guard plan == [replacing.step], tools.cli != nil, !closing, !cancelledSetup,
                      maintenance.store.installed(tools).contains(replacing),
                      replacing.step != .build || replacing.version=="36.1.0" else { throw PackageFailure.changed }
                try maintenance.moveOut([replacing])
                retireSessions()
                await check()
            }
            for (index,step) in plan.enumerated() {
                guard !closing,!cancelledSetup else { throw CancellationError() }
                guard replacing != nil || SetupStep.missing(tools).contains(step) else { continue }
                let prefix="\(index+1)/\(plan.count) · "+step.id+" · "
                progress=prefix+tr("Checking…","Проверка…")
                if let bytes=diskSpace(tools),bytes<50_000_000 { throw Failure.unavailable(tr("Disk space","Место на диске")) }
                try maintenance.validateInstall(step,tools:tools,version:components.first { $0.id=="Android CLI" }?.version)
                let target=try maintenance.store.installationTarget(step,tools:tools,cliVersion:components.first { $0.id=="Android CLI" }?.version)
                let commands=step.commands(tools)
                guard !commands.isEmpty else { throw Failure.unavailable(step.id) }
                if step == .adb || step == .build {
                    try FileManager.default.createDirectory(atPath:tools.sdkRoot,withIntermediateDirectories:true)
                }
                UserDefaults.standard.set(step.id,forKey:pendingKey)
                for cmd in commands {
                    guard !closing,!cancelledSetup else { throw CancellationError() }
                    let j=try await Runner().start(cmd)
                    installing=j
                    let deadline=ContinuousClock.now.advanced(by:.seconds(1800))
                    while !j.finished {
                        if ContinuousClock.now>=deadline { j.stop(); throw Failure.timeout(step.id) }
                        if closing || cancelledSetup { j.stop(); throw CancellationError() }
                        progress=prefix+cmd.display+"\n"+String(j.output.text.suffix(800))
                        try await Task.sleep(for:.milliseconds(250))
                    }
                    guard !cancelledSetup else { throw CancellationError() }
                    guard j.code==0 else { throw Failure.exit(j.code ?? -1,j.output.text) }
                    installing=nil
                }
                guard !closing else { return }
                await check()
                guard components.contains(where: { $0.id==step.id && $0.version != nil }),
                      replacing == nil || maintenance.store.installed(tools).contains(where: { $0.original==replacing?.original }) else {
                    throw Failure.unavailable(step.id)
                }
                maintenance.recordInstall(step,target:target,tools:tools)
                UserDefaults.standard.removeObject(forKey:pendingKey)
            }
            guard plan.allSatisfy({ step in components.contains { $0.id==step.id && $0.version != nil } }) else {
                throw Failure.unavailable(tr("Component verification","Проверка компонентов"))
            }
            progress=tr("Installation verified","Установка проверена")
        } catch {
            installing=nil
            progress=cancelledSetup ? tr("Cancelled","Отменено") : (error is PackageFailure ? tr("Package path occupied or changed. Existing files are protected.","Путь занят или пакет изменён. Существующие файлы защищены.") : error.localizedDescription)+"\n"+tr("Check the component guide. If prompted for terms, review them in Terminal.","Откройте инструкцию компонента. Если запрошено принятие условий, ознакомьтесь с ними в Терминале.")
            if replacing != nil {
                progress+="\n"+tr("Check Removed components for the backup. Restore only into an empty location.",
                                   "Проверьте резервную копию в «Удалённых компонентах». Для восстановления исходный путь должен быть свободен.")
            }
            if !closing { await check() }
        }
    }
    func choose() {
        let picker = NSOpenPanel()
        picker.canChooseDirectories = true
        picker.canChooseFiles = false
        picker.begin { [weak self] result in
            if result == .OK, let url = picker.url { self?.select(url) }
        }
    }
    func select(_ url: URL) {
        Settings().folder = url
        folder = url
        files = []
        refresh()
    }
    func refresh(_ force: Bool = true, changedInstance:String?=nil, rebuild:Bool=false) {
        guard !closing,!servicing,!setupRunning, let folder, force || !scanning else { return }
        if engine != nil && !validateEnvironment() { return }
        if let changedInstance {
            if scanning { pendingChecks.insert(changedInstance); return }
        } else if force { pendingChecks.removeAll() }
        scanTask?.cancel()
        scanning = true
        scanTask = Task {
            defer {
                if !Task.isCancelled {
                    scanning=false
                    if let id=pendingChecks.popFirst() { refresh(changedInstance:id) }
                }
            }
            do {
                let result = try await scanner.scan(folder,tool:tools.aapt,engine:engine,force:rebuild,
                    checkInstalled:force && changedInstance==nil,changedInstance:changedInstance) { @MainActor partial in
                    guard !Task.isCancelled, self.folder==folder else { return }
                    self.files=partial
                }
                if !Task.isCancelled { files = result }
            } catch {
                if !Task.isCancelled {
                    files = []
                    if force { notice = error.localizedDescription }
                }
            }
        }
    }
    func add(_ urls: [URL]) {
        guard let folder else { notice = tr("Choose a folder first","Сначала выберите папку"); return }
        Task {
            do { try await scanner.copy(urls,into:folder) }
            catch { notice = error.localizedDescription }
            refresh()
        }
    }
    var instanceNames:[String:String] {
        var names:[String:String]=[:]
        for var apk in files {
            for entry in instances.list(apk) {
                apk.named=entry
                names[apk.instance]=entry.name
            }
        }
        for session in sessions {
            if let named=session.apk.named { names[session.id]=named.name }
        }
        return names
    }
    func session(_ file: APK) -> Session? {
        sessions.first { $0.apk.id == file.id && $0.phase.active } ?? sessions.first { $0.apk.id == file.id }
    }
    func launch(_ file: APK, mode: LaunchMode = .standard, activity: String? = nil, host: HostOptions? = nil, profileOverride: String? = nil) {
        guard !storage.busy,!servicing,!setupRunning,!checking else { return }
        guard validateEnvironment() else {page="tools";return}
        guard file.hasActivities != false else {
            notice = tr("This APK declares no Activity. Choose a build with a launchable screen.",
                        "В APK нет Activity. Выберите сборку с экраном для запуска.")
            return
        }
        if file.named==nil && !file.separateData && host==nil && UserDefaults.standard.object(forKey:"pn.main."+file.separateID) != nil && !UserDefaults.standard.bool(forKey:"pn.main."+file.separateID) {
            var isolated=file
            isolated.separateData=true
            launch(isolated,mode:mode,activity:activity,profileOverride:profileOverride)
            return
        }
        if let s = sessions.first(where:{ $0.id == file.instance }), s.phase.active || s.resetting {
            if s.apk.id != file.id {
                notice = tr("Another build is using this instance. Stop it or choose separate data in launch options.",
                            "Другая сборка занимает экземпляр. Остановите её или выберите отдельные данные в параметрах запуска.")
            } else { page = s.id }
            return
        }
        guard let engine else { page = "tools"; return }
        guard FileManager.default.isReadableFile(atPath:file.id),
              (try? file.url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey])).map({ $0.isRegularFile == true && $0.isSymbolicLink == false }) == true
        else { notice = tr("APK unavailable","APK недоступен") + " · " + file.id; refresh(); return }
        let selectedProfile = profileOverride ?? file.named?.profile ?? profile
        if let named = file.named {
            guard profiles.contains(selectedProfile), named.profile == selectedProfile,
                  instances.save(named,for:file) else {
                notice = tr("Cannot save this instance. Check its name and profile.",
                            "Не удалось сохранить экземпляр. Проверьте имя и профиль.")
                return
            }
        }
        let s = Session(file,engine,selectedProfile,bridgeSupported ? tools.adb : nil,mode,activity,history,versions)
        s.validateStart = { [weak self] in
            guard let self, self.validateEnvironment(), self.engine != nil,
                  self.tools.toolHome==engine.toolHome else { self?.page="tools";return false }
            return true
        }
        s.host = host ?? HostOptions.load(file.instance)
        s.host.save(file.instance)
        storage.register(s)
        s.currentTheme = { [weak self] in self?.dark ?? false }
        sessions.removeAll { $0.id == s.id }
        sessions.insert(s,at:0)
        page = s.id
        s.changed = { [weak self] in self?.refresh(changedInstance:file.primary.instance) }
        s.start()
    }
    func retry(_ session:Session) {
        guard !checking, !session.phase.active, !session.resetting, !closing,
              let mode = session.issue?.retryMode(current:session.mode) else { return }
        var host = session.host
        host.notify = false
        var file = session.apk
        file.named?.mode = mode
        launch(file, mode:mode, activity:session.activity, host:host, profileOverride:session.profile)
    }

    func shutdown() async {
        await storage.finish()
        await agent.close()
        inspector.cancel()
        scanTask?.cancel()
        if let job=installing {
            cancelSetup()
            for _ in 0..<45 where job.running { try? await Task.sleep(for:.milliseconds(50)) }
        }
        for s in sessions { s.closing = true; s.requestStop() }
        for s in sessions { await s.waitForStop() }
#if PN_UI_TEST
        if sessions.allSatisfy({ !$0.phase.active }) {
            try? "PASS shutdown".write(toFile:".build/shutdown.txt",atomically:true,encoding:.utf8)
        }
#endif
    }
}

@MainActor @Observable final class Session: Identifiable {
    nonisolated let id: String
    let apk: APK
    let engine: Engine
    let profile: String
    let adb: String?
    var changed: (() -> Void)?
    var lastStart = Date.distantPast
    var phase = Phase.stopped
    var error: String?
    var resetting = false
    var closing = false
    var log = LogBuffer()
    var logging = false
    var diagnostic = ""
    var endpoint: Bridge?
    var connecting = false
    var console = ""
    var adbLine=""
    var commands=CommandHistory()
    var tab = 0
    let mode: LaunchMode
    let activity: String?
    var issue: LaunchIssue?
    var attempt: Attempt?
    var fingerprint:String?
    var completed: ((Attempt)->Void)?
    private var activeTrace:LaunchTrace?
    var launchOutput:String {
        if let app,let activeTrace { return activeTrace.report(tail:app.output.read()) }
        return diagnostic
    }
    let history: History
    let versions: String
    private var userStop = false
    var instanceLabel:String {
        let name=apk.named?.name ?? (apk.separateData ? apk.url.lastPathComponent : tr("Main","Основной"))
        return name + " · " + profile
    }
    var displayMessage:String?
    var displaySize:DisplaySize?
    var lastProbe:ProbeState?
    var probing=false
    private var probeTask:Task<Void,Never>?
    private var forcedStop=false
    // Automatic checks use only ping. A view query requires a user action or an approved MCP test.
    func checkControl(automatic:Bool=false) {
        guard phase == .running,!probing else {return}
        probeTask?.cancel()
        probeTask=Task {
            if automatic {try? await Task.sleep(for:.seconds(3))}
            guard !Task.isCancelled,phase == .running,!closing else {return}
            probing=true
            defer {probing=false}
            if automatic {
                for pass in 0..<2 {
                    do {
                        let reply=try await engine.call(["ctl",id,"ping"],timeout:3)
                        if !Task.isCancelled,phase == .running {lastProbe=reply=="pong" ? .pong:.unavailable}
                        return
                    } catch Failure.timeout {
                        guard !Task.isCancelled,phase == .running else {return}
                        if pass==1 {lastProbe = .timeout}
                    } catch {
                        if !Task.isCancelled,phase == .running {lastProbe = .unavailable}
                        return
                    }
                }
            } else { _=await probeWindows() }
        }
    }
    func probeWindows() async -> (state:String,windows:Int) {
        var state=ProbeState.unavailable,windows=0
        for pass in 0..<2 {
            guard !Task.isCancelled,phase == .running,!closing else {return ("exited",0)}
            do {
                let bytes=try await Runner().bytes(engine.command(["ctl",id,"dump-views"]),timeout:3,limit:524288)
                guard let root=try JSONSerialization.jsonObject(with:bytes) as? [String:Any],
                      let list=root["windows"] as? [[String:Any]] else {throw Failure.invalidCommand}
                windows=list.count
                state=windows>0 ? .window:.empty
                if windows>0 {break}
            } catch ArchiveError.limit {state = .sizeLimit;break}
              catch Failure.timeout {state = .timeout}
              catch {state = .unavailable}
            if pass==0 {try? await Task.sleep(for:.milliseconds(350))}
        }
        guard !Task.isCancelled,phase == .running,!closing else {return ("exited",0)}
        lastProbe=state
        return (state.rawValue,windows)
    }
    func forceStop() {
        guard phase.active,let app,app.running else {return}
        userStop=true
        forcedStop=true
        phase = .stopping
        cancelTransfer()
        stopping?.cancel()
        probeTask?.cancel()
        displayTask?.cancel()
        app.stop()
    }
    var readingDisplay = false
    private var displayTask:Task<Void,Never>?
    func updateDisplay(_ width:DisplayWidth? = nil) {
        guard profile == "foldable", phase == .running, !readingDisplay else { return }
        displayMessage=nil
        readingDisplay=true
        displayTask=Task {
            defer { readingDisplay=false }
            do {
                let size=try await engine.display(id,resizingTo:width)
                if !Task.isCancelled && phase == .running { displaySize=size }
            } catch {
                if !Task.isCancelled && phase == .running {
                    if case Failure.timeout = error {
                        displayMessage=tr("Display request timed out. Retry or stop this instance.",
                                          "Экран не ответил вовремя. Повторите запрос или остановите экземпляр.")
                    } else {
                        displayMessage=tr("Display command unavailable. Retry or check the engine version.",
                                          "Команда экрана недоступна. Повторите запрос или проверьте версию движка.")
                    }
                }
            }
        }
    }
    var status: String {
        if issue == .unresponsive,attempt?.reachedContent == true {return ReviewStatus.hung.label}
        if issue == .shutdownTimeout { return tr("Shutdown timeout","Таймаут закрытия") }
        if issue == .nativeCrash { return tr("Native crash","Нативный сбой") }
        if issue == .jnaDarwin { return tr("JNA load failure","Ошибка загрузки JNA") }
        return phase.title
    }
    var host = HostOptions()
    var mediaMessage=""
    var transferring=false
    var transferTask:Task<Void,Never>?
    var transferID=UUID()
    var mediaRevision=UUID()
    var copyProgress:CopyProgress?
    var mediaFailures=[String:HostError]()

    var currentTheme: (() -> Bool)?
    var command: Command { engine.launch(apk,profile:profile,mode:mode,activity:activity,host:host) }
    private var appearanceTask: Task<Void,Never>?
    func updateTheme() {
        guard phase == .running, host.syncAppearance, let dark=currentTheme?() else { return }
        appearanceTask?.cancel()
        appearanceTask = Task {
            do { try await engine.appearance(id,dark:dark) }
            catch { if !Task.isCancelled && phase == .running { self.error = error.localizedDescription } }
        }
    }
    var processID:pid_t? { app?.running == true ? app?.pid : nil }
    private var app: Job?
    private var stream: Job?
    private var server: Job?
    private var stopping: Task<Void,Never>?
    private var worker: Task<Void,Never>?
    private var logTask: Task<Void,Never>?
    private var adbTask: Task<Void,Never>?

    init(_ apk: APK, _ engine: Engine, _ profile: String, _ adb: String?, _ mode: LaunchMode, _ activity: String?, _ history: History, _ versions: String) {
        self.history = history
        self.versions = versions
        self.mode = mode
        self.activity = activity
        self.apk = apk
        self.id = apk.instance
        self.engine = engine
        self.profile = profile
        self.adb = adb
    }
    var validateStart:()->Bool = { true }
    func start() {
        guard !closing, !phase.active, !resetting, validateStart() else { return }
        displaySize=nil
        displayMessage=nil
        forcedStop=false
        lastProbe=nil
        lastStart = Date()
        phase = .starting
        issue = nil
        attempt = nil
        userStop = false
        diagnostic = ""
        error = nil
        console = "";adbLine="";commands=CommandHistory()
        tab = 0
        log = LogBuffer()
        let launchSettings = host
        worker = Task {
            let date = Date()
            let clock = ContinuousClock.now
            var readyMS: Int?
            var timeout = false
            var stage = "file check"
            func elapsed() -> Int {
                let d = clock.duration(to:.now).components
                return Int(d.seconds * 1000 + d.attoseconds / 1_000_000_000_000_000)
            }
            do {
                let info = try URL(fileURLWithPath:apk.id).resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey,.contentModificationDateKey])
                guard info.isRegularFile == true, info.isSymbolicLink == false, info.fileSize == apk.size,
                      apk.modified == nil || info.contentModificationDate == apk.modified,
                      FileManager.default.isReadableFile(atPath:apk.id) else {
                    throw Failure.unavailable(tr("APK changed. Refresh the catalog.","Файл изменён. Обновите каталог."))
                }
                mediaMessage=""
                try Task.checkCancellation()
                stage = "instance check"
                if (try? await engine.call(["ctl",id,"ping"],timeout:5)) == "pong" {
                    throw Failure.unavailable(tr("Instance already in use","Экземпляр уже занят"))
                }
                try Task.checkCancellation()
                stage = "process start"
                let trace = LaunchTrace(origin:clock)
                activeTrace=trace
                let j = try await Runner().start(command,trace:trace)
                if Task.isCancelled { j.stop(); throw CancellationError() }
                app = j
                stage = "engine startup"
                let deadline = ContinuousClock.now.advanced(by:.seconds(mode == .standard ? 90 : 150))
                while !j.finished {
                    if !j.running {
                        // An orphaned descendant may still hold the CLI pipe open.
                        for _ in 0..<10 where !j.finished { try await Task.sleep(for:.milliseconds(50)) }
                        break
                    }
                    if phase == .starting {
                        if let marker = trace.readyMS {
                            readyMS = marker
                            stage = "running"
                            phase = .running

                            if completed==nil {checkControl(automatic:true)}
                            updateTheme()
                            changed?()
                        } else if ContinuousClock.now > deadline {
                            timeout = true
                            j.stop()
                            error = tr("Startup timeout","Время запуска истекло")
                            phase = .stopping
                        }
                    }
                    if let stream {
                        let bytes = stream.output.read(clear:true)
                        if !bytes.isEmpty { log.add(bytes) }
                        if stream.finished { self.stream = nil; logging = false }
                    }
                    if let server, !server.running && !connecting {
                        endpoint = nil
                        self.server = nil
                        console += "\nADB · " + String(server.output.text.suffix(300))
                    }
                    try await Task.sleep(for:.milliseconds(200))
                }
                let code = j.code ?? -1
                let duration = elapsed()
                trace.ingest(Data([10]))
                if let marker=trace.readyMS { readyMS=marker; stage="running" }
                activeTrace=nil
                let sawReady = trace.isReady
                let report = trace.report(tail:j.output.read())
                let outcome: Outcome = timeout ? .timedOut : userStop ? .stopped : code != 0 ? .failed : sawReady ? .ended : .noReadyMarker
                diagnostic = report
                app = nil
                phase = .stopping
                await closeTools()
                let runRoot=engine.runRoot
                let analysis = await Task.detached(priority:.utility) { [id] in
                    let crash = outcome.needsReview ? CrashReport.read(instance:id,since:date,output:report,root:runRoot) : nil
                    let all = report + "\n" + (crash ?? "")
                    return (Evidence(all), crash != nil, outcome.classify(all,code:code))
                }.value
                issue = analysis.2
                let record = Attempt(apk:apk,mode:mode,profile:profile,activity:activity,tools:versions,
                    date:date,outcome:outcome,code:code,readyMS:readyMS,durationMS:duration,
                    issue:issue,evidence:analysis.0,crash:analysis.1,stage:stage,host:launchSettings,agent:completed != nil,fingerprint:fingerprint,probe:lastProbe,forcedStop:forcedStop)
                attempt = record
                completed?(record)
                await history.add(record)
                host.notify = false
                phase = userStop ? .stopped : timeout ? .failed(124) : Phase.ended(code)
                if record.needsReview { tab = 2 }
                changed?()
            } catch {
                let cancelled = Task.isCancelled || userStop
                if !cancelled {
                    switch stage {
                    case "file check": issue = .fileChanged
                    case "instance check": issue = .instanceBusy
                    default: issue = .unavailable
                    }
                    diagnostic = error.localizedDescription
                }
                let record = Attempt(apk:apk,mode:mode,profile:profile,activity:activity,tools:versions,
                    date:date,outcome:cancelled ? .stopped : .notStarted,code:nil,readyMS:nil,durationMS:elapsed(),
                    issue:issue,evidence:Evidence(""),crash:false,stage:stage,host:launchSettings,agent:completed != nil,fingerprint:fingerprint,probe:lastProbe,forcedStop:forcedStop)
                attempt = record
                completed?(record)
                await history.add(record)
                host.notify = false
                phase = cancelled ? .stopped : .failed(-1)
                if !cancelled { tab = 2 }
            }
        }
    }
    func requestStop() {
        guard phase.active, phase != .stopping else { return }
        if let app, !app.running { return }
        cancelTransfer()
        userStop = true
        phase = .stopping
        guard let app else { worker?.cancel(); return }
        stopping = Task {
            _ = try? await engine.call(["ctl",id,"quit"],timeout:4)
            for _ in 0..<12 where app.running { try? await Task.sleep(for:.milliseconds(100)) }
            if !Task.isCancelled,app.running,self.app === app { forceStop() }
        }
    }
    func waitForStop() async {
        await stopping?.value
        await worker?.value
    }
    func restart() {
        guard !resetting else { return }
        requestStop()
        Task { await waitForStop(); start() }
    }
    func closeTools() async {
        probeTask?.cancel()
        await probeTask?.value
        transferTask?.cancel()
        await transferTask?.value
        transferTask=nil
        displayTask?.cancel()
        await displayTask?.value
        appearanceTask?.cancel()
        await appearanceTask?.value
        logTask?.cancel()
        adbTask?.cancel()
        if let stream {
            stream.stop()
            let pending=stream.output.read(clear:true)
            if !pending.isEmpty { log.add(pending) }
        }
        stream = nil
        logging = false
        if let server, let endpoint { await endpoint.disconnect(server) }
        server?.stop()
        server = nil
        endpoint = nil
        await adbTask?.value
        await logTask?.value
    }
    func openLogs() {
        tab = 0
        guard phase == .running, !logging else { return }
        logging = true
        logTask = Task {
            do {
                let job = try await Runner().start(engine.log(id))
                guard phase == .running else { job.stop(); return }
                stream = job
            } catch { logging = false; if !Task.isCancelled { self.error = error.localizedDescription } }
        }
    }
    func openADB() {
        tab = 1
        guard phase == .running, endpoint == nil, !connecting, let adb else { return }
        connecting = true
        adbTask = Task {
            defer { connecting = false }
            do {
                let b = Bridge(adb:adb,port:try Bridge.freePort())
                let job = try await Runner().start(engine.bridge(id,b.port))
                server = job
                for _ in 0..<60 {
                    if job.output.text.contains("DROIDSIM-ADBD listening") || !job.running { break }
                    try await Task.sleep(for:.milliseconds(200))
                }
                try await b.connect(job)
                try Task.checkCancellation()
                endpoint = b
                console = b.serial + "\n$ getprop ro.droidsim\n1\n"
            } catch {
                server?.stop()
                server = nil
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }
    func send(_ line: String) {
        guard let endpoint, let server, !connecting, phase == .running, !line.trimmingCharacters(in:.whitespaces).isEmpty else { return }
        do { _ = try endpoint.shell(line) }
        catch {
            self.error=tr("Command blocked. Use one of the listed commands without adb shell or pipes.",
                          "Команда заблокирована. Введите одну из указанных команд без adb shell и конвейеров.")
            return
        }
        commands.append(line)
        connecting=true
        adbTask = Task {
            defer { connecting = false }
            let result:String
            do {
                let reply = try await endpoint.send(line,server)
                guard !Task.isCancelled else {return}
                if reply.lowercased().hasPrefix("unknown command") || reply.lowercased().hasPrefix("unsupported command") {
                    result=tr("Unsupported command","Команда не поддерживается")+" · "+reply
                } else if reply.lowercased().hasPrefix("error:") {
                    result=reply
                } else {
                    result=reply.isEmpty ? tr("Completed without output","Выполнено без вывода"):reply
                    if adbLine==line { adbLine="" }
                }
            } catch Failure.timeout(_) {
                result=tr("ADB timed out","Превышено время ожидания ADB")
            } catch { result=error.localizedDescription }
            if !Task.isCancelled { console=String((console+"\n$ "+line+"\n"+result+"\n").suffix(64000)) }
        }
    }
    func action(_ args: [String], reset: Bool = false) {
        if reset { guard !phase.active && !resetting else { return }; resetting = true }
        Task {
            defer { if reset { resetting = false; changed?() } }
            do {
                let text = try await engine.call(args)
                if reset { issue = nil; attempt = nil; phase = .stopped; log = LogBuffer(); diagnostic = text; tab = 2; console = "" }
                if args.first == "path" {
                    let directory = try GuestFiles(id,root:engine.runRoot).dataDirectory(reportedPath:text)
                    _ = NSWorkspace.shared.selectFile(nil,inFileViewerRootedAtPath:directory.path)
                }
            } catch { self.error = error.localizedDescription }
        }
    }
}
