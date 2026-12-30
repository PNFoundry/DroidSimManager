import SwiftUI
import Core

enum CleanupMode:String,Identifiable {
    case overview,space,uninstall
    var id:String { rawValue }
    var title:String {
        switch self {
        case .overview: tr("Overview","Обзор")
        case .space: tr("Cleanup","Очистка")
        case .uninstall: tr("Uninstall Manager","Удаление менеджера")
        }
    }
}

private enum SpaceAction:Sendable {
    case cache,history,journal,preferences,package(LocalPackage),backup(LocalPackage),instance(DiskRecord),privateHome,view
}

private struct SpaceRow:Identifiable,Sendable {
    let title:String,action:SpaceAction
    let usage:DiskUsage?
    var id:String { usage?.url.path ?? "preferences" }
    var bytes:Int64 { usage?.bytes ?? 0 }
    let isPrivate:Bool
    var group:Int {
        switch action {
        case .cache,.history,.journal,.preferences: 0
        case .instance: 1
        case .package: 2
        case .backup: 3
        case .privateHome: 4
        case .view: 5
        }
    }
}

@MainActor private func profileRows(_ m:Model,privateRoot:URL?)->[(String,URL,SpaceAction)] {
    let service=m.maintenance
    let home=FileManager.default.homeDirectoryForCurrentUser
    let support=home.appendingPathComponent("Library/Application Support/dev.pn.droidsim.manager")
    var targets=[(String,URL,SpaceAction)]()
#if !PN_HISTORY_TEST && !PN_UI_TEST && !PN_AGENT_TEST
    targets.append((tr("Catalog cache","Кеш каталога"),home.appendingPathComponent("Library/Caches/dev.pn.droidsim.manager/catalog-v1.plist"),.cache))
    targets.append((historyTitle,support.appendingPathComponent("attempts-v1.json"),.history))
    targets.append((tr("Compatibility journal and MCP","Журнал совместимости и MCP"),support.appendingPathComponent("observations.json"),.journal))
    targets.append((tr("Recovery files","Файлы восстановления"),support.appendingPathComponent("Recovery"),.view))
#endif
    var stores=[PackageStore]()
#if PN_HISTORY_TEST || PN_UI_TEST || PN_AGENT_TEST
    stores=[service.store]
#else
    if let path=privateRoot?.path,Maintenance.recognized(path,remember:true) {
        stores.append(PackageStore(home:URL(fileURLWithPath:path,isDirectory:true)))
    }
#endif
    for store in stores {
        for p in store.inventory() { targets.append((p.title,p.location,.package(p))) }
        for p in store.backups() where service.owns(p) {
            targets.append((p.title+" · "+(p.savedAt?.formatted() ?? ""),p.location,.backup(p)))
        }
    }
    let ids=m.storage.registered(m.storageRoot)
    for record in m.storage.records where !record.agent {
        let title=(record.name.isEmpty ? record.package:record.name)+" · "+record.label
        targets.append((title,m.storageRoot.appendingPathComponent(record.id),ids.contains(record.id) ? .instance(record):.view))
    }
    if let url=privateRoot,Maintenance.recognized(url.path) {
        targets.append((tr("Entire private environment","Вся среда менеджера"),url,.privateHome))
    }
    return targets
}

