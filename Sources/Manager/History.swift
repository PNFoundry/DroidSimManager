import SwiftUI
import Core

var historyTitle: String { tr("Launch history","История запусков") }
var copyReportTitle: String { tr("Copy report","Скопировать отчёт") }
var exportReportTitle: String { tr("Save report…","Сохранить отчёт…") }

extension Outcome {
    var title: String {
        switch self {
        case .ended: return tr("Exited normally","Штатный выход")
        case .stopped: return tr("Stop requested","Остановка по запросу")
        case .failed: return tr("Failed","Сбой")
        case .timedOut: return tr("Startup timeout","Таймаут запуска")
        case .noReadyMarker: return tr("Exited before ready","Выход до готовности")
        case .notStarted: return tr("Did not start","Не запущено")
        }
    }
}

@MainActor
func exportReport(_ text:String) {
    save("PN-DroidSim-\(Int(Date().timeIntervalSince1970)).txt",.plainText) { url in
        Task {
            do {
                try await Task.detached {
                    try text.write(to:url,atomically:true,encoding:.utf8)
                }.value
            } catch { NSApp.presentError(error) }
        }
    }
}

@MainActor @Observable final class History {
#if PN_UI_TEST || PN_HISTORY_TEST || PN_AGENT_TEST
    private static let testFolder = URL(fileURLWithPath:FileManager.default.currentDirectoryPath)
        .appendingPathComponent(".build/history-test").appendingPathComponent(UUID().uuidString)
    private let store = HistoryStore(folder:History.testFolder)
#else
    private let store = HistoryStore()
#endif
    var items: [Attempt] = []
    var message: String?
#if PN_HISTORY_TEST
    var rendered: UUID?
#endif
#if PN_UI_TEST || PN_HISTORY_TEST || PN_AGENT_TEST
    var enabled = true
#else
    var enabled = !UserDefaults.standard.bool(forKey:"disableLaunchHistory") {
        didSet { UserDefaults.standard.set(!enabled,forKey:"disableLaunchHistory") }
    }

#endif
    private func show(_ error:Error) {
        message = tr("History unavailable","История недоступна") + " · " + error.localizedDescription
    }
    func load() async {
        do {
            items = try await store.load()
            Reviews.shared.migrate(items)
            if enabled { Reviews.shared.recordAgentRuns(items) }
            message = nil
        }
        catch { show(error) }
    }
    func add(_ item:Attempt) async {
        guard enabled else { return }
        do {
            items = try await store.append(item)
            if item.isAgent { Reviews.shared.recordAgentRuns([item]) }
            message = nil
        }
        catch { show(error) }
    }
    func clear() async {
        do { try await store.clear(); Reviews.shared.migrate(items); items = []; message = nil }
        catch { show(error) }
    }
}

struct HistoryView: View {
    @Bindable var history: History
    let active: [Session]
    let names:[String:String]
    let back: () -> Void
    @LocalState private var failures = false
    @LocalState private var query = ""
    @LocalState private var confirm = false
    @LocalState private var selection: UUID?
    private var filtered: [Attempt] {
        history.items.filter { attempt in
            (!failures || attempt.needsReview) &&
            (query.isEmpty || attempt.summary.localizedCaseInsensitiveContains(query) || names[attempt.instance]?.localizedCaseInsensitiveContains(query) == true)
        }
    }

