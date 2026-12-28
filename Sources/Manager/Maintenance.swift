import SwiftUI
import Core
import Darwin

enum ServiceAction:Identifiable {
    case environment, remove([LocalPackage]), reinstall(LocalPackage), restore(LocalPackage), trash(LocalPackage)
    case cache, history, settings, versions(Command), leftovers
    var id:String { title }
    var title:String {
        switch self {
        case .environment: return tr("Switch environment","Сменить среду")
        case .remove: return tr("Remove components","Удалить компоненты")
        case .reinstall: return tr("Reinstall","Переустановить")
        case .restore: return tr("Restore","Восстановить")
        case .trash: return tr("Move backup to Trash","Переместить копию в Корзину")
        case .cache: return tr("Clear catalog cache","Очистить кеш каталога")
        case .history: return tr("Clear launch history","Очистить историю запусков")
        case .settings: return tr("Reset interface settings","Сбросить настройки интерфейса")
        case .versions: return tr("Check available versions","Проверить доступные версии")
        case .leftovers: return tr("Find test data","Найти данные тестов")
        }
    }
    var destructive:Bool {
        switch self { case .remove,.trash,.reinstall,.history,.settings: return true; default: return false }
    }
    var targets:[LocalPackage] {
        switch self {
        case .remove(let items): return items
        case .restore(let p),.trash(let p),.reinstall(let p): return [p]
        default: return []
        }
    }
}

