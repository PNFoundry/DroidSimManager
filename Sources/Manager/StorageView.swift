import SwiftUI
import Core

private func counts(_ folders:Int,_ files:Int)->String {
    func ru(_ n:Int,_ forms:[String])->String {
        let index=(11...14).contains(n%100) ? 2:n%10==1 ? 0:(2...4).contains(n%10) ? 1:2
        return String(n)+" "+forms[index]
    }
    return tr("\(folders) folders · \(files) files",ru(folders,["папка","папки","папок"])+" · "+ru(files,["файл","файла","файлов"]))
}
private extension StorageTree {
    var total:Int64 { bytes+system+cache }
    var display:String { (partial ? "≥ ":"")+mediaBytes(total) }
}
struct StorageView:View {
    let m:Model
    @LocalState private var query=""
    @LocalState private var reset:DiskRecord?
    @LocalState private var showOther=false
    private var path:String? {store.opened}
    private var store:StorageModel { m.storage }
    private var root:URL { m.storageRoot }
    private var current:DiskRecord? { store.records.first{$0.id==store.selected} }
    private var groups:[[DiskRecord]] {
        let sorted=store.records.sorted {
            if m.live($0.id) != m.live($1.id) { return m.live($0.id) }
            return ($0.last ?? .distantPast)>($1.last ?? .distantPast)
        }
        var seen=Set<String>()
        let groups=Dictionary(grouping:sorted,by:{$0.package})
        return sorted.compactMap { seen.insert($0.package).inserted ? groups[$0.package]:nil }
    }
    private var header:some View {
        HStack {
            Text(mediaTitle).font(.title.bold())
            Spacer()
            let size=store.trees.values.reduce(Int64(0)){$0+$1.total}
            Text(tr("Known instances","Известные экземпляры")+" · \(store.records.count) · "+mediaBytes(size)).foregroundStyle(.secondary)
            if store.scanning { ProgressView().controlSize(.small) }
            Button { store.revision=UUID() } label:{ Image(systemName:"arrow.clockwise") }.help(refresh)
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            header
            if store.busy {
                HStack {
                    if let p=store.progress {
                        Text(URL(fileURLWithPath:p.file).lastPathComponent).lineLimit(1)
                        ProgressView(value:Double(p.completed),total:Double(max(1,p.total)))
                    } else { ProgressView().controlSize(.small) }
                    if store.cancellable { Button(cancel){store.cancel()} }
                }
            } else if !store.message.isEmpty {
                Text(store.message).font(.callout).textSelection(.enabled)
            }
            if let current,let path,let tree=store.trees[current.id],let folder=tree.folders.first(where:{$0.id==path}),
               let disk=try? InstanceDisk(root:root,id:current.id,package:current.package) {
                StorageBrowser(m:m,record:current,disk:disk,tree:tree,folder:folder,path:Binding(get:{store.opened},set:{store.opened=$0}))
                    .id(current.id+"/"+path)
            } else {
                catalog
            }
        }.padding(18)
        .task(id:store.revision) { await store.load(m) }
        .onChange(of:store.selected){ _,_ in store.opened=nil }
        .confirmationDialog(tr("Erase all instance data, downloads and settings?","Удалить все данные экземпляра, загрузки и настройки?"),
            isPresented:Binding(get:{reset != nil},set:{if !$0 {reset=nil}}),titleVisibility:.visible,presenting:reset) { item in
                Button(tr("Erase permanently","Удалить безвозвратно"),role:.destructive) { wipe(item) }
                Button(cancel,role:.cancel){}
            } message:{ item in Text(item.name+" · "+item.label+"\n"+item.id) }
    }
    private func wipe(_ item:DiskRecord) {
        guard !m.live(item.id),!item.agent,!store.busy,!m.servicing,let engine=m.engine,engine.runRoot.path==root.path else { return }
        store.busy=true
        Task {
            defer { store.busy=false;store.revision=UUID();m.refresh() }
            do {
                _=try await engine.call(["reset",item.id])
                store.message=tr("Instance reset","Данные экземпляра сброшены")+" · "+item.name
            } catch { store.message=error.localizedDescription }
        }
    }
    private var catalog:some View {
        VStack(alignment:.leading,spacing:8) {
            if store.records.isEmpty {
                ContentUnavailableView(store.scanning ? tr("Scanning…","Поиск…"):tr("Launch an app to create its folders","Запустите приложение, чтобы создать директории"),systemImage:"internaldrive")
                    .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.center)
            } else {
                TextField(tr("Search apps, packages and folders","Поиск приложений, пакетов и папок"),text:$query)
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment:.leading,spacing:12) {
                            ForEach(groups,id:\.first!.package) { group in
                                let first=group[0]
                                let rows=group.filter { item in
                                    query.isEmpty || [item.name,item.package,item.slot,item.id].contains{$0.localizedCaseInsensitiveContains(query)} ||
                                    store.trees[item.id]?.folders.contains{$0.name.localizedCaseInsensitiveContains(query)}==true
                                }
                                if !rows.isEmpty {
                                    VStack(alignment:.leading,spacing:8) {
                                        if group.count>1 {
                                            HStack {
                                                Text(first.name+" · "+String(group.count)).bold()
                                                Spacer()
                                                Text(mediaBytes(group.reduce(0){$0+(store.trees[$1.id]?.total ?? 0)}))
                                            }
                                        }
                                        ForEach(rows) { row in
                                            if let tree=store.trees[row.id] { tile(row,tree) }
                                        }
                                    }.padding(12).background(Color(nsColor:.controlBackgroundColor),in:RoundedRectangle(cornerRadius:12))
                                    .id(first.package)
                                }
                            }
                        }
                    }.task(id:current?.id) {
                        if let current { await Task.yield();proxy.scrollTo(current.package,anchor:.top) }
                    }
                }
            }
            if !store.other.isEmpty {
                DisclosureGroup(tr("Unassigned folders","Без привязки")+" · \(store.other.count)",isExpanded:$showOther) {
                    Text(tr("Names only. Ownership unknown.","Только имена. Принадлежность не подтверждена.")).foregroundStyle(.secondary)
                    let tests=store.other.filter{$0.hasPrefix("pntest-") || $0.hasPrefix("pnlaunch-")}
                    let testNames=Set(tests)
                    let rest=store.other.filter{!testNames.contains($0)}
                    ScrollView {
                        VStack(alignment:.leading) {
                            if !tests.isEmpty {
                                Text(tr("Test prefixes","Тестовые префиксы")+" · "+String(tests.count)).bold()
                                Text(tests.joined(separator:"\n"))
                            }
                            Text(tr("Other","Прочие")+" · "+String(rest.count)).bold()
                            Text(rest.joined(separator:"\n"))
                        }.font(.caption.monospaced()).textSelection(.enabled)
                    }.frame(maxHeight:115)
                }
            }
        }
    }
    private func tile(_ item:DiskRecord,_ tree:StorageTree)->some View {
        let open=store.selected==item.id
        let dirs=tree.folders.filter{!$0.id.isEmpty}
        let details=[item.version,item.profile,counts(dirs.count,tree.files)].filter{!$0.isEmpty}.joined(separator:" · ")
        return VStack(alignment:.leading,spacing:8) {
            Button { store.selected=open ? "":item.id } label:{
                HStack {
                    Circle().fill(m.live(item.id) ? Color.green:.gray).frame(width:9,height:9)
                    VStack(alignment:.leading,spacing:4) {
                        Text(item.name+" · "+item.label).font(.headline).lineLimit(2)
                        Text(details).font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(tree.display).monospacedDigit()
                    Image(systemName:open ? "chevron.down":"chevron.right")
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            if open {
                Text(item.package+" · "+item.id).font(.caption.monospaced()).textSelection(.enabled)
                if let last=item.last {Text(tr("Last launch · ","Последний запуск · ")+last.formatted()).font(.caption).foregroundStyle(.secondary)}
                Text([tr("Files","Файлы")," ",mediaBytes(tree.bytes)," · ",tr("Internal data","Внутренние данные")," ",mediaBytes(tree.system)," · ",tr("Cache","Кеш")," ",mediaBytes(tree.cache)].joined()).foregroundStyle(.secondary)
                if tree.partial { Text(tr("Partial scan. Some items omitted.","Подсчёт неполный. Часть объектов пропущена.")).foregroundStyle(.orange) }
                if tree.files==0 { Text(tr("No user files","Пользовательские файлы отсутствуют")).foregroundStyle(.secondary) }
                if let disk=try? InstanceDisk(root:root,id:item.id,package:item.package) {
                    if !item.agent,tree.folders.contains(where:{$0.id.isEmpty}) {
                        HStack {
                            Menu(tr("Add file to…","Добавить файл в…")) {
                                ForEach(tree.folders.filter{$0.id.isEmpty || !$0.id.contains("/") || $0.id.hasPrefix("Android/")}.prefix(60)) { target in
                                    Button(target.android) {store.pickOnOpen=true;store.opened=target.id}
                                }
                            }.fixedSize().disabled(store.busy)
                            Button(tr("Open location","Открыть расположение")) {
                                if let root=tree.folders.first(where:{$0.id.isEmpty}),let url=try? disk.location(root) {
                                    NSWorkspace.shared.selectFile(nil,inFileViewerRootedAtPath:url.path)
                                }
                            }
                        }
                    }
                    ForEach(tree.folders.filter{folder in
                        if !query.isEmpty && folder.id.localizedCaseInsensitiveContains(query) { return true }
                        return folder.id.isEmpty || !folder.id.contains("/") || folder.id.hasPrefix("Android/") && (folder.files>0 || folder.id.hasSuffix("/files") || folder.id=="Android/media/"+item.package)
                    }) { folder in
                        FolderLine(store:store,disk:disk,folder:folder) { store.opened=folder.id }
                    }
                }
                HStack {
                    if m.live(item.id) && !item.agent { Button(tr("Open session","К сеансу")) { m.page=item.id } }
                    Spacer()
                    if !item.agent {
                        Button(tr("Reset instance…","Сбросить данные…"),role:.destructive) { reset=item }
                            .disabled(m.live(item.id) || store.busy || m.engine==nil || m.servicing)
                    }
                }
            }
        }.padding(4)
    }
}

private struct FolderLine:View {
    let store:StorageModel
    let disk:InstanceDisk
    let folder:StorageFolder
    let open:()->Void
    var body:some View {
        HStack {
            Button(action:open) {
                HStack {
                    Image(systemName:"folder").foregroundStyle(.blue)
                    Text(folder.id.isEmpty ? tr("Storage root","Корень хранилища"):folder.name).lineLimit(1).truncationMode(.middle)
                    if folder.id.contains("/") { Text(folder.parent).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle) }
                    Spacer()
                    Text(tr("Files ","Файлов ")+String(folder.files)+" · "+mediaBytes(folder.bytes)).foregroundStyle(.secondary).monospacedDigit()
                    Image(systemName:"chevron.right")
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).help(folder.android)
            Button { reveal() } label:{Image(systemName:"folder.badge.gearshape")}.help(tr("Show in Finder","Открыть расположение в Finder"))
        }.padding(.vertical,4)
    }
    func reveal() {
        do { NSWorkspace.shared.selectFile(nil,inFileViewerRootedAtPath:try disk.location(folder).path) }
        catch { store.message=mediaError(error) }
    }
}

private struct PreviewCopy:Identifiable {
    let id=UUID()
    let file:MediaFile
    let folder:URL
}

private struct StorageBrowser:View {
    let m:Model
    let record:DiskRecord
    let disk:InstanceDisk
    let tree:StorageTree
    let folder:StorageFolder
    @Binding var path:String?
    @LocalState private var files=[MediaFile]()
    @LocalState private var selection=Set<String>()
    @LocalState private var query=""
    @LocalState private var sort=0
    @LocalState private var reverse=false
    @LocalState private var incoming=[URL]()
    @LocalState private var removal=[MediaFile]()
    @LocalState private var preview:PreviewCopy?
    @LocalState private var drop=false
    @LocalState private var settings=false
    @AppStorage("pn.manualMiB") private var limit=1024
    @AppStorage("pn.batchMiB") private var batch=1024
    private var store:StorageModel { m.storage }
    private var disabled:Bool { store.busy || record.agent || m.sessions.contains{$0.id==record.id && $0.resetting} }
    private var filtered:[MediaFile] {
        var values=files.filter{query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)}
        switch sort {
        case 1:values.sort{$0.size>$1.size}
        case 2:values.sort{$0.modified>$1.modified}
        case 3:values.sort{$0.added>$1.added}
        default: break
        }
        return reverse ? values.reversed():values
    }
    private var chosen:[MediaFile] { filtered.filter{selection.contains($0.id)} }
    private var children:[StorageFolder] { tree.folders.filter{!$0.id.isEmpty && $0.parent==folder.id && (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query))} }
    var body:some View {
        VStack(alignment:.leading,spacing:9) {
            HStack {
                Button { path=nil } label:{Image(systemName:"chevron.left");Text(record.name)}.buttonStyle(.link)
                Text(record.label+" · "+folder.android).lineLimit(2).truncationMode(.middle).textSelection(.enabled)
                Spacer()
                Button(tr("Add file…","Добавить файл…")) { pick() }.disabled(disabled)
                Button("Finder") { if let url=try? disk.location(folder) { NSWorkspace.shared.selectFile(nil,inFileViewerRootedAtPath:url.path) } }
            }
            HStack {
                TextField(tr("Search here","Поиск в папке"),text:$query)
                Picker("",selection:$sort) {
                    Text(tr("Name","Имя")).tag(0)
                    Text(tr("Size","Размер")).tag(1)
                    Text(tr("Modified","Изменён")).tag(2)
                    Text(tr("Added","Добавлен")).tag(3)
                }.labelsHidden().frame(width:132)
                Button { reverse.toggle() } label:{Image(systemName:reverse ? "arrow.up":"arrow.down")}
                Button { settings=true } label:{Image(systemName:"slider.horizontal.3")}
                    .popover(isPresented:$settings) {
                        VStack {
                            Picker(tr("File","Файл"),selection:$limit) {
                                ForEach(TransferLimits.manualChoices,id:\.self){ Text(String($0)+tr(" MiB"," МиБ")).tag($0) }
                            }
                            Picker(tr("Batch","За раз"),selection:$batch) {
                                ForEach(TransferLimits.batchChoices,id:\.self){ Text(String($0)+tr(" MiB"," МиБ")).tag($0) }
                            }
                        }.padding().frame(width:240)
                    }
            }
            List(selection:$selection) {
                if !folder.id.isEmpty,tree.folders.contains(where:{$0.id==folder.parent}) {
                    Button("↑  ..") { path=folder.parent }.buttonStyle(.plain)
                }
                ForEach(children) { dir in
                    FolderLine(store:store,disk:disk,folder:dir) { path=dir.id }
                }
                ForEach(filtered) { item in row(item).tag(item.id) }
            }.listStyle(.inset)
            .overlay {
                if drop { RoundedRectangle(cornerRadius:9).stroke(.blue,lineWidth:2) }
                if filtered.isEmpty && children.isEmpty { Text(tr("No files","Файлов нет")).foregroundStyle(.secondary).allowsHitTesting(false) }
            }
            .dropDestination(for:URL.self) { urls,_ in
                guard !disabled,!urls.isEmpty,urls.count<=2000,urls.allSatisfy(\.isFileURL) else { return false }
                incoming=urls;return true
            } isTargeted:{drop=$0}
            HStack {
                Text(counts(children.count,filtered.count)+" · "+mediaBytes(filtered.reduce(0){$0+$1.size}))
                Spacer()
                Button(tr("Export","Экспорт")+" (\(chosen.count))") { export(chosen) }.disabled(disabled || chosen.isEmpty)
                Button(tr("Move to Trash…","В Корзину…"),role:.destructive){ removal=chosen }.disabled(disabled || chosen.isEmpty)
            }
            Text(record.agent ? tr("MCP test · read only","Тест MCP · только чтение"):tr("Drop files here. Existing names are protected.","Перетащите файлы сюда. Существующие файлы не заменяются.")).foregroundStyle(.secondary).font(.caption)
        }
        .onChange(of:query){_,_ in selection=[]}
        .task {
            if store.pickOnOpen {
                store.pickOnOpen=false
                await Task.yield()
                if !disabled && !Task.isCancelled { pick() }
            }
        }
        .task(id:store.revision) {
            while !Task.isCancelled {
                do {
                    let items=try await Task.detached(priority:.utility){ [disk,folder] in try disk.list(folder) }.value
                    try Task.checkCancellation()
                    files=items;selection.formIntersection(items.map(\.id))
                } catch { if !Task.isCancelled { files=[];store.message=mediaError(error) } }
                try? await Task.sleep(for:.seconds(10))
            }
        }
        .sheet(item:$preview) { copy in
            MediaPreview(file:copy.file).onDisappear { try? FileManager.default.removeItem(at:copy.folder) }
        }
        .confirmationDialog(tr("Copy to this app?","Скопировать в это приложение?"),isPresented:Binding(get:{!incoming.isEmpty},set:{if !$0 {incoming=[]}}),titleVisibility:.visible,presenting:incoming) { urls in
            Button(tr("Copy","Копировать")) { add(urls) }
            Button(cancel,role:.cancel){}
        } message:{ urls in Text([record.name," · ",record.label," · ",folder.android,"\n",String(urls.count)," · ",(urls.first?.lastPathComponent ?? ""),"\n",tr("The app can read these copies.","Приложение сможет прочитать копии.")].joined()) }
        .confirmationDialog(tr("Move selected files to Trash?","Переместить файлы в Корзину?"),isPresented:Binding(get:{!removal.isEmpty},set:{if !$0 {removal=[]}}),titleVisibility:.visible,presenting:removal) { items in
            Button(tr("Move to Trash","В Корзину"),role:.destructive) { trash(items) }
            Button(cancel,role:.cancel){}
        } message:{ items in Text([record.name," · ",folder.android,"\n",String(items.count)," · ",mediaBytes(items.reduce(0){$0+$1.size}),"\n",tr("Files may be in use.","Файлы могут использоваться приложением.")].joined()) }
    }
    private func row(_ item:MediaFile)->some View {
        HStack {
            Image(systemName:"doc")
            VStack(alignment:.leading,spacing:4) {
                Text(item.name).lineLimit(1).truncationMode(.middle).help(item.name)
                Text(mediaBytes(item.size)+" · "+item.modified.formatted()).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if MediaFile.destination(item.url) != "Download" {
                Button { show(item) } label:{Image(systemName:"eye")}.help(tr("Preview","Просмотр"))
            }
            Button { export([item]) } label:{Image(systemName:"square.and.arrow.up")}.help(tr("Export","Экспорт"))
            Button { removal=[item] } label:{Image(systemName:"trash")}.help(tr("Move to Trash","В Корзину"))
        }.buttonStyle(.bordered).disabled(disabled).padding(.vertical,3)
        .contextMenu {
            Button(tr("Copy Android path","Скопировать путь Android")){copyText(folder.android+(folder.id.isEmpty ? "":"/")+item.name)}
            Button(tr("Copy Mac path","Скопировать путь Mac")){copyText(item.id)}
            Button(tr("Reveal in Finder","Показать в Finder")) { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
        }
    }
    private func pick() {
        let panel=NSOpenPanel()
        panel.allowsMultipleSelection=true;panel.resolvesAliases=false
        if panel.runModal() == .OK {
            if panel.urls.count<=2000 { incoming=panel.urls } else {store.message=mediaError(HostError.limit)}
        }
    }
    private func add(_ urls:[URL]) {
        guard !disabled else {return}
        let limits=TransferLimits.current
        let label=tr("Copied","Скопировано"),skipped=tr("Names taken","Занятые имена")
        store.perform { [disk,folder] observer in
            let items=try urls.map{try MediaFile.picked($0)}
            try Self.validate(items,limits)
            var count=0
            for item in items {
                do {try disk.add(item,to:folder,progress:observer);count+=1}
                catch HostError.exists { continue }
            }
            return label+" \(count) · "+skipped+" \(items.count-count)"
        }
    }
    nonisolated private static func validate(_ items:[MediaFile],_ limits:TransferLimits) throws {
        var left=limits.batch
        for item in items {
            guard item.size<=limits.manual,item.size<=left else { throw HostError.limit }
            left-=item.size
        }
    }
    private func export(_ items:[MediaFile]) {
        guard !disabled,!items.isEmpty else {return}
        let target:URL
        if items.count==1 {
            let panel=NSSavePanel();panel.nameFieldStringValue=Self.safeName(items[0])
            guard panel.runModal() == .OK, let url=panel.url else {return}
            target=url
        } else {
            let panel=NSOpenPanel();panel.canChooseFiles=false;panel.canChooseDirectories=true
            guard panel.runModal() == .OK, let url=panel.url else { return }
            target=url
        }
        let label=tr("Exported","Экспортировано"),limits=TransferLimits.current
        store.perform { [disk,folder] observer in
            try Self.validate(items,limits)
            for item in items {
                let url=items.count==1 ? target:target.appendingPathComponent(Self.safeName(item))
                try disk.export(item,from:folder,to:url,progress:observer)
            }
            return label+" · "+String(items.count)
        }
    }
    nonisolated private static func safeName(_ item:MediaFile)->String {
        let ext=item.url.pathExtension.lowercased()
        if MediaFile.destination(item.url) != "Download" || ["txt","pdf","csv","json","zip","md"].contains(ext) { return item.name }
        return String(item.name.prefix(55))+".bin"
    }
    private func show(_ item:MediaFile) {
        guard !disabled else {return}
        let temp=FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        let limits=TransferLimits.current
        store.busy=true
        Task {
            defer { store.busy=false }
            do {
                let file=try await Task.detached(priority:.utility){ [disk,folder] in
                    guard item.size<=limits.manual else { throw HostError.limit }
                    try FileManager.default.createDirectory(at:temp,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
                    let url=temp.appendingPathComponent(item.name)
                    try disk.export(item,from:folder,to:url)
                    return try MediaFile.picked(url)
                }.value
                guard m.page=="media",store.selected==record.id,path==folder.id else { try? FileManager.default.removeItem(at:temp);return }
                preview=PreviewCopy(file:file,folder:temp)
            } catch { try? FileManager.default.removeItem(at:temp);store.message=mediaError(error) }
        }
    }
    private func trash(_ items:[MediaFile]) {
        guard !disabled else {return}
        let base=FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/dev.pn.droidsim.manager/Recovery")
        let label=tr("Moved to Trash","В Корзине"),recovery=tr("Check recovery folder","Проверьте папку восстановления")
        store.perform { [disk,folder] _ in
            let fm=FileManager.default
            for item in items {
                try Task.checkCancellation()
                let dir=base.appendingPathComponent(UUID().uuidString)
                try fm.createDirectory(at:dir,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
                defer { _=rmdir(dir.path) }
                let staged=try disk.stageForTrash(item,from:folder,in:dir)
                do { try fm.trashItem(at:staged,resultingItemURL:nil) }
                catch { return recovery+" · "+dir.path }
            }
            return label+" · "+String(items.count)
        }
    }
}
