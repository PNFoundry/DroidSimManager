import SwiftUI
import Core
import UniformTypeIdentifiers

@MainActor final class Delegate: NSObject, NSApplicationDelegate {
    let model = Model()
    private var appearanceObservation:NSKeyValueObservation?
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps:true)
        appearanceObservation=NSApp.observe(\.effectiveAppearance,options:[.initial,.new]) { [weak self] _,_ in
            Task { @MainActor in
                guard let m=self?.model else { return }
                let dark=NSApp.effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
                guard m.dark != dark else { return }
                m.dark=dark
                for s in m.sessions { s.updateTheme() }
            }
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    private var quitting = false
    private var ready = false
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if ready { return .terminateNow }
        if !quitting {
            quitting = true
            model.closing = true
            Task {
                await model.shutdown()
                ready = true
                sender.terminate(nil)
            }
        }
        // Keep the main run loop available to the shutdown tasks.
        return .terminateCancel
    }
}

@main struct PN: App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    var body: some Scene {
        Window(ProductInfo.title, id:"pn") {
            Root(m:delegate.model)
                .safeAreaInset(edge:.top) {
                    if Bundle.main.bundleURL.path.hasPrefix("/Volumes/"),
                       (try? Bundle.main.bundleURL.resourceValues(forKeys:[.volumeIsReadOnlyKey]).volumeIsReadOnly)==true {
                        Label(tr("Running from a read-only volume. Copy the app to Applications and reopen it there before setting up MCP.",
                                 "Запуск с диска только для чтения. Перед настройкой MCP скопируйте приложение в «Программы» и откройте оттуда."),
                              systemImage:"externaldrive.badge.exclamationmark")
                            .padding(8).frame(maxWidth:.infinity).background(.orange.opacity(0.15))
                    }
                }
                .environment(\.locale,InterfaceLanguage.shared.locale)
                .frame(minWidth:870,minHeight:560)
                .tint(.indigo)
                .disabled(delegate.model.closing || delegate.model.servicing)
        }.windowStyle(.hiddenTitleBar).defaultSize(width:1060,height:690)
        .commands {
            CommandGroup(replacing:.appInfo) {
                Button(tr("About PN: DroidSim Manager","О программе PN: DroidSim Manager")) {
                    AboutPanel.shared.show()
                }
                Button(tr("Releases on GitHub…","История версий на GitHub…")) {
                    NSWorkspace.shared.open(URL(string:"https://github.com/PNFoundry/DroidSimManager/releases")!)
                }
            }
            CommandMenu(tr("Developer tools","Инструменты разработчика")) {
                Button(tr("Test Mac playback","Проверить плеер Mac")) { delegate.model.page = "player" }
                Button(tr("Test Mac browser","Проверить браузер Mac")) { delegate.model.page = "browser" }
            }
            CommandGroup(after:.newItem) {
                Button(tr("Open APK…","Открыть APK…")) {
                    delegate.model.chooseAPK()
                }.keyboardShortcut("o")
                Button(tr("Inspect APK…","Исследовать APK…")) {
                    guard !delegate.model.setupRunning,!delegate.model.servicing else { return }
                    delegate.model.page = "inspector"
                    delegate.model.inspector.choose()
                }.keyboardShortcut("o",modifiers:[.command,.shift])
            }
        }
    }
}
var catalog: String { tr("Applications","Приложения") }
var toolsTitle: String { tr("Dependencies","Компоненты") }
var choose: String { tr("Choose folder","Выбрать папку") }
var refresh: String { tr("Refresh","Обновить") }
var cancel: String { tr("Cancel","Отмена") }
var launch: String { tr("Launch","Запустить") }
var stopTitle: String { tr("Stop","Остановить") }
func copyText(_ value:String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(value,forType:.string)
}
func save(_ name:String,_ type:UTType,handler:@escaping (URL)->Void) {
    let p = NSSavePanel()
    p.allowedContentTypes = [type]
    p.nameFieldStringValue = name
    p.begin { if $0 == .OK, let url = p.url { handler(url) } }
}