    var body: some View {
        let entries = filtered
        let current = entries.first(where: { $0.id == selection }) ?? entries.first
        VStack(alignment:.leading,spacing:10) {
            HStack(spacing:12) {
                Button(action:back) { Label(catalog,systemImage:"chevron.left") }
                    .buttonStyle(.link).keyboardShortcut("[",modifiers:.command)
                Spacer()
                Toggle(tr("Keep history","Вести историю"),isOn:$history.enabled).toggleStyle(.switch)
                Button { confirm = true } label: { Image(systemName:"trash") }
                    .disabled(history.items.isEmpty && history.message == nil)
                    .help(tr("Clear history","Очистить историю"))
            }
            HStack(alignment:.firstTextBaseline) {
                Text(historyTitle).font(.title.bold())
                Text("\(entries.count) / \(history.items.count)").foregroundStyle(.secondary).monospacedDigit()
                Spacer()
                Button { Task { await history.load() } } label: { Image(systemName:"arrow.clockwise") }
                    .help(refresh)
            }
            if let message = history.message {
                Text(message).foregroundStyle(.orange).lineLimit(2).help(message)
            } else if !history.enabled {
                Text(tr("Saving is off. Existing reports remain available.","Запись выключена. Старые отчёты доступны.")).foregroundStyle(.orange)
            } else {
                Text(tr("Last 500 completed attempts. Review technical details before sharing.",
                        "Последние 500 завершённых попыток. Проверьте данные перед передачей."))
                    .font(.callout).foregroundStyle(.secondary)
            }
            if !active.isEmpty {
                let names = active.map { $0.apk.package ?? $0.apk.name }.joined(separator:", ")
                Label(tr("Active sessions","Активные сеансы") + " (\(active.count)) · " + names,systemImage:"play.circle")
                    .font(.callout).lineLimit(1).help(names)
            }
            HStack {
                TextField(tr("Package, mode or signal","Пакет, режим или сигнал"),text:$query)
                    .textFieldStyle(.roundedBorder)
                Toggle(tr("Issues only","Только проблемы"),isOn:$failures)
                Button(tr("Export list","Выгрузить список")) {
                    exportReport(entries.map(\.summary).joined(separator:"\n\n-----------\n\n"))
                }.disabled(entries.isEmpty)
            }
            if let current {
                GeometryReader { area in
                    VStack(alignment:.leading,spacing:8) {
                        ScrollView {
                            LazyVStack(spacing:3) {
                                ForEach(entries) { item in
                                    Button { selection = item.id } label: {
                                        row(item,selected:current.id == item.id)
                                    }.buttonStyle(.plain)
                                }
                            }.padding(4)
                        }
                        .frame(maxWidth:.infinity)
                        .frame(height:max(74,area.size.height * 0.42))
                        .background(Color(nsColor:.controlBackgroundColor),in:RoundedRectangle(cornerRadius:10))
                        HStack {
                            Text(tr("Selected attempt","Выбранная попытка")).font(.headline)
                            Spacer()
                            Button(copyReportTitle) { copyText(current.summary) }
                            Button(exportReportTitle) { exportReport(current.summary) }
                        }
                        ScrollView {
                            if let issue = current.issue {
                                Label(issue.hint(mode:LaunchMode(rawValue:current.mode) ?? .standard, summary:current.summary),systemImage:"exclamationmark.triangle")
                                    .foregroundStyle(.orange).font(.callout).fixedSize(horizontal:false,vertical:true)
                                    .frame(width:max(1,area.size.width-32),alignment:.leading).padding(.top,10)
                            }
                            Text(verbatim:current.summary)
                                .font(.system(.caption,design:.monospaced))
                                .textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                                .frame(width:max(1,area.size.width-32),alignment:.leading).padding(12)
                        }.id(current.id)
                        .frame(maxWidth:.infinity,maxHeight:.infinity)
                        .background(Color(nsColor:.textBackgroundColor),in:RoundedRectangle(cornerRadius:10))
#if PN_HISTORY_TEST
                        .onAppear { history.rendered = current.id }
#endif
                    }.frame(width:area.size.width,height:area.size.height,alignment:.topLeading)
                }
            } else {
                VStack(spacing:10) {
                    Image(systemName:"clock.arrow.circlepath").font(.largeTitle).foregroundStyle(.secondary)
                    if history.items.isEmpty {
                        Text(tr("No completed attempts","Нет завершённых попыток")).font(.headline)
                        Text(tr("Reports appear when a session ends or a launch fails.",
                                "Отчёт появится после завершения сеанса или ошибки запуска."))
                            .foregroundStyle(.secondary)
                    } else {
                        Text(tr("No matches","Ничего не найдено")).font(.headline)
                        Button(tr("Clear filters","Сбросить фильтры")) { query=""; failures=false }
                    }
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading).padding(20)
        .confirmationDialog(tr("Clear all saved launch reports?","Удалить все сохранённые отчёты о запусках?"),
                            isPresented:$confirm,titleVisibility:.visible) {
            Button(tr("Clear history","Очистить историю"),role:.destructive) { Task { await history.clear() } }
            Button(cancel,role:.cancel) {}
        } message: { Text(tr("APK files and Android app data will be kept.","APK и данные приложений сохранятся.")) }
    }

    private func status(_ item:Attempt) -> String {
        if item.issue == .shutdownTimeout { return tr("Shutdown timeout","Таймаут закрытия") }
        if item.outcome == .failed && item.reachedContent { return tr("Failed after opening","Сбой после запуска") }
        if item.summary.contains("issue = nativeCrash") { return tr("Native crash","Нативный сбой") }
        if item.summary.contains("issue = jnaDarwin") { return "JNA · darwin-arm64" }
        if item.summary.contains("issue = library") {
            if item.summary.contains("com.sun.jna.Native.loadNativeDispatchLibrary") {
                return tr("JNA load failure","Ошибка загрузки JNA")
            }
            return tr("Library load failure","Ошибка загрузки библиотеки")
        }
        return item.outcome.title
    }

    private func row(_ item:Attempt,selected:Bool) -> some View {
        HStack(spacing:10) {
            Image(systemName:item.needsReview ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(item.needsReview ? Color.orange : .green)
            VStack(alignment:.leading,spacing:3) {
                Text(item.package).fontWeight(.medium)
                Text([names[item.instance], item.version, item.profile, LaunchMode(rawValue:item.mode)?.title ?? item.mode].compactMap { $0 }.joined(separator:" · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength:6)
            VStack(alignment:.trailing,spacing:3) {
                Text(status(item))
                Text(item.date.formatted(date:.abbreviated,time:.standard)).font(.caption).foregroundStyle(.secondary)
            }.layoutPriority(1)
        }.lineLimit(1).padding(8).frame(maxWidth:.infinity)
            .background(selected ? Color.indigo.opacity(0.18) : .clear,in:RoundedRectangle(cornerRadius:7))
            .contentShape(Rectangle())
    }
}
