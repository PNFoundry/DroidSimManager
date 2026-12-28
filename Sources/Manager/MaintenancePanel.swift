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
                tr("Existing tools are protected. To test removal and clean installation, create a separate environment using the installed Android CLI.",
                   "Найденные инструменты защищены от удаления. Для проверки чистой установки создайте отдельную среду с помощью установленной Android CLI."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            if !m.canService && !m.checking && !m.setupRunning && !m.servicing {
                Text(tr("Stop all sessions, revoke MCP access and wait for inspection to finish.",
                        "Остановите сеансы, отзовите доступ MCP и дождитесь завершения анализа APK.")).foregroundStyle(.orange)
            }
        }.padding(14).background(.quaternary.opacity(0.55),in:RoundedRectangle(cornerRadius:12))
    }
}
private func bytes(_ n:Int64)->String { ByteCountFormatter.string(fromByteCount:n,countStyle:.file) }

struct PackageOrigin:View {
    let service:Maintenance
    let item:Component
    var body:some View {
        let package=service.packages.first { $0.step.id==item.id }
        let owned=package.map { service.owns($0) } ?? false
        HStack(spacing:5) {
            let resolved=item.path.map { URL(fileURLWithPath:$0).resolvingSymlinksInPath().path } ?? ""
            let origin=resolved.contains("/Caskroom/") || item.id=="Homebrew" ? "Homebrew" :
                package != nil ? (item.id=="apksim" ? "CLI":"SDK") : tr("External","Внешний")
            Label(owned ? tr("Manager installation","Установлено менеджером") :
                    origin+tr(" · protected"," · защищён"),systemImage:owned ? "shippingbox":"lock")
            if let p=package,let n=service.sizes[p.id] { Text("· "+bytes(n)) }
        }.font(.caption).foregroundStyle(.secondary)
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
            if let cli=m.tools.cli,let package=m.maintenance.packages.first(where:{ $0.step.id==item.id }),package.step != .pack {
                Button(tr("Check available versions…","Проверить доступные версии…")) {
                    let pattern=package.step == .adb ? "platform-tools":"build-tools/*"
                    action = .versions(Command(cli,["--no-metrics","--sdk="+m.tools.sdkRoot,"sdk","list","--all",pattern],toolHome:m.tools.toolHome))
                }.disabled(!m.canService)
            } else if let link=item.link,let url=URL(string:link) {
                Link(tr("Publisher’s website","Сайт разработчика"),destination:url)
            }
            Divider()
            if let p=m.maintenance.managed.first(where:{ $0.step.id==item.id }) {
                Button(tr("Reinstall…","Переустановить…")) { action = .reinstall(p) }
                    .disabled(!m.canService || m.tools.cli==nil || (p.step == .build && p.version != "36.1.0"))
                Button(tr("Remove…","Удалить…"),role:.destructive) { action = .remove([p]) }.disabled(!m.canService)
            } else {
                Label(tr("Protected from removal","Удаление заблокировано"),systemImage:"lock")
            }
        } label: { Image(systemName:"ellipsis.circle") }
        .menuStyle(.borderlessButton).fixedSize().help(tr("Component actions","Действия с компонентом"))
    }
}

struct MaintenancePanel:View {
    let m:Model
    @Binding var action:ServiceAction?
    private var service:Maintenance { m.maintenance }
    var body:some View {
        Divider()
        Label(tr("Maintenance","Обслуживание"),systemImage:"wrench.and.screwdriver").font(.title2.bold())
        if !service.managed.isEmpty {
            Button(tr("Remove manager packages…","Удалить пакеты менеджера…"),role:.destructive) { action = .remove(service.managed) }
                .disabled(!m.canService)
            Text(tr("Keeps Homebrew, CLI, external SDKs, APKs and app data. Backups still use disk space.",
                    "Homebrew, CLI, внешние SDK, APK и данные приложений сохранятся. Резервные копии продолжают занимать место."))
                .font(.caption).foregroundStyle(.secondary)
        }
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
        LazyVGrid(columns:[GridItem(.adaptive(minimum:220),alignment:.leading)],alignment:.leading,spacing:10) {
            ForEach([ServiceAction.cache,.settings,.history,.leftovers]) { task in
                Button(task.title+"…") { action=task }.disabled(!m.canService)
            }
        }
        ForEach(service.residuals,id:\.path) { url in
            Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: {
                Label(url.lastPathComponent,systemImage:"folder")
            }.buttonStyle(.link)
        }
    }
}

struct ServiceReview:View {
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
        case .settings: return tr("Reset theme, language, profile, sorting and refresh interval. Keep the APK folder, instances, permissions and history.",
                                 "Сбросить тему, язык, профиль, сортировку и таймер. Сохранить папку APK, экземпляры, параметры доступа и историю.")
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
                    Text(message).fixedSize(horizontal:false,vertical:true)
                    ForEach(action.targets) { p in
                        VStack(alignment:.leading,spacing:4) {
                            Text(p.title+" · "+(m.maintenance.sizes[p.id].map(bytes) ?? "—")).bold()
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
                Button(action.title,role:action.destructive ? .destructive:nil) {
                    dismiss()
                    Task { await m.maintenance.perform(action,m) }
                }.disabled(!m.canService)
            }
        }.frame(width:510,height:365).padding(24)
    }
}
