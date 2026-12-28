import SwiftUI
import Core
import UniformTypeIdentifiers

@MainActor func exportCSV(_ title:String,_ csv:String) {
    save("PN-\(title)-\(Int(Date().timeIntervalSince1970)).csv",.commaSeparatedText) { url in
        do { try csv.write(to:url,atomically:true,encoding:.utf8) }
        catch { NSApp.presentError(error) }
    }
}

var matrixTitle:String { tr("Compatibility","Совместимость") }

struct MatrixView:View {
    let m:Model
    private var history:History { m.history }
    private func title(_ group:LaunchGroup) -> String {
        if group.mixed { return tr("Mixed results","Нестабильный результат") }
        if group.latest.issue == .unresponsive && group.latest.reachedContent {return ReviewStatus.hung.label}
        if group.runtimeFailures>0 { return tr("Failed after ready","Сбой после запуска") }
        if group.startupFailures>0 { return tr("Startup failed","Ошибка запуска") }
        if group.shutdownWarnings>0 { return tr("Shutdown warning","Проблема остановки") }
        return tr("Ready observed","Запуск подтверждён")
    }
    private func detail(_ g:LaunchGroup) -> String {
        [tr("Ready","Готовность")+" \(g.ready)/\(g.total)",
         tr("Startup errors","Ошибки запуска")+" \(g.startupFailures)",
         tr("Runtime errors","Сбои в работе")+" \(g.runtimeFailures)",
         tr("Stop warnings","Остановка с предупреждением")+" \(g.shutdownWarnings)",
         g.issue?.rawValue].compactMap { $0 }.joined(separator:" · ")
    }
    private func configuration(_ g:LaunchGroup) -> String {
        let a=g.latest
        let source=a.isAgent ? "MCP":tr("Manual","Вручную")
        let settings=a.conditions?.components(separatedBy:" · ").dropFirst().joined(separator:" · ")
        return [source,a.profile,a.mode,settings ?? tr("Earlier report","Старый отчёт")].joined(separator:" · ")
    }
    @AppStorage("pn.journal.scale") private var scale=100
    @LocalState private var tab=0
    @LocalState private var query=""
    @LocalState private var filter:ReviewStatus?
    @LocalState private var editing:ObservationEntry?
    @LocalState private var expanded=Set<UUID>()
    @LocalState private var deletion:ObservationEntry?
    private let reviews=Reviews.shared
    private var size:CGFloat { CGFloat(scale)*0.14 }
    private func app(_ a:Attempt)->APK? {
        m.files.first{ $0.package==a.package && $0.size==a.apkBytes && a.version.hasSuffix(" #"+($0.code ?? "")) }
    }
    private var rows:[ObservationEntry] {
        reviews.entries.filter { item in
            (filter==nil || item.status==filter) && (tab != 2 || item.agent) && (tab != 1 || !item.agent) &&
            (query.isEmpty || [item.appName,item.package,item.version,item.note,item.detail].contains{$0.localizedCaseInsensitiveContains(query)})
        }
    }
    private var groups:[LaunchGroup] {
        LaunchGroup.matrix(history.items).filter { g in
            let a=g.latest
            return query.isEmpty || [app(a)?.name ?? "",a.package,a.version,configuration(g)].contains{$0.localizedCaseInsensitiveContains(query)}
        }
    }
    private var header:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text(matrixTitle).font(.title.bold())
                Spacer()
                Button("A−"){scale=max(80,scale-10)}.disabled(scale<=80)
                Button("\(scale)%"){scale=100}
                Button("A+"){scale=min(150,scale+10)}.disabled(scale>=150)
                Menu(tr("Export","Экспорт")) {
                    Button(tr("Reports · CSV","Отчёты · CSV")){exportCSV("Compatibility",ReportCSV.matrix(groups))}
                    Button(exportReportTitle) {
                        exportReport(groups.map { g in
                            [g.latest.package,g.latest.version,title(g),configuration(g),detail(g)].joined(separator:"\n")
                        }.joined(separator:"\n\n"))
                    }
                    Divider()
                    Button(tr("Journal · CSV","Журнал · CSV")){exportCSV("Journal",reviews.csv(rows))}
                    Button(tr("Journal · JSON","Журнал · JSON")){
                        let values=rows
                        save("PN-Journal.json",.json) { url in
                            do {
                                let encoder=JSONEncoder(); encoder.dateEncodingStrategy = .iso8601;encoder.outputFormatting = .prettyPrinted
                                try encoder.encode(values).write(to:url,options:.atomic)
                            } catch {NSApp.presentError(error)}
                        }
                    }
                }.fixedSize()
            }
            Picker("",selection:$tab) {
                Text(tr("Launch reports","Отчёты запусков")).tag(0)
                Text(tr("My journal","Мой журнал")).tag(1)
                Text("MCP").tag(2)
            }.labelsHidden().pickerStyle(.segmented)
            HStack {
                TextField(tr("Search…","Поиск…"),text:$query)
                if tab != 0 {
                    SidebarMenu(selection:$filter,options:[(nil,tr("All statuses","Все статусы"))]+ReviewStatus.allCases.map{(Optional($0),$0.label)})
                        .frame(width:235)
                }
            }
            Text(tab==0 ? tr("Up to 500 reports. A ready window does not verify functionality.","До 500 отчётов. Готовность окна не гарантирует работу функций."):
                 tr("Newest first. Journal entries survive clearing launch history.","Новые записи сверху. Очистка истории запусков сохраняет журнал.")).foregroundStyle(.secondary)
            if let problem=reviews.problem ?? history.message {Text(problem).foregroundStyle(.orange)}
            if !history.enabled {Text(tr("History recording is off.","Запись истории отключена.")).foregroundStyle(.orange)}
        }
    }
    private func report(_ group:LaunchGroup)->some View {
        let a=group.latest,file=app(a)
        let observations=reviews.entries.filter{group.attemptIDs.contains($0.run)}
        return VStack(alignment:.leading,spacing:7) {
            HStack {
                if let data=file?.icon,let thumb=thumbnail(data,88) {
                    Image(decorative:thumb,scale:2).resizable().scaledToFit().frame(width:40,height:40)
                } else { Image(systemName:"cube").font(.title).foregroundStyle(.indigo) }
                VStack(alignment:.leading) {
                    Text((file?.name ?? a.package)+" · "+a.version).font(.system(size:size,weight:.bold))
                    if file != nil {Text(a.package).font(.system(size:size-2)).foregroundStyle(.secondary)}
                }
                Spacer()
                if !a.isAgent {
                    Button(tr("Add rating…","Добавить оценку…")) {
                        editing=ObservationEntry(a,id:a.id,status:.untested,note:"",name:file?.name ?? a.package)
                    }
                }
            }
            Text(configuration(group)).font(.system(size:size)).foregroundStyle(.secondary)
            if let hash=a.apkSHA256 { Text("SHA-256 · "+hash.prefix(12)+"…").font(.system(size:size)).help(hash) }
            Text(title(group)).font(.system(size:size)).foregroundStyle(group.issue != nil || group.mixed ? Color.orange:.primary)
            Text(detail(group)).font(.system(size:size)).monospacedDigit()
            if observations.isEmpty || observations.first?.run != a.id {
                let latest=ObservationEntry(a,id:a.id,status:.untested,note:"",agent:a.isAgent)
                details(latest,key:a.id)
            }
            ForEach(observations.prefix(3)) { item in entry(item) }
            if observations.count>3 {
                DisclosureGroup(tr("Earlier entries","Ранние записи")+" · \(observations.count-3)") {
                    ForEach(observations.dropFirst(3)) { item in entry(item) }
                }
            }
        }.padding(.vertical,10)
    }
    private func details(_ item:ObservationEntry,key:UUID)->some View {
        let open=expanded.contains(key)
        return VStack(alignment:.leading,spacing:6) {
            Button {
                if open {expanded.remove(key)} else {expanded.insert(key)}
            } label:{
                HStack {
                    Image(systemName:open ? "chevron.down":"chevron.right").frame(width:14)
                    Text(tr("Launch settings","Параметры запуска"))
                    Spacer()
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            if open { LaunchDetails(item:item,size:size).padding(.leading,20) }
        }
    }
    private func entry(_ item:ObservationEntry)->some View {
        VStack(alignment:.leading,spacing:6) {
            Divider()
            if tab != 0 {Text((item.appName.isEmpty ? item.package:item.appName)+" · "+item.version).font(.system(size:size,weight:.bold))}
            HStack {
                Text((item.agent ? "MCP · ":"")+item.status.label).font(.system(size:size,weight:.bold)).foregroundStyle(item.status.color)
                Text(item.stamp).font(.system(size:size)).foregroundStyle(.secondary)
                Spacer()
                if !item.sourceIsAgent {
                    Button {editing=item} label:{Image(systemName:"pencil")}.buttonStyle(.borderless).help(tr("Edit","Изменить"))
                    Button {deletion=item} label:{Image(systemName:"trash")}.buttonStyle(.borderless).help(tr("Delete entry","Удалить запись"))
                }
            }
            if item.agent,let result=item.outcome {
                let info=[item.forcedStop == true ? tr("Forced stop","Принудительная остановка"):result.title,item.issue,
                          item.readyMS.map{"ready \($0) ms"},item.durationMS.map{"total \($0) ms"},item.probe.map{"ctl · "+$0}]
                Text(info.compactMap{$0}.joined(separator:" · ")).font(.system(size:size)).foregroundStyle(.secondary)
            }
            if !item.note.isEmpty { Text(verbatim:item.note).font(.system(size:size)).textSelection(.enabled) }
            details(item,key:item.id)
        }.padding(.vertical,4)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            header
            if tab==0 {
                List(groups) { g in report(g) }.listStyle(.plain)
                    .overlay { if groups.isEmpty {ContentUnavailableView(tr("No reports","Нет отчётов"),systemImage:"chart.bar.xaxis")} }
            } else {
                ScrollViewReader { proxy in
                    List(rows) { row in entry(row).id(row.id) }.listStyle(.plain)
                        .overlay { if rows.isEmpty {ContentUnavailableView(tr("No entries","Нет записей"),systemImage:"book")} }
                        .task {
                            if let id=m.focusReview { await Task.yield();proxy.scrollTo(id,anchor:.top);m.focusReview=nil }
                        }
                }
            }
        }.padding(18)
        .onAppear { if m.focusReview != nil {tab=1} }
        .sheet(item:$editing){ EntryEditor(value:$0) }
        .confirmationDialog(tr("Delete this journal entry?","Удалить запись журнала?"),isPresented:Binding(get:{deletion != nil},set:{if !$0 {deletion=nil}}),titleVisibility:.visible,presenting:deletion) { item in
            Button(tr("Delete","Удалить"),role:.destructive){ reviews.delete(item.id) }
            Button(cancel,role:.cancel){}
        } message:{ item in Text(item.package+" · "+item.stamp) }
    }
}