extension Phase {
    var title: String {
        switch self {
        case .running: return tr("Running","Запущено")
        case .starting: return tr("Starting…","Запуск…")
        case .stopping: return tr("Stopping…","Остановка…")
        case .stopped: return tr("Stopped","Остановлено")
        case .failed(let n):
            switch n {
            case 1: return tr("App crashed","Аварийный выход")
            case 2: return tr("Launch failed","Ошибка запуска")
            case 3: return "ANR"
            default: return tr("Error","Ошибка") + " \(n)"
            }
        }
    }
    var color: Color {
        switch self {
        case .running: .green
        case .failed: .red
        case .stopped: .secondary
        default: .orange
        }
    }
}

struct Root: View {
    @AppStorage("pn.interfaceTheme") private var theme="system"
    @Bindable var m: Model
    @AppStorage("catalogRefreshSeconds") private var seconds = 10
    @LocalState private var sidebarWidth:CGFloat = 204
    @LocalState private var columns: NavigationSplitViewVisibility = .all
    var body: some View {
        NavigationSplitView(columnVisibility:$columns) {
            List(selection:$m.page) {
                SidebarDestination("catalog",catalog,"square.grid.2x2").tag("catalog")
                SidebarDestination("media",mediaTitle,"internaldrive").tag("media")
                SidebarDestination("inspector","APK Inspector","doc.text.magnifyingglass").tag("inspector")
                SidebarDestination("history",historyTitle,"clock.arrow.circlepath").tag("history")
                SidebarDestination("tools",toolsTitle,"wrench.and.screwdriver").tag("tools")
                SidebarDestination("matrix",matrixTitle,"chart.bar.xaxis").tag("matrix")
                SidebarDestination("mcp",m.agent.sidebar,"point.3.connected.trianglepath.dotted").tag("mcp")
                SidebarDestination("feedback",feedbackTitle,"bubble.left.and.bubble.right").tag("feedback")
                if !m.sessions.isEmpty {
                    Section(tr("Sessions","Сеансы")) {
                        ForEach(m.sessions) { s in
                            HStack {
                                Circle().fill(s.phase.color).frame(width:8,height:8)
                                VStack(alignment:.leading) {
                                    Text(s.apk.name).lineLimit(1)
                                    Text(s.instanceLabel).font(.caption2).foregroundStyle(.secondary)
                                        .lineLimit(1).truncationMode(.middle).help(s.instanceLabel)
                                }
                            }.tag(s.id)
                        }
                    }
                }
            }
            .disabled(m.setupRunning)
            .background {
                GeometryReader { sidebar in
                    Color.clear.onChange(of:sidebar.size.width) { _,width in
                        // Only remember user resizing, never an intermediate collapse width.
                        if (170...260).contains(width), NSApp.currentEvent?.type == .leftMouseDragged {
                            sidebarWidth = width
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min:170,ideal:sidebarWidth,max:260)
            .safeAreaInset(edge:.bottom) {
                VStack(alignment:.leading,spacing:9) {
                    ResourcesPanel(m:m)
                    LanguagePicker()
                    HStack(spacing:6) {
                        Image(systemName:"circle.lefthalf.filled")
                        SidebarMenu(selection:$theme,options:[("system",tr("System","Системная")),("light",tr("Light","Светлая")),("dark",tr("Dark","Тёмная"))])
                    }.help(tr("Manager theme","Тема менеджера"))
                    Divider()
                    HStack {
                        Image(systemName:"square.stack.3d.up.fill").font(.title2).foregroundStyle(.indigo)
                        VStack(alignment:.leading) {
                            BetaName(name:"PN: DroidSim").font(.callout)
                            Text("v"+ProductInfo.version).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                }.padding(12)
            }
        } detail: {
            // Keep each page inside the window even when AppKit asks for a
            // split pane's minimum height with an unconstrained text width.
            GeometryReader { pane in
                Group {
                    if m.page == "player" || m.page == "browser" {
                        VStack(alignment:.leading,spacing:0) {
                            Button { m.page = "catalog"; columns = .all } label: { Label(catalog,systemImage:"chevron.left") }
                                .buttonStyle(.link).keyboardShortcut("[",modifiers:.command).padding(.leading,20).padding(.top,12)
                            if m.page == "player" { PlayerPane() } else { BrowserPane() }
                        }
                    }
                    else if m.page == "media" { StorageView(m:m).id(m.storageRoot.path) }
                    else if m.page == "matrix" { MatrixView(m:m).task { await m.history.load() } }
                    else if m.page == "mcp" { AgentPanel(model:m, access:m.agent) }
                    else if m.page == "feedback" { FeedbackView() }
                    else if m.page == "tools" { Dependencies(m:m) }
                    else if m.page == "inspector" { InspectorView(model:m.inspector,m:m) }
                    else if m.page == "history" {
                        HistoryView(history:m.history,active:m.sessions.filter { $0.phase.active },names:m.instanceNames) {
                            columns = .all
                            m.page = "catalog"
                        }
                        .task { await m.history.load() }
                    }
                    else if let s = m.sessions.first(where:{ $0.id == m.page }) {
                        Control(s:s,m:m,back:{ columns = .all; m.page = "catalog" },
                                showHistory:{ m.page = "history" }).id(ObjectIdentifier(s))
                    } else { Library(m:m) }
                }
                .frame(width:pane.size.width,height:pane.size.height,alignment:.topLeading)
            }
        }
        .toolbar { ToolbarItem(placement:.principal) { BetaName(name:"PN: DroidSim Manager") } }
        .sheet(item:$m.launchOptions) { apk in
            LaunchOptions(m:m, file:apk, previous:m.sessions.first { $0.id == m.page && $0.apk.id == apk.id })
        }
        .onChange(of:m.page) { _,page in
            if page == "history" || m.sessions.contains(where:{ $0.id == page }) { columns = .all }
        }
        // Resolve System explicitly. Returning a nil preference after a forced
        // appearance can leave the split view and its text in different schemes.
        .preferredColorScheme(theme=="system" ? (m.dark ? .dark : .light) : (theme=="dark" ? .dark : .light))
        .sheet(item:$m.incoming,onDismiss:{
            if let file=m.afterChooser {
                m.afterChooser=nil
                m.launchOptions=file
            }
        }) { item in APKActions(m:m,item:item) }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in
            if !m.components.isEmpty { m.validateEnvironment() }
        }
        .onOpenURL { url in m.receive(url) }
        .onChange(of:m.canContinueAPK) { _,ready in
            if ready, m.page=="tools", let url=m.awaitingTools { m.receive(url,preferred:"launch") }
        }
        .task {
#if PN_HISTORY_TEST
            await historyCheck(m)
#elseif PN_UI_TEST
            await smoke(m, since: .now)
#else
#if PN_AGENT_TEST
            await agentSmoke(m)
#else
            UserDefaults.standard.removeObject(forKey:"pn.media.folder")
            await m.history.load()
            await m.check()
#endif
#endif
        }
        .task(id:seconds) {
#if !PN_UI_TEST && !PN_HISTORY_TEST && !PN_AGENT_TEST
            guard (1...CatalogInterval.maximum).contains(seconds) else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for:.seconds(seconds)) } catch { return }
                if !Task.isCancelled && !m.checking { m.refresh(false) }
            }
#endif
        }
        .alert(tr("Could not complete the operation","Не удалось выполнить операцию"),
               isPresented:Binding(get:{ m.notice != nil },set:{ if !$0 { m.notice = nil } })) {
            Button("OK") { m.notice = nil }
        } message: { Text(m.notice ?? "") }
    }
}
// Scope the always-grabbable scrollbar to the catalog. Keep native wheel and trackpad input.
private struct CatalogScroller: NSViewRepresentable {
    final class Anchor: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let scroll = enclosingScrollView else { return }
            scroll.identifier = NSUserInterfaceItemIdentifier("pn.catalog.scroll")
            scroll.hasVerticalScroller = true
            scroll.scrollerStyle = .legacy
            scroll.autohidesScrollers = false
        }
    }
    func makeNSView(context:Context) -> Anchor { Anchor() }
    func updateNSView(_ view:Anchor,context:Context) {}
}