struct DiskPanel:View {
    let m:Model
    @LocalState private var mode:CleanupMode
    init(m:Model,mode:CleanupMode) {
        self.m=m
        _mode=LocalState(initialValue:mode)
    }
    @Environment(\.dismiss) private var dismiss
    @LocalState private var rows=[SpaceRow]()
    @LocalState private var chosen=Set<String>()
    @LocalState private var reviewing=false
    @LocalState private var scanning=true
    @LocalState private var applying=false
    @LocalState private var largestFirst=true
    @LocalState private var message=""
    @LocalState private var refreshID=UUID()
    @LocalState private var free:Int64?
    @LocalState private var missing=0
    @LocalState private var environmentVerified=false
    private var service:Maintenance { m.maintenance }
    private var whole:Bool { rows.contains{$0.group==4 && chosen.contains($0.id)} }
    private var selected:[SpaceRow] { rows.filter{chosen.contains($0.id)} }
    private var groups:[String] {
        [tr("Manager","Менеджер"),tr("Android app data","Данные Android-приложений"),
         toolsTitle,tr("Backups","Резервные копии"),tr("Manager environment · includes its packages, backups and data","Среда менеджера · включает её пакеты, копии и данные"),
         tr("For review only","Только для просмотра")]
    }
    private var extra:Int64 {
        let size=rows.first{$0.group==4}?.bytes ?? 0
        return max(0,size-rows.filter{$0.isPrivate}.reduce(0){$0+$1.bytes})
    }
    private var total:Int64 { rows.filter{$0.group != 4}.reduce(extra){$0+$1.bytes} }
    private var privateRoot:URL? {
        (service.privateHome ?? Maintenance.savedHome).map {URL(fileURLWithPath:$0,isDirectory:true)}
    }
    private func storeFor(_ row:SpaceRow)throws->PackageStore {
        if row.isPrivate {
            guard let root=privateRoot,Maintenance.recognized(root.path) else {throw PackageFailure.changed}
            return PackageStore(home:root)
        }
        return PackageStore()
    }
    private var chart:some View {
        let colors:[Color]=[.indigo,.blue,.teal,.orange,.purple,.gray]
        let amounts=groups.indices.map { index in
            index==4 ? extra:rows.filter{$0.group==index}.reduce(Int64(0)){$0+$1.bytes}
        }
        return VStack(alignment:.leading,spacing:7) {
            GeometryReader { area in
                HStack(spacing:0) {
                    ForEach(groups.indices,id:\.self) { i in
                        colors[i].frame(width:area.size.width*CGFloat(amounts[i])/CGFloat(max(total,1)))
                    }
                }.clipShape(Capsule())
            }.frame(height:12)
            ForEach(groups.indices,id:\.self) { i in
                if amounts[i]>0 {
                    HStack {
                        Circle().fill(colors[i]).frame(width:9,height:9)
                        Text(i==4 ? tr("Other private environment files","Остальные файлы среды менеджера"):groups[i])
                        Spacer()
                        Text(mediaBytes(amounts[i])).monospacedDigit()
                        if i==4,let root=privateRoot { reveal(root) }
                    }
                }
            }
        }
    }
    private func scan() async {
        scanning=true
        defer { scanning=false }
        chosen.removeAll()
        free=m.diskSpace(m.tools)
        await m.storage.load(m)
        guard !Task.isCancelled else {return}
        let environment=privateRoot
        let targets=profileRows(m,privateRoot:environment)
        let task=Task.detached(priority:.utility) { () -> ([SpaceRow],Int) in
            var result=[SpaceRow](),failed=0
            for (name,url,action) in targets {
                if Task.isCancelled { break }
                if let usage=try? DiskUsage(url) {
                    result.append(SpaceRow(title:name,action:action,usage:usage,isPrivate:environment.map{url.path.hasPrefix($0.path+"/")} ?? false))
                } else if FileManager.default.fileExists(atPath:url.path) { failed+=1 }
            }
            return (result,failed)
        }
        let result=await withTaskCancellationHandler { await task.value } onCancel:{task.cancel()}
        guard !Task.isCancelled else {return}
        rows=result.0;missing=result.1
        environmentVerified=false
        if let root=privateRoot,Maintenance.recognized(root.path),mode == .uninstall {
            let ids=m.storage.registered(root.appendingPathComponent(".apksim/run",isDirectory:true))
            environmentVerified=PackageStore(home:root).permitsWholeEnvironment(ledger:service.ledger,instances:ids)
        }
        if mode == .uninstall {
            rows.append(SpaceRow(title:tr("Preferences and APK folder selection","Настройки и выбор папки APK"),action:.preferences,usage:nil,isPrivate:false))
        }
    }
    private func reason(_ row:SpaceRow)->String? {
        if row.group==5 {return tr("Unregistered data. Review in Finder.","Нет записи о данных. Проверьте их в Finder.")}
        if row.usage?.partial==true {return tr("Some files could not be read.","Не удалось прочитать все файлы.")}
        if let folder=m.folder?.resolvingSymlinksInPath().path,let root=row.usage?.url.path,
           folder==root || folder.hasPrefix(root+"/") {return tr("Contains the APK catalog.","Здесь находится каталог APK.")}
        if case .package(let p)=row.action,!service.owns(p) {
            return tr("No matching installation record. May be shared.","Нет совпадающей записи об установке. Возможны другие пользователи пакета.")
        }
        if row.group==4 {
            if service.privateHome != nil {return tr("Switch to system tools before removing this environment.","Для удаления среды менеджера переключитесь на системную.")}
            if missing>0 {return tr("Some paths could not be checked.","Не удалось проверить часть путей.")}
            if rows.contains(where:{ $0.isPrivate && ($0.group==5 || $0.usage?.partial==true) }) {
                return tr("Unregistered or unreadable data inside.","Внутри есть незарегистрированные или недоступные данные.")
            }
            if rows.contains(where:{ row in
                if row.isPrivate,case .package(let p)=row.action {return !service.owns(p)}
                return false
            }) {return tr("An installed package has no matching receipt.","В среде есть пакет без совпадающей записи об установке.")}
            if !environmentVerified {return tr("Unrecognized folders, instances or packages. Review in Finder.","Найдены неизвестные папки, экземпляры или пакеты. Проверьте содержимое в Finder.")}
        }
        if whole && row.isPrivate {return tr("Included in entire environment","Входит в выбранную среду")}
        return nil
    }
    private func locked(_ row:SpaceRow)->Bool { reason(row) != nil }
    private func toggle(_ row:SpaceRow,_ value:Bool) {
        if value {
            if row.group==4 { chosen=Set(selected.filter{!$0.isPrivate}.map(\.id)) }
            chosen.insert(row.id)
        } else { chosen.remove(row.id) }
    }
    private var usageSummary:String {
        let active = service.privateHome == nil
            ? tr("Active · System","Активна системная среда")
            : tr("Active · Manager","Активна среда менеджера")
        let listed = tr("Listed items ≈ ","Учтено ≈ ") + mediaBytes(total)
        let available = tr("Available ","Свободно ") + (free.map(mediaBytes) ?? "—")
        return [active, listed, available].joined(separator:" · ")
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text(tr("Manage data","Управление данными")).font(.title.bold())
                Spacer()
                if scanning || applying { ProgressView().controlSize(.small) }
                if !reviewing {
                    Button { largestFirst.toggle() } label:{ Image(systemName:largestFirst ? "arrow.down":"arrow.up") }
                        .help(tr("Sort by size","Сортировка по размеру"))
                    Button(refresh) { message="";refreshID=UUID() }.disabled(scanning || applying)
                }
            }
            if !reviewing {
                Picker("",selection:$mode) {
                    ForEach([CleanupMode.overview,.space,.uninstall]) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented).labelsHidden().disabled(scanning)
                .onChange(of:mode) { _,_ in rows=[];chosen=[];message="";scanning=true;refreshID=UUID() }
            }
            Text(usageSummary)
                .foregroundStyle(.secondary)
            if let root=privateRoot,!Maintenance.recognized(root.path) {
                Text(tr("Manager environment missing or changed. Its contents are excluded.",
                        "Среда менеджера удалена или заменена. Её содержимое исключено из списка.")).foregroundStyle(.orange)
            }
            if reviewing {
                review
            } else {
                if !message.isEmpty { Text(message).textSelection(.enabled).foregroundStyle(.primary).lineLimit(3) }
                if mode != .overview && !m.canService && !applying { Text(m.serviceBlocked).foregroundStyle(.orange) }
                if missing>0 || !m.storage.other.isEmpty || !m.storage.message.isEmpty {
                    Text(tr("Some folders are unknown or unreadable and excluded.","Неизвестные или недоступные папки исключены.")).foregroundStyle(.orange)
                }
                listing
            }
            Divider()
            Text(tr("Disk usage is estimated. Trash and backups still occupy space.","Объём приблизительный. Корзина и резервные копии продолжают занимать место.")).font(.caption).foregroundStyle(.secondary)
            HStack {
                Button(reviewing ? tr("Back","Назад"):tr("Done","Готово")) {
                    if reviewing { reviewing=false } else { dismiss() }
                }.keyboardShortcut(.cancelAction)
                Spacer()
                if mode != .overview {
                Text(tr("Selected · ","Выбрано · ")+mediaBytes(selected.reduce(0){$0+$1.bytes}))
                if reviewing {
                    Button(tr("Remove selected","Удалить выбранное"),role:.destructive) { Task { await apply() } }
                        .disabled(!m.canService || !eligible)
                } else {
                    Button(tr("Review…","Проверить выбор…")) { reviewing=true }.buttonStyle(.borderedProminent)
                        .disabled(!m.canService || scanning || !eligible)
                }
                }
            }
        }.padding(20).frame(width:680,height:540)
        .disabled(applying).interactiveDismissDisabled(applying)
        .task(id:refreshID){await scan()}
    }
    private var eligible:Bool { !selected.isEmpty && !selected.contains(where:locked) }
    private var listing:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:10) {
                if mode == .uninstall {
                    Text(tr("Homebrew, the shared CLI and source APKs stay. After cleanup quit Manager and move it to Trash.",
                            "Homebrew, общий CLI и исходные APK сохранятся. После очистки закройте менеджер и переместите его в Корзину."))
                    if service.privateHome != nil {
                        Button(tr("Switch to system tools","Переключиться на системную среду")) {
                            applying=true
                            Task {
                                await service.perform(.environment,m)
                                applying=false;rows=[];chosen=[];refreshID=UUID()
                            }
                        }.disabled(!m.canService || scanning)
                    }
                    if let root=privateRoot?.path,Maintenance.recognized(root) {
                        Button(tr("Show private environment in Finder","Показать отдельную среду в Finder")) {
                            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath:root)])
                        }.buttonStyle(.link)
                    }
                }
                if mode == .overview && !scanning { chart; Divider() }
                if rows.isEmpty && !scanning { Text(tr("No items found","Нет данных для очистки")) }
                ForEach(groups.indices,id:\.self) { i in
                    let items=rows.filter{$0.group==i}.sorted{largestFirst ? $0.bytes>$1.bytes:$0.bytes<$1.bytes}
                    if i==2 || i==3 {
                        ForEach([false,true],id:\.self) { local in
                            let title=local ? tr("Manager environment","Среда менеджера"):tr("System environment","Системная среда")
                            section(groups[i]+" · "+title,items.filter{$0.isPrivate==local})
                        }
                    } else if mode == .uninstall || i != 4 { section(groups[i],items) }
                }
            }.frame(maxWidth:.infinity,alignment:.leading).padding(5)
        }
    }
    @ViewBuilder private func section(_ title:String,_ items:[SpaceRow])->some View {
        if !items.isEmpty {
            let label=title+" · "+mediaBytes(items.reduce(0){$0+$1.bytes})
            if mode == .overview {
                DisclosureGroup(label) { ForEach(items) { row in line(row) } }
            } else {
                Text(label).font(.headline)
                ForEach(items) { row in line(row) }
            }
            Divider()
        }
    }
    private func line(_ row:SpaceRow)->some View {
        VStack(alignment:.leading,spacing:4) {
            HStack {
                if mode == .overview { Text(row.title) } else {
                Toggle(row.title,isOn:Binding(get:{chosen.contains(row.id)},set:{toggle(row,$0)}))
                    .toggleStyle(.checkbox).disabled(locked(row)).lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                if let usage=row.usage {
                    Text((usage.partial ? "≥ ":"")+mediaBytes(row.bytes)).monospacedDigit()
                    reveal(usage.url)
                }
            }
            if row.group==4 && !locked(row) {
                Text(tr("Includes all private files, backups and app data. Inspect this folder first.","Включает все файлы отдельной среды, копии и данные приложений. Сначала проверьте папку.")).font(.caption).foregroundStyle(.orange)
            }
            if let why=reason(row) {
                Text(why).font(.caption).foregroundStyle(.secondary)
            } else if row.group==2 {
                Text(tr("Installed by Manager","Установлено менеджером")).font(.caption).foregroundStyle(.secondary)
            }
            if case .instance(let record)=row.action,let tree=m.storage.trees[record.id] {
                DisclosureGroup(record.id+" · "+tr("Folders and large files","Папки и крупные файлы")) {
                    detail(record,tree)
                }.padding(.leading,19).font(.callout)
            }
        }
    }
    private func reveal(_ url:URL)->some View {
        Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label:{ Image(systemName:"folder") }
            .help(tr("Reveal in Finder","Показать в Finder")+" · "+url.path)
    }
    @ViewBuilder private func detail(_ record:DiskRecord,_ tree:StorageTree)->some View {
        let base=m.storageRoot.appendingPathComponent(record.id).appendingPathComponent("sdcard")
        VStack(alignment:.leading,spacing:6) {
            Text(tr("File sizes before compression. Parent folders include subfolders.","Размеры до сжатия. Родительские папки включают вложенные.")).foregroundStyle(.secondary)
            ForEach(tree.folders.filter{$0.files>0}.sorted{$0.bytes>$1.bytes}) { folder in
                HStack {
                    Button(folder.android) {
                        m.storage.selected=record.id;m.storage.opened=folder.id
                        dismiss();m.page="media"
                    }.buttonStyle(.link).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(mediaBytes(folder.bytes))
                    reveal(base.appendingPathComponent(folder.id))
                }
            }
            if !tree.largest.isEmpty {
                Text(tr("Largest shared files","Самые крупные общие файлы")).bold()
                ForEach(tree.largest) { file in
                    HStack { Text(file.name).lineLimit(1).truncationMode(.middle);Spacer();Text(mediaBytes(file.size));reveal(file.url) }
                }
            }
        }.padding(.leading,16)
    }
    private var review:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:12) {
                Label(tr("Confirm cleanup","Подтвердите очистку"),systemImage:"exclamationmark.triangle").font(.headline).foregroundStyle(.orange)
                Text(tr("Close other programs using these paths. Removing system tools can break other projects. Packages are moved to backup storage. Select backups separately to send them to Trash.",
                        "Закройте другие программы, использующие эти пути. Удаление системных инструментов может нарушить работу других проектов. Пакеты переместятся в резервное хранилище. Чтобы отправить копии в Корзину, выберите их отдельно."))
                if whole || selected.contains(where:{$0.group==1}) {
                    Text(tr("Entire selected instances go to Trash, including sign-ins, downloads and game saves. The whole environment option also removes its SDK, runtime, backups and all other contents.",
                            "Выбранные экземпляры целиком отправятся в Корзину вместе с авторизациями, загрузками и сохранениями игр. При выборе всей среды туда же попадут её SDK, движок, копии и всё остальное содержимое.")).bold()
                }
                Text(tr("Selected logs, notes, cache and preferences are cleared permanently. Preferences include named profiles and integration choices. Installation records for retained packages are preserved.",
                        "Выбранные журналы, заметки, кеш и настройки стираются безвозвратно. Настройки включают именованные профили и разрешения интеграции. Записи об оставленных пакетах сохраняются."))
                ForEach(selected) { row in
                    Divider()
                    Text(row.title+" · "+mediaBytes(row.bytes)).bold()
                    if let url=row.usage?.url { Text(url.path).font(.caption.monospaced()).textSelection(.enabled) }
                }
            }.frame(maxWidth:.infinity,alignment:.leading).padding(5)
        }
    }
    private func apply() async {
        guard eligible,m.canService,!applying,!scanning else { return }
        let batch=selected
        let home=URL(fileURLWithPath:service.privateHome ?? NSHomeDirectory(),isDirectory:true)
        let root=m.storageRoot,known=m.storage.registered(root)
        applying=true;m.servicing=true
        defer { applying=false;m.servicing=false;reviewing=false;refreshID=UUID() }
        await m.pauseCatalog()
        var completed=0
        do {
            // Validate every selection before making the first change.
            try await Task.detached {
                for row in batch { try row.usage?.validate() }
            }.value
            guard !m.closing,root.path==m.storageRoot.path else { throw PackageFailure.changed }
            for row in batch.sorted(by:{priority($0)<priority($1)}) {
                guard !m.closing else { throw CancellationError() }
                switch row.action {
                case .cache: try await m.scanner.clearCache()
                case .history:
                    await m.history.clear()
                    if m.history.message != nil { throw PackageFailure.move }
                case .journal: try Reviews.shared.clearJournal()
                case .preferences: service.clearPreferences(m)
                case .backup(let p):
                    guard service.owns(p) else { throw PackageFailure.changed }
                    try storeFor(row).trashBackup(p)
                    service.ledger.forget(p)
                case .package(let p):
                    try storeFor(row).removeOwned([p],ledger:service.ledger)
                case .instance(let entry):
                    guard let usage=row.usage,!m.live(entry.id),known.contains(entry.id) else { throw PackageFailure.unsafe }
                    try await Task.detached {
                        let fm=FileManager.default
                        let path="Library/Application Support/dev.pn.droidsim.manager/Recovery/"+UUID().uuidString
                        let recovery=fm.homeDirectoryForCurrentUser.appendingPathComponent(path)
                        try fm.createDirectory(at:recovery,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
                        defer { _=rmdir(recovery.path) }
                        let staged=try usage.stageInstance(in:home,registered:known,recovery:recovery)
                        do { try fm.trashItem(at:staged,resultingItemURL:nil) }
                        catch { throw Failure.unavailable(recovery.path) }
                    }.value
                    m.storage.forget(entry.id,root:root)
                case .privateHome:
                    guard let usage=row.usage,service.privateHome==nil,usage.url.path==Maintenance.savedHome,
                          Maintenance.recognized(usage.url.path),!locked(row) else {throw PackageFailure.unsafe}
                    let privateRun=usage.url.appendingPathComponent(".apksim/run",isDirectory:true)
                    let registered=m.storage.registered(privateRun)
                    let privateStore=PackageStore(home:usage.url)
                    guard privateStore.permitsWholeEnvironment(ledger:service.ledger,instances:registered) else {throw PackageFailure.unsafe}
                    let removed=privateStore.managedInstallations(service.ledger)+privateStore.backups()
                    try await Task.detached {
                        try usage.validate()
                        try FileManager.default.trashItem(at:usage.url,resultingItemURL:nil)
                    }.value
                    for p in removed { service.ledger.forget(p) }
                    for id in registered { m.storage.forget(id,root:privateRun) }
                    service.didTrashEnvironment()
                case .view: throw PackageFailure.unsafe
                }
                completed+=1
            }
            message=tr("Completed · ","Готово · ")+String(completed)
        } catch {
            message=tr("Stopped. Completed ","Остановлено. Выполнено ")+String(completed)+"/"+String(batch.count)+" · " +
                (error is PackageFailure ? tr("Files changed or protected. Refresh and review.","Файлы изменились или защищены. Повторите проверку."):error.localizedDescription)
        }
        if batch.contains(where:{$0.group==1 || $0.group==2 || $0.group==4}) {
            m.retireSessions()
            if !m.closing { await m.check() }
        } else { service.reload(m) }
        m.servicing=false
        if !batch.contains(where:{if case .cache=$0.action {return true};return false}) { m.refresh() }
    }
    private func priority(_ row:SpaceRow)->Int {
        switch row.action {
        case .preferences: 9
        case .history: 1
        case .journal: 2
        default: 0
        }
    }
}