private struct LaunchDetails:View {
    let item:ObservationEntry
    let size:CGFloat
    private func line(_ name:String,_ text:String)->some View {
        HStack(alignment:.firstTextBaseline,spacing:10) {
            Text(name).font(.system(size:size)).foregroundStyle(.secondary)
            Text(verbatim:text.isEmpty ? "—":text).font(.system(size:size)).textSelection(.enabled)
                .fixedSize(horizontal:false,vertical:true)
        }
    }
    var body:some View {
        let parts=item.conditions.components(separatedBy:" · ")
        let flags=parts.dropFirst(3)
        let requested=item.requestedActivity ?? parts.dropFirst(2).first ?? "—"
        VStack(alignment:.leading,spacing:5) {
            line(tr("Source","Источник"),item.sourceIsAgent ? "MCP":tr("Manual","Вручную"))
            line(tr("Instance","Экземпляр"),item.instance)
            line(tr("Profile","Профиль"),item.profile)
            line(tr("Mode","Режим"),LaunchMode(rawValue:item.mode)?.title ?? item.mode)
            line(tr("Requested Activity","Выбор Activity"),requested=="auto" ? tr("Automatic","Автоматически"):requested)
            line(tr("Observed Activity","Запущенная Activity"),item.observedActivity ?? tr("Unknown","Нет данных"))
            line(tr("Renderer","Отрисовка"),item.renderer.replacingOccurrences(of:"renderer = ",with:""))
            if !flags.isEmpty {
                line(tr("Audio","Звук"),flags.contains("mute") ? tr("Muted","Отключён"):tr("Enabled","Включён"))
                line(tr("Permissions","Разрешения"),flags.contains("deny-all") ? tr("Deny all","Отклонять все"):tr("Default","По умолчанию"))
                line(tr("Fixed window","Фиксированное окно"),yes(flags.contains("fixed")))
                line(tr("Theme sync","Синхронизация темы"),yes(flags.contains("theme")))
                line(tr("Notifications","Уведомления"),yes(flags.contains("notify")))
            }
            line(tr("Manager","Менеджер"),item.manager)
            line(tr("Tools","Инструменты"),parts.dropFirst().first ?? "—")
            if let sha=item.sha {line("SHA-256",sha)}
        }
    }
    private func yes(_ value:Bool)->String {value ? tr("Yes","Да"):tr("No","Нет")}
}

struct EntryEditor:View {
    @LocalState var value:ObservationEntry
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Text(value.package+" · "+value.version).font(.headline)
            Text(tr("Launch settings","Параметры запуска")).font(.headline)
            ScrollView {
                LaunchDetails(item:value,size:13).frame(maxWidth:.infinity,alignment:.leading)
            }.frame(height:245)
            Divider()
            LabeledContent(tr("Status","Статус")) {
                SidebarMenu(selection:$value.status,options:ReviewStatus.allCases.map{($0,$0.label)})
            }
            TextField(tr("Comment","Комментарий"),text:$value.note,axis:.vertical).lineLimit(1...5)
            Text(tr("Local journal. Do not include secrets.","Локальный журнал. Не указывайте секретные данные.")).font(.caption)
            if let problem=Reviews.shared.problem {Text(problem).foregroundStyle(.orange)}
            HStack {
                Button(cancel){dismiss()};Spacer()
                Text("\(value.note.count)/2048").font(.caption)
                Button(tr("Save","Сохранить")) {if Reviews.shared.save(value){dismiss()}}
                    .disabled(value.note.count>2048 || (value.status == .note && value.note.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty))
                    .keyboardShortcut(.defaultAction)
            }
        }.frame(width:490).padding()
    }
}