@MainActor @Observable final class Maintenance {
    private static let key="pn.privateTools.v1"
    private static let activeKey="pn.usePrivateTools.v1"
    static var activeHome:String? {
#if PN_UI_TEST || PN_HISTORY_TEST || PN_AGENT_TEST
        nil
#else
        UserDefaults.standard.bool(forKey:activeKey) ? savedHome:nil
#endif
    }
    static var savedHome:String? {
        guard let suffix=UserDefaults.standard.string(forKey:key),
              suffix.range(of:#"^[a-f0-9]{12}$"#,options:.regularExpression) != nil else { return nil }
        return NSHomeDirectory()+"/.pn-droidsim-"+suffix
    }
    private let newSuffix=String(UUID().uuidString.replacingOccurrences(of:"-",with:"").lowercased().prefix(12))
    var plannedHome:String { Self.savedHome ?? NSHomeDirectory()+"/.pn-droidsim-"+newSuffix }
    private(set) var privateHome=Maintenance.activeHome
    var store:PackageStore { privateHome.map { PackageStore(home:URL(fileURLWithPath:$0,isDirectory:true)) } ?? PackageStore() }
#if PN_HISTORY_TEST
    let ledger=PackageLedger(UserDefaults(suiteName:"pn.maintenance-test."+UUID().uuidString)!)
    func useFixture(_ root:String) { privateHome=root }
#else
    let ledger=PackageLedger()
#endif
    private(set) var locations=[String:[String]]()
    private(set) var packages:[LocalPackage]=[]
    private(set) var copies:[LocalPackage]=[]
    private(set) var sizes:[String:Int64]=[:]
    private(set) var residuals:[URL]=[]
    private var measurement:Task<[String:Int64],Never>?
    private var revision=UUID()
    var visibleCopies:[LocalPackage] { copies.filter { copy in !packages.contains { $0.matches(copy) } } }
    var managed:[LocalPackage] { packages.filter { owns($0) } }
    func owns(_ package:LocalPackage) -> Bool { privateHome != nil && ledger.owns(package) }
    func reload(_ m:Model) {
        locations=m.tools.locations()
        packages=store.installed(m.tools)
        copies=privateHome == nil ? [] : store.backups().filter { ledger.owns($0) }
        sizes=[:]
        measurement?.cancel()
        let current=UUID()
        revision=current
        let rows=packages+copies,source=store
        let task=Task.detached(priority:.utility) { () -> [String:Int64] in
            var result=[String:Int64]()
            for item in rows where !Task.isCancelled { result[item.id]=source.usage(item) }
            return result
        }
        measurement=task
        Task { let values=await task.value; if current==revision { sizes=values } }
    }
    func validateInstall(_ step:SetupStep,tools:Tools,version:String?) throws {
        guard tools.toolHome==privateHome else { throw PackageFailure.unsafe }
        if let root=privateHome {
            guard step != .cli,Self.valid(root) else { throw PackageFailure.unsafe }
            try store.requireAbsent(step,cliVersion:version)
        } else if step == .cli {
            guard Tools().cli==nil else { throw PackageFailure.occupied }
        } else if step == .pack {
            try store.requireAbsent(step,cliVersion:version)
        } else {
            // A partial SDK can be valuable even when its executable is missing.
            let folder=tools.sdkRoot+(step == .adb ? "/platform-tools":"/build-tools/36.1.0")
            var info=stat()
            guard folder.hasPrefix("/"),lstat(folder,&info) != 0,errno==ENOENT else { throw PackageFailure.occupied }
        }
    }
    func recordInstall(_ step:SetupStep,tools:Tools) {
        guard privateHome != nil,tools.toolHome==privateHome,
              let item=store.installed(tools).first(where:{ $0.step==step }) else { return }
        ledger.record(item)
    }
    func moveOut(_ items:[LocalPackage]) throws {
        guard privateHome != nil,items.allSatisfy({ managed.contains($0) }) else { throw PackageFailure.unsafe }
        try store.removeOwned(items,ledger:ledger)
    }
    private func switchHome(_ m:Model) async throws {
        if privateHome != nil {
            UserDefaults.standard.set(false,forKey:Self.activeKey)
            privateHome=nil
        } else {
            guard let cli=m.tools.cli else { throw Failure.unavailable("Android CLI") }
            let root:String
            if let existing=Self.savedHome,FileManager.default.fileExists(atPath:existing) { root=existing }
            else {
                let key=newSuffix
                root=NSHomeDirectory()+"/.pn-droidsim-"+key
                guard mkdir(root,0o700)==0 else { throw PackageFailure.unsafe }
                UserDefaults.standard.set(key,forKey:Self.key)
            }
            guard Self.valid(root) else { throw PackageFailure.unsafe }
            m.progress=tr("Preparing the private CLI environment…","Подготовка отдельной среды CLI…")
            let version=try await Runner().run(Command(cli,["--no-metrics","--version"],toolHome:root),timeout:300)
            guard Tools.version(version) != nil,FileManager.default.isExecutableFile(atPath:root+"/.android/bin/android-cli"),
                  !m.closing else { throw Failure.unavailable("Android CLI · "+root) }
            UserDefaults.standard.set(true,forKey:Self.activeKey)
            privateHome=root
        }
        residuals=[]
        m.retireSessions()
        m.inspector.cancel()
        m.files=[]
    }
    static func valid(_ root:String) -> Bool {
        var info=stat()
        guard lstat(root,&info)==0,info.st_mode & S_IFMT == S_IFDIR,
              info.st_uid==getuid(),info.st_mode & 0o077 == 0 else { return false }
        for path in [".android",".android/bin",".android/cli",".android/cli/packs","Library","Library/Android","Library/Android/sdk",".apksim"] {
            if lstat(root+"/"+path,&info)==0 {
                guard info.st_mode & S_IFMT == S_IFDIR,info.st_uid==getuid() else { return false }
            } else if errno != ENOENT { return false }
        }
        return true
    }
    func perform(_ action:ServiceAction,_ m:Model) async {
        guard m.canService else { m.progress=m.serviceBlocked; return }
        if case .reinstall(let item)=action {
            await m.install([item.step],replacing:item)
            return
        }
        m.servicing=true
        defer { m.servicing=false }
        m.progress=""
        await m.pauseCatalog()
        guard !m.closing else { return }
        var recheck=false
        do {
            switch action {
            case .environment:
                try await switchHome(m)
                recheck=true
            case .remove(let items):
                recheck=true
                try moveOut(items)
                m.retireSessions()
            case .restore(let item):
                guard copies.contains(item),owns(item) else { throw PackageFailure.unsafe }
                try store.restore(item)
                m.retireSessions()
                recheck=true
            case .trash(let item):
                guard copies.contains(item),owns(item) else { throw PackageFailure.unsafe }
                try store.trashBackup(item)
                ledger.forget(item)
            case .cache:
                try await m.scanner.clearCache()
                m.progress=tr("Cleared. The next scan rebuilds the cache.","Кеш удалён. Следующее сканирование создаст его заново.")
            case .history:
                await m.history.clear()
                residuals=[]
                if let error=m.history.message { m.progress=error; return }
            case .settings:
                for key in ["pn.interfaceTheme","pn.resourceSeconds","catalogRefreshSeconds","catalogSort","catalogReverse","catalogPinActive"] {
                    UserDefaults.standard.removeObject(forKey:key)
                }
                InterfaceLanguage.shared.choice="system"
                m.profile="phone"
            case .versions(let command):
                m.progress=tr("Querying package repository…","Запрос к репозиторию…")
                let output=try await Runner().run(command,timeout:60)
                m.progress=output.isEmpty ? tr("No version data returned.","Нет данных о версиях.") : String(output.prefix(2800))
                return
            case .leftovers:
                await m.history.load()
                let ids=Set(m.history.items.filter { $0.summary.contains("\nsource = MCP") }.map(\.instance))
                residuals=store.residuals(Array(ids))
                m.progress=m.history.message ?? tr("MCP folders from local history","Папки MCP из локальной истории")+" · \(residuals.count)"
                return
            case .reinstall: return
            }
            if case .cache=action {} else { m.progress=action.title+" · "+tr("Done","Готово") }
        } catch PackageFailure.occupied {
            m.progress=tr("Target occupied. Remove the current managed version first. Nothing was overwritten.",
                          "Путь занят. Сначала удалите текущую версию из среды менеджера. Ничего не перезаписано.")
        } catch is PackageFailure {
            m.progress=tr("Package changed or path unavailable. Recheck versions and backups. External components are protected.",
                          "Пакет изменён или путь недоступен. Проверьте версии и резервные копии. Внешние компоненты защищены.")
        } catch { m.progress=error.localizedDescription }
        if recheck && !m.closing {
            await m.check()
            m.servicing=false
            m.refresh()
        } else { reload(m) }
    }
}
