import SwiftUI
import Core

struct EnvironmentCard:View {
    let m:Model
    @Binding var action:ServiceAction?
    private var local:Bool { m.maintenance.privateHome != nil }
    var body:some View {
        VStack(alignment:.leading,spacing:9) {
            HStack {
                Label(local ? tr("Manager environment","Среда менеджера") : tr("System environment","Системная среда"),
                      systemImage:local ? "shippingbox":"lock.shield").font(.headline)
                Spacer()
                Button(local ? tr("Use system tools","Вернуться к системной") :
                        Maintenance.savedHome==nil ? tr("Create separate environment","Создать отдельную среду") :
                        tr("Use manager environment","В среду менеджера")) { action = .environment }
                    .disabled(!m.canService || (!local && m.tools.cli==nil))
            }
            Text(local ?
                tr("Private packages and Android data. Only packages installed here by Manager with a matching receipt can be removed.",
                   "Свои пакеты и данные Android. Удалить можно только пакеты, установленные здесь менеджером и совпадающие с записью об установке.") :
                tr("Only verified Manager installations can be removed. Other apps may use these tools.",
                   "Удалить можно только подтверждённые установки менеджера. Эти инструменты могут использовать другие программы."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            if !m.canService && !m.checking && !m.setupRunning && !m.servicing {
                Text(m.serviceBlocked).foregroundStyle(.orange)
            }
        }.padding(14).background(.quaternary.opacity(0.55),in:RoundedRectangle(cornerRadius:12))
    }
}
private func bytes(_ n:Int64)->String { ByteCountFormatter.string(fromByteCount:n,countStyle:.file) }

struct PackageOrigin:View {
    let service:Maintenance
    let item:Component
    var body:some View {
        let package=service.current(item)
        let owned=package.map { service.owns($0) } ?? false
        HStack(spacing:5) {
            let resolved=item.path.map { URL(fileURLWithPath:$0).resolvingSymlinksInPath().path } ?? ""
            let origin=resolved.contains("/Caskroom/") || item.id=="Homebrew" ? "Homebrew" :
                package != nil ? (item.id=="apksim" ? "CLI":"SDK") : tr("External","Внешний")
            Label(owned ? tr("Manager installation","Установлено менеджером") :
                    origin+tr(" · protected"," · защищён"),systemImage:owned ? "shippingbox":"lock")
            if let p=package,let n=service.sizes[p.id] { Text("· "+bytes(n)) }
        }.font(.caption).foregroundStyle(.secondary)
        .help(owned ? tr("Verified installation","Установка подтверждена") : service.protection(item))
        if let p=package,owned,let date=service.ledger.installedAt(p) {
            Text(p.title+" · "+String(date.prefix(10))).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

struct ComponentMenu:View {
    let m:Model
    let item:Component
    @Binding var action:ServiceAction?
    var body:some View {
        Menu {
            Button(tr("Check installed versions","Проверить установленные версии")) { Task { await m.check() } }
                .disabled(m.checking || m.setupRunning)
            if let path=item.path {
                Button(tr("Reveal in Finder","Показать в Finder")) {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath:path)])
                }
            }
            if let cli=m.tools.cli,let package=m.maintenance.current(item),package.step != .pack {
                Button(tr("Check available versions…","Проверить доступные версии…")) {
                    let pattern=package.step == .adb ? "platform-tools":"build-tools/*"
                    action = .versions(Command(cli,["--no-metrics","--sdk="+m.tools.sdkRoot,"sdk","list","--all",pattern],toolHome:m.tools.toolHome))
                }.disabled(!m.canService)
            } else if let link=item.link,let url=URL(string:link) {
                Link(tr("Publisher’s website","Сайт разработчика"),destination:url)
            }
            Divider()
            if let p=m.maintenance.current(item),m.maintenance.owns(p) {
                Button(tr("Reinstall…","Переустановить…")) { action = .reinstall(p) }
                    .disabled(!m.canService || m.tools.cli==nil || (p.step == .build && p.version != "36.1.0"))
                Button(tr("Remove…","Удалить…"),role:.destructive) { action = .remove([p]) }.disabled(!m.canService)
            } else {
                Button { m.notice=m.maintenance.protection(item) } label: {
                    Label(tr("Why is removal locked?","Почему удаление заблокировано?"),systemImage:"lock")
                }.help(m.maintenance.protection(item))
            }
        } label: { Image(systemName:"ellipsis.circle") }
        .menuStyle(.borderlessButton).fixedSize().help(tr("Component actions","Действия с компонентом"))
    }
}

struct MaintenancePanel:View {
    let m:Model
    @Binding var action:ServiceAction?
    private func maintenanceButton(_ title:String,_ icon:String,_ run:@escaping ()->Void)->some View {
        Button(action:run) {
            Label(title,systemImage:icon).frame(maxWidth:.infinity,minHeight:24)
        }
    }
    @LocalState private var cleanup:CleanupMode?
    private var service:Maintenance { m.maintenance }
    var body:some View {
        Divider()
        Label(tr("Maintenance","Обслуживание"),systemImage:"wrench.and.screwdriver").font(.title2.bold())
        LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:9) {
            maintenanceButton(tr("Manage data","Управление данными"),"internaldrive") { cleanup = .overview }
                .disabled(m.checking || m.setupRunning || m.servicing || m.storage.busy)
            maintenanceButton(ServiceAction.leftovers.title,"magnifyingglass") { Task { await service.perform(.leftovers,m) } }.disabled(!m.canService)
            maintenanceButton(tr("Clear history…","Очистить историю…"),"clock.arrow.circlepath") { action = .history }.disabled(!m.canService)
            maintenanceButton(tr("Reset interface…","Сбросить интерфейс…"),"arrow.counterclockwise") { action = .settings }.disabled(!m.canService)
        }.frame(maxWidth:580,alignment:.leading)
        .sheet(item:$cleanup) { mode in DiskPanel(m:m,mode:mode) }
#if PN_HISTORY_TEST
        .onChange(of:m.testCleanup) { _,mode in cleanup=mode }
#endif
        if !service.visibleCopies.isEmpty {
            Text(tr("Removed components","Удалённые компоненты")).font(.headline)
            ForEach(service.visibleCopies) { copy in
                HStack {
                    VStack(alignment:.leading) {
                        Text(copy.title).fontWeight(.medium)
                        Text((copy.savedAt?.formatted() ?? "")+" · "+(service.sizes[copy.id].map(bytes) ?? "—"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if service.packages.contains(where:{ $0.original==copy.original }) {
                        Text(tr("Remove the current version before restoring","Сначала удалите установленную версию")).font(.caption)
                    } else {
                        Button(tr("Restore","Восстановить")) { action = .restore(copy) }
                    }
                    Button(role:.destructive) { action = .trash(copy) } label: { Image(systemName:"trash") }
                        .help(tr("Move backup to Trash","Переместить копию в Корзину"))
                }.disabled(!m.canService)
            }
        }
        let duplicates=service.copies.filter { copy in service.packages.contains { $0.matches(copy) } }
        if !duplicates.isEmpty {
            DisclosureGroup(tr("Backup storage · installed revisions","Место под копии установленных версий")+" · "+bytes(duplicates.reduce(0){$0+(service.sizes[$1.id] ?? 0)})) {
                ForEach(duplicates) { copy in
                    HStack {
                        Text(copy.title+" · "+(copy.savedAt?.formatted() ?? ""))
                        Spacer()
                        Button(tr("Trash copy…","В Корзину…")) { action = .trash(copy) }.disabled(!m.canService)
                    }
                }
            }.font(.caption)
        }
        ForEach(service.residuals,id:\.path) { url in
            Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: {
                Label(url.lastPathComponent,systemImage:"folder")
            }.buttonStyle(.link)
        }
    }
}

struct RepairNotice:View {
    let repair:EnvironmentRepair
    var body:some View {
        VStack(alignment:.leading,spacing:4) {
            Label(tr("Restore private access","Восстановление прав доступа"),systemImage:"lock.shield").bold()
            Text(tr("On confirmation, Manager will restrict this folder to your account (0755 → 0700). Permissions inside the folder will stay unchanged.",
                    "При подтверждении менеджер ограничит доступ к этой папке вашей учётной записью (0755 → 0700). Права вложенных файлов и папок сохранятся."))
                .fixedSize(horizontal:false,vertical:true)
            Text(repair.path).font(.caption.monospaced()).textSelection(.enabled)
        }.padding(10).background(.quaternary,in:RoundedRectangle(cornerRadius:8))
    }
}

struct ServiceReview:View {
    @LocalState private var repair=Maintenance.pendingRepair
    let m:Model
    let action:ServiceAction
    @Environment(\.dismiss) private var dismiss
    private var message:String {
        switch action {
        case .environment:
            if m.maintenance.privateHome != nil {
                return tr("Return to your regular tools and Android data. Private packages and backups stay on this Mac.",
                          "Вернуться к прежним инструментам и данным Android. Отдельные пакеты и резервные копии останутся на этом Mac.")
            }
            return tr("Use the existing CLI launcher with a separate home folder. Google may download CLI files. Then install the missing packages here. Your APK folder stays selected. Android app data will be separate. This does not isolate APK code from macOS.",
                      "Использовать существующий загрузчик CLI с отдельной домашней папкой. Возможна загрузка файлов CLI с серверов Google. Затем установите недостающие пакеты здесь. Папка APK сохранится. Данные Android будут отдельными. Изоляции кода APK от macOS нет.")
        case .remove,.reinstall:
            return tr("Moves the entire listed packages into private backup storage. Other tools using these exact paths may stop working. Close them first. Restoring requires a free destination. Reinstall also downloads a new copy.",
                      "Указанные пакеты целиком переместятся в резервное хранилище. Закройте сторонние программы, использующие эти пути. Для восстановления нужен свободный путь. При переустановке также загрузится новая копия.")
        case .restore:
            return tr("Restore the selected package at its original path. Existing installations are never overwritten.",
                      "Вернуть пакет на прежнее место. Существующую установку перезаписать нельзя.")
        case .trash: return tr("Remove this backup from the restore list. The active installation stays intact.",
                              "Убрать эту копию из списка восстановления. Активная установка сохранится.")
        case .cache: return tr("Clears cached APK metadata and icons. APKs and app data stay intact.",
                              "Удалить кеш сведений и значков APK. Сами APK и данные приложений сохранятся.")
        case .history: return tr("Permanently erase local launch reports and counters in both environments.",
                                "Безвозвратно стереть локальные отчёты и счётчики запусков обеих сред.")
        case .settings: return tr("Reset theme, language, APK action order, profile, sorting and refresh interval. Keep the APK folder, instances, permissions and history.",
                                 "Сбросить тему, язык, порядок действий с APK, профиль, сортировку и таймер. Сохранить папку APK, экземпляры, параметры доступа и историю.")
        case .versions: return tr("Request the SDK repository listing from Google. No updates will be installed.",
                                 "Запросить список версий из репозитория Google. Обновления не установятся.")
        case .leftovers: return tr("Find known MCP test folders in the selected environment using local history. Review them in Finder. Nothing will be deleted.",
                                  "Найти папки тестов MCP в выбранной среде по локальной истории и показать их в Finder. Удаления не будет.")
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            Text(action.title).font(.title2.bold())
            ScrollView {
                VStack(alignment:.leading,spacing:14) {
                    if m.maintenance.privateHome==nil && action.targets.contains(where:{$0.savedAt==nil}) {
                        Label(tr("System tools. Removing these packages may break other projects.","Системная среда. Удаление этих пакетов может нарушить работу других программ."),systemImage:"exclamationmark.triangle").foregroundStyle(.orange)
                    }
                    if action.isEnvironment,m.maintenance.privateHome==nil,let repair { RepairNotice(repair:repair) }
                    Text(message).fixedSize(horizontal:false,vertical:true)
                    ForEach(action.targets) { p in
                        VStack(alignment:.leading,spacing:4) {
                            Text(p.title+" · "+(m.maintenance.sizes[p.id].map(bytes) ?? "—")).bold()
                            if let date=m.maintenance.ledger.installedAt(p) {
                                Text(tr("Installed by Manager · ","Установлено менеджером · ")+date.prefix(10))
                            }
                            Text(p.location.path).font(.caption.monospaced())
                            if p.savedAt != nil, case .restore=action { Text("→ "+p.original.path).font(.caption.monospaced()) }
                        }
                    }
                    if case .versions(let command)=action { Text(command.display).font(.caption.monospaced()) }
                    if case .reinstall(let p)=action {
                        Text(p.step.commands(m.tools).map(\.display).joined(separator:"\n")).font(.caption.monospaced())
                    }
                    if case .environment=action,let cli=m.tools.cli { Text(cli).font(.caption.monospaced()) }
                    Link(tr("Android SDK terms","Условия Android SDK"),destination:URL(string:"https://developer.android.com/studio/terms")!)
                }.textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
            }
            Divider()
            HStack {
                Button(cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                let pending=action.isEnvironment && m.maintenance.privateHome==nil ? repair:nil
                Button(pending==nil ? action.title:tr("Restore and switch","Восстановить и перейти"),role:action.destructive ? .destructive:nil) {
                    dismiss()
                    Task { await m.maintenance.perform(action,m,repair:pending) }
                }.disabled(!m.canService)
            }
        }.frame(width:510,height:365).padding(24)
    }
}