struct Library: View {
    @Bindable var m: Model
    @LocalState private var query = ""
    @AppStorage("catalogSort") private var sort = 0
    @AppStorage("catalogReverse") private var reverse = false
    @AppStorage("catalogPinActive") private var pinActive = true
    private var sortLabels:[String] {
        [tr("App name","Название приложения"),tr("Size","Размер"),"",tr("Last launch","Последний запуск"),
         tr("Date added","Дата добавления"),tr("Date modified","Дата изменения"),tr("Session status","Статус запуска")]
    }
    @LocalState private var target = false
    var entries: [APK] {
        let visible = m.files.filter { $0.matches(query) }
        if sort == 3 {
            return RecentLaunches(history:m.history.items, sessions:m.sessions.map { ($0.apk.id,$0.lastStart,$0.phase.active) })
                .ordered(visible,named:m.instances.entries,pin:pinActive,reverse:reverse)
        }
        return CatalogOrder.sorted(visible,by:sort,phases:m.sessions.map { ($0.apk.id,$0.phase) },pin:pinActive,reverse:reverse,history:m.history.items)

    }
    var body: some View {
        VStack(alignment:.leading,spacing:18) {
            HStack {
                Text(catalog).font(.largeTitle.bold())
                if m.scanning || m.checking { ProgressView().controlSize(.small) }
                Spacer()
                if m.folder != nil {
                    Button(action:m.chooseAPK) { Label(tr("Open APK…","Открыть APK…"),systemImage:"shippingbox") }
                    Button(action:m.choose) { Label(choose,systemImage:"folder") }
                    Button { m.refresh() } label: { Image(systemName:"arrow.clockwise") }
                        .help(refresh).keyboardShortcut("r")
                        .contextMenu { Button(tr("Rebuild APK metadata","Разобрать APK заново")) { m.refresh(rebuild:true) } }
                    IntervalMenu()
                }
            }
            CompatibilityNotice()
            if let folder = m.folder {
                Button { NSWorkspace.shared.open(folder) } label: {
                    Label(folder.path,systemImage:"folder.fill").lineLimit(1).truncationMode(.middle)
                }.buttonStyle(.link)
                HStack {
                    Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                    TextField(tr("Search apps or packages","Поиск по названию или пакету"),text:$query).textFieldStyle(.plain)
                    Menu {
                        Picker(tr("Sort by","Сортировка"),selection:$sort) {
                            ForEach(sortLabels.indices.filter { $0 != 2 },id:\.self) { Text(sortLabels[$0]).tag($0) }
                        }.pickerStyle(.inline)
                        Divider()
                        Toggle(tr("Reverse order","Обратный порядок"),isOn:$reverse)
                        Toggle(tr("Running first","Сначала запущенные"),isOn:$pinActive)
                    } label: {
                        Label(sortLabels.indices.contains(sort) ? sortLabels[sort] : sortLabels[0],systemImage:"arrow.up.arrow.down")
                    }.frame(width:194)
                    Picker(tr("Profile","Профиль"),selection:$m.profile) {
                        ForEach(m.profiles,id:\.self) { Text($0).tag($0) }
                    }.frame(width:190)
                }.padding(10).background(.quaternary.opacity(0.55),in:RoundedRectangle(cornerRadius:10))
                let visible = entries
                ScrollView {
                    LazyVStack(spacing:10) {
                        ForEach(visible) { file in row(file) }
                    }
                    .padding(.trailing,NSScroller.scrollerWidth(for:.regular,scrollerStyle:.legacy) + 3)
                    .background(CatalogScroller().allowsHitTesting(false))
                }.scrollIndicators(.visible).scrollBounceBehavior(.basedOnSize)
                .frame(maxWidth:.infinity,maxHeight:.infinity)
                .overlay {
                    if visible.isEmpty && !m.scanning {
                        if query.isEmpty { FirstSteps(m:m) }
                        else { ContentUnavailableView(tr("No results","Ничего не найдено"),systemImage:"shippingbox") }
                    }
                }
                .contentShape(Rectangle())
            } else {
                FirstSteps(m:m)
            }
            Divider()
            HStack {
                Circle().fill(m.engine != nil ? Color.green : .orange).frame(width:8,height:8)
                Text(m.checking ? tr("Checking tools…","Проверка…") : m.engine == nil ? tr("Setup required","Нужна настройка") : tr("apksim ready","apksim готов"))
                Spacer()
                Text(tr("Trusted APKs only · No VM isolation","Только доверенные APK · Без изоляции ВМ"))
            }.font(.caption).foregroundStyle(.secondary)
        }.padding(24)
        .onAppear { if sort==2 { sort=0 } }
        .overlay { if target { RoundedRectangle(cornerRadius:10).stroke(.indigo,lineWidth:3) } }
        .dropDestination(for:URL.self) { urls,_ in m.dropAPKs(urls) } isTargeted: { target = $0 }
    }
    private func dates(_ file:APK) -> Text {
        guard sort==4 || sort==5 else { return Text("") }
        func day(_ date:Date?) -> String {
            date?.formatted(.dateTime.day(.twoDigits).month(.twoDigits).year().locale(InterfaceLanguage.shared.locale)) ?? "—"
        }
        let added=Text(tr("Added: ","Добавлен: ")+day(file.added))
        let modified=Text(tr("Modified: ","Изменён: ")+day(file.modified))
        return Text("  │  ")+(sort==4 ? added:modified).bold()+Text("  ·  ")+(sort==4 ? modified:added)
    }
    func row(_ f:APK) -> some View {
        let report = Compatibility(f,history:m.history.items)
        let session = m.session(f)
        let active = session?.phase.active == true
        let live = m.sessions.filter { $0.apk.id == f.id && $0.phase.active }
        let duplicate = f.package != nil && m.files.contains { $0.id != f.id && $0.package == f.package }
        return HStack(spacing:10) {
            if let data = f.icon, let thumb = thumbnail(data,104) {
                Image(nsImage:NSImage(cgImage:thumb,size:.zero)).resizable().scaledToFit().frame(width:52,height:52)
            } else {
                Image(systemName:"cube").font(.title).foregroundStyle(.indigo)
                    .frame(width:52,height:52).background(.indigo.opacity(0.1),in:RoundedRectangle(cornerRadius:12))
            }
            VStack(alignment:.leading,spacing:5) {
                Text(f.name).font(.headline)
                if let newer=f.newer(in:m.files) {
                    Label([tr("Newer in folder","Новее в папке")," · ",(newer.version ?? "")," #",(newer.code ?? "")].joined(),systemImage:"arrow.up.circle")
                        .font(.caption).foregroundStyle(.blue).help(newer.url.lastPathComponent)
                }
                if f.intelOnly {
                    Label(tr("Intel only · get arm64-v8a","Intel · нужен arm64-v8a"),systemImage:"exclamationmark.triangle")
                        .foregroundStyle(.orange).font(.caption.weight(.medium)).help(LaunchIssue.abi.hint)
                }
                CatalogStatus(m:m,file:f,report:report)
                if f.label != nil { Text(f.url.lastPathComponent).foregroundStyle(.secondary) }
                if let pkg = f.package { Text(pkg).font(.system(.caption,design:.monospaced)) }
                let details=Text([f.version, f.code.map { "#"+$0 }, f.minSDK.map { "API "+$0+"+" }, f.abi,
                      ByteCountFormatter.string(fromByteCount:Int64(f.size),countStyle:.file)].compactMap{$0}.joined(separator:"  ·  "))
                (details + dates(f)).foregroundStyle(.secondary).font(.caption)
                    .lineLimit(sort==4 || sort==5 ? nil : 1).fixedSize(horizontal:false,vertical:true)
            }.lineLimit(1).textSelection(.enabled)
            Spacer(minLength:0)
            VStack(alignment:.trailing,spacing:4) {
                Text(live.count > 1 ? tr("Running · ","Активны · ") + String(live.count) : session?.status ?? Phase.stopped.title)
                    .foregroundStyle(session?.phase.color ?? .secondary)
                if f.hasActivities == false {
                    Text(tr("No Activity","Нет Activity")).foregroundStyle(.orange)
                } else if duplicate {
                    Text(tr("Shared package","Общий пакет")).foregroundStyle(.orange)
                }
                if let session, active { Text(session.profile).lineLimit(1) }
                else { Text(f.installed.map { $0 ? tr("Installed","Установлено") : tr("Not installed","Не установлено") } ?? "—")
                    .help(tr("Main instance","Основной экземпляр")).foregroundStyle(.secondary) }
            }.font(.caption)
            Button { m.inspect(f.url) } label: { Image(systemName:"doc.text.magnifyingglass") }.help("APK Inspector")
            Button { m.launchOptions = f } label: { Image(systemName:"slider.horizontal.3") }
                .help(tr("Launch options","Параметры запуска")).disabled(m.checking)
            LaunchButton(m:m,file:f,live:live,duplicate:duplicate)
        }.padding(16).background(.background,in:RoundedRectangle(cornerRadius:14))
        .overlay(RoundedRectangle(cornerRadius:14).stroke(.quaternary))
    }
}

typealias LocalState<T> = SwiftUI.State<T>

struct LaunchOptions: View {
    @Bindable var m: Model
    let file: APK
    let previous: Session?
    @Environment(\.dismiss) private var dismiss
    @LocalState private var mode = LaunchMode.standard
    @LocalState private var choice = InstanceChoice.main
    @LocalState private var profile = "phone"
    @LocalState private var newID = UUID()
    @LocalState private var name = ""
    @LocalState private var host = HostOptions()
    @LocalState private var expandHost = false
    @LocalState private var activity = ""
    @LocalState private var configured = false

    private var preferMain:Bool? { UserDefaults.standard.object(forKey:"pn.main."+file.separateID) as? Bool }
    private var entries:[NamedInstance] { m.instances.list(file) }
    private var selected:APK {
        var result=file.primary
        switch choice {
        case .main: break
        case .path: result.separateData=true
        case .named(let id): result.named=entry(id)
        case .create: result.named=entry(newID)
        }
        return result
    }
    private func entry(_ id:UUID) -> NamedInstance {
        NamedInstance(id:id,name:name,profile:profile,mode:mode,activity:activity.isEmpty ? nil : activity)
    }
    private var busy:Bool {
        let id=selected.instance
        return m.sessions.contains { $0.id == id && ($0.phase.active || $0.resetting) }
    }
    private var valid:Bool {
        configured && !busy && !m.checking && file.hasActivities != false && m.profiles.contains(profile)
            && (selected.named.map { m.instances.readable && $0.allowed(in:entries) } ?? true)
    }
    private func configure() {
        let id=selected.instance
        let saved=entries.first { $0.id == selected.named?.id }
        let source=previous?.id == id ? previous : nil
        profile=source?.profile ?? saved?.profile ?? m.profile
        mode=source?.mode ?? saved?.mode ?? .standard
        let screen=source?.activity ?? saved?.activity ?? ""
        activity=file.activities.contains(screen) ? screen : ""
        name=saved?.name ?? ""
        host=HostOptions.load(id)
    }

    private var instanceOptions:[(InstanceChoice,String)] {
        var options:[(InstanceChoice,String)]=[
            (.main,tr("Main · shared package","Основной · общий пакет")),
            (.path,tr("Separate data for this APK path","Отдельные данные для этого пути APK"))]
        for entry in entries { options.append((.named(entry.id),entry.name+" · "+entry.profile)) }
        options.append((.create,tr("+ New instance","+ Новый экземпляр")))
        return options
    }

    private var instanceControls:some View {
        VStack(alignment:.leading,spacing:9) {
            LabeledContent(tr("Instance","Экземпляр")) {
                SidebarMenu(selection:$choice,options:instanceOptions)
            }
            if selected.named != nil {
                TextField(tr("Instance name","Имя экземпляра"),text:$name).textFieldStyle(.roundedBorder)
                if !m.instances.readable {
                    Text(tr("Saved instances could not be read.","Не удалось прочитать список экземпляров.")).foregroundStyle(.orange)
                } else if selected.named?.allowed(in:entries) == false {
                    Text(tr("Choose a unique name, 1–40 characters.","Укажите уникальное имя длиной от 1 до 40 символов."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            LabeledContent(tr("Profile","Профиль")) {
                SidebarMenu(selection:$profile,options:m.profiles.map{($0,$0)} + (m.profiles.contains(profile) ? []:[(profile,profile+" —")]))
            }
            if busy {
                Text(tr("Instance busy. Choose + New instance to run another window.",
                        "Экземпляр занят. Выберите «+ Новый экземпляр» для запуска второго окна.")).foregroundStyle(.orange)
            } else if !m.profiles.contains(profile) {
                Text(tr("Choose an available profile.","Выберите доступный профиль.")).foregroundStyle(.orange)
            } else {
                Text(choice == .main ?
                     tr("Builds of the same package share one installation and data. A launch can update that installation.",
                        "Общие данные для сборок одного пакета. Запуск может обновить установленную сборку.") :
                     tr("Separate data. Switching the profile can change the layout. Use trusted builds only.",
                        "Данные хранятся отдельно. Смена профиля может изменить интерфейс. Используйте доверенные сборки."))
                    .foregroundStyle(.secondary)
            }
        }.fixedSize(horizontal:false,vertical:true)
    }

    var body: some View {
        let report = Compatibility(file,history:m.history.items)
        VStack(alignment:.leading,spacing:0) {
            VStack(alignment:.leading,spacing:6) {
                Text(tr("Launch options","Параметры запуска")).font(.title2.bold())
                Text(file.url.lastPathComponent).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
            }.padding(.horizontal,22).padding(.vertical,16)
            Divider()
            ScrollView {
                VStack(alignment:.leading,spacing:15) {
                    instanceControls
                    Toggle(tr("Fixed window","Фиксированное окно"),isOn:Binding(get:{ host.fixedSize == true },set:{ host.fixedSize=$0 }))
                    Text(tr("If maximizing Phone closes the app, try a fixed window or Foldable. Avoid full screen on affected profiles.",
                            "Если при разворачивании Phone приложение закрывается, попробуйте фиксированное окно или Foldable. Избегайте полного экрана на проблемных профилях."))
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                    CompatibilityNotice()
                    if file.intelOnly {
                        Label(LaunchIssue.abi.hint,systemImage:"exclamationmark.triangle")
                            .foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)
                    }
                    if report.failures > 0 {
                        Text(report.label).font(.headline).foregroundStyle(.orange)
                        Text(tr("Recorded locally for this package, version code and size. Results may differ by profile or settings.",
                                "По истории пакета с этим кодом версии и размером. Результат может зависеть от профиля и настроек."))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    if !file.markers.isEmpty {
                        Text(tr("References in APK · ","Упоминания в APK · ") + file.markers.joined(separator:" · "))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    LabeledContent(tr("Mode","Режим")) {
                        SidebarMenu(selection:$mode,options:LaunchMode.allCases.map{($0,$0.title)})
                    }
                    Text(tr("30 s extends the Android main-thread timeout. Software graphics can help with rendering problems.",
                            "30 с — время ожидания главного потока Android. Программная графика может помочь при проблемах с отрисовкой."))
                        .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                    if file.hasActivities == false {
                        Text(tr("The manifest declares no Activity. Use a build with a screen.",
                                "В манифесте нет Activity. Нужна сборка с экраном.")).foregroundStyle(.orange)
                    } else if !file.activities.isEmpty {
                        LabeledContent("Activity") {
                            SidebarMenu(selection:$activity,options:[("",tr("Automatic","Автоматически"))]+file.activities.map{($0,$0)})
                        }
                    }

                    DisclosureGroup(tr("Mac integration","Интеграция с Mac"),isExpanded:$expandHost) {
                        VStack(alignment:.leading,spacing:6) {
                            Toggle(tr("Mute audio","Отключить звук"),isOn:$host.muted)
                            Toggle(tr("Follow Mac appearance (may recreate Activity)","Тема Mac (может пересоздать Activity)"),isOn:$host.syncAppearance)
                            Toggle(tr("Deny all Android runtime permissions","Отклонять все запросы разрешений Android"),isOn:$host.denyAll)
                            Toggle(tr("Desktop notifications for this launch only","Уведомления на Mac только для этого запуска"),isOn:$host.notify)
                                .disabled(host.denyAll)
                                .onChange(of:host.denyAll) { _,deny in if deny { host.notify = false } }
                            Text(tr("Notifications may expose private text. Other switches are remembered per instance. Use only trusted apps.",
                                    "Уведомления могут раскрыть личный текст. Остальные настройки сохраняются для экземпляра. Только для доверенных APK."))
                                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                        }.padding(.top,6)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,22).padding(.vertical,14)
            }
            Divider()
            HStack {
                Spacer()
                Button(cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(launch) {
                    let apk=selected
                    if choice == .main || choice == .path { UserDefaults.standard.set(choice == .main,forKey:"pn.main."+file.separateID) }
                    dismiss()
                    m.launch(apk,mode:mode,activity:activity.isEmpty ? nil : activity,host:host,profileOverride:profile)
                }.keyboardShortcut(.defaultAction).disabled(!valid)
            }.padding(.horizontal,22).padding(.vertical,16)
        }.frame(width:540,height:472)
#if PN_HISTORY_TEST
        .onChange(of:m.testExpandHost) { _,value in expandHost=value }
#endif
        .onAppear {
            guard !configured else { return }
            configured = true
            if let entry = file.named {
                choice = entry.name.isEmpty ? .create : .named(entry.id)
            } else {
                let multiple=file.package != nil && m.files.contains { $0.id != file.id && $0.package==file.package }
                choice = file.separateData || (previous==nil && !(preferMain ?? !multiple)) ? .path : .main
            }
            configure()
        }
        .onChange(of:choice) { _,_ in configure() }
    }
}

private var feedbackTitle:String { tr("Feedback","Обратная связь") }

private struct FeedbackView:View {
    private let email="support@pnfoundry.com"
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            Text(feedbackTitle).font(.title.bold())
            Form {
                Section(tr("Manager issues and suggestions","Ошибки менеджера и предложения")) {
                    Link(destination:URL(string:"https://github.com/PNFoundry/DroidSimManager/issues")!) {
                        Label(tr("Open GitHub Issues","Открыть GitHub Issues"),systemImage:"ladybug")
                    }
                    Text(tr("If one APK fails to launch, it may be incompatible with the engine. Record it in Compatibility. Report it here if Manager itself crashes, shows an incorrect status or a previously working launch breaks after a Manager update.",
                            "Если отдельный APK не запускается, причина может быть в ограничениях движка. Отметьте это в «Совместимости». Создайте issue, если падает сам менеджер, он неверно показывает статус или запуск перестал работать после обновления менеджера."))
                        .fixedSize(horizontal:false,vertical:true)
                }
                Section("Telegram") {
                    Link(destination:URL(string:"https://t.me/pnfoundry/2")!) {
                        Label(tr("Open PNFoundry in Telegram","Открыть PNFoundry в Telegram"),systemImage:"paperplane")
                    }
                }
                Section(tr("Email support","Почта поддержки")) {
                    HStack {
                        Link(destination:URL(string:"mailto:"+email)!) {
                            Label(email,systemImage:"envelope")
                        }
                        Spacer()
                        Button { copyText(email) } label:{
                            Label(tr("Copy address","Скопировать адрес"),systemImage:"doc.on.doc")
                        }
                    }
                }
                Section(tr("What to include","Что приложить к сообщению")) {
                    Text(tr("Include the Manager and macOS versions, steps to reproduce, what you expected and what happened.",
                            "Укажите версии менеджера и macOS, шаги для повторения ошибки, ожидаемый и фактический результат."))
                    Text(tr("Attach a screenshot and the relevant error lines from Manager logs or the report in Launch history.",
                            "Приложите скриншот и строки с ошибкой из логов менеджера или отчёта в «Истории запусков»."))
                    Label(tr("Redact personal data, private paths, passwords and tokens in both logs and screenshots before sharing.",
                             "Перед отправкой скройте в логах и на скриншотах личные данные, пути к личным файлам, пароли и токены."),systemImage:"lock.shield")
                        .foregroundStyle(.secondary)
                }
            }.formStyle(.grouped)
        }.padding(18)
    }
}
