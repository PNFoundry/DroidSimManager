import SwiftUI
import Core

struct Control: View {
    @Bindable var s: Session
    let m: Model
    let back: () -> Void
    let showHistory: () -> Void
    @LocalState private var confirm = false
    @LocalState private var force=false
    private var forceTitle:String { tr("Force stop","Завершить принудительно") }
    private var checkMessage:String {
        if s.probing {return tr("Checking…","Проверка…")}
        switch s.lastProbe {
        case .timeout:return tr("Control timed out. Retry or stop this instance.","Нет ответа от управления. Повторите проверку или остановите экземпляр.")
        case .unavailable:return tr("Control unavailable","Управление недоступно")
        case .empty:return tr("No windows reported","Окна не найдены")
        case .sizeLimit:return tr("Window data exceeds limit","Превышен лимит данных окна")
        case .window:return tr("Window detected","Окно обнаружено")
        case .pong:return tr("Engine responded","Движок ответил")
        case nil:return ""
        }
    }
    private var diagnostics:some View {
        HStack {
            Text(checkMessage).font(.callout).foregroundStyle(s.lastProbe == .timeout ? Color.orange:.secondary)
            Spacer()
            Button(tr("Check window","Проверить окно")) {s.checkControl()}
                .disabled(s.probing || !running)
                .help(tr("Checks for windows locally. No screen text is saved.","Локальная проверка наличия окон. Текст экрана не сохраняется."))
            Button(forceTitle+"…"){force=true}
                .confirmationDialog(forceTitle+"?",isPresented:$force,titleVisibility:.visible) {
                    Button(forceTitle,role:.destructive){s.forceStop()}
                    Button(cancel,role:.cancel){}
                } message:{Text(s.apk.name+" · "+s.profile+"\n"+tr("Unsaved work may be lost.","Несохранённые данные могут быть потеряны."))}
        }
    }
    @LocalState private var showHost = false
    @LocalState private var query = ""
    @LocalState private var level = ""
    @LocalState private var paused = false
    @LocalState private var input = "dumpsys activity activities"
    var running: Bool { s.phase == .running }
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            TransferBanner(session:s)
            HStack {
                Button(action:back) { Label(catalog,systemImage:"chevron.left") }
                    .buttonStyle(.link).keyboardShortcut("[",modifiers:.command)
                Spacer()
                Button(action:showHistory) { Label(historyTitle,systemImage:"clock.arrow.circlepath") }
                    .buttonStyle(.link)
            }
            HStack {
                VStack(alignment:.leading,spacing:5) {
                    Text(s.apk.name).font(.title.bold()).lineLimit(1)
                    Text(s.apk.package ?? s.apk.url.lastPathComponent).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }.textSelection(.enabled)
                Spacer()
                Label(s.status,systemImage:"circle.fill").foregroundStyle(s.phase.color)
                Button { s.restart() } label: { Label(tr("Restart","Перезапуск"),systemImage:"arrow.clockwise") }
                    .disabled(s.phase == .stopping || s.phase == .starting || s.resetting)
                Button(stopTitle,systemImage:"stop.fill") { s.requestStop() }
                    .disabled(!s.phase.active || s.phase == .stopping)
            }
            HStack {
                Text(s.apk.named?.name ?? s.id).font(.caption.monospaced()).lineLimit(1).truncationMode(.middle).textSelection(.enabled).help(s.id)
                Text("·  " + s.profile)
                if s.mode != .standard { Text(s.mode.title).font(.caption).lineLimit(1).help(s.mode.title) }
                Spacer()
                Button { showHost=true } label: { Label("Mac",systemImage:"desktopcomputer") }
                    .help(tr("Files and input","Файлы и ввод"))
                Button { s.action(["rotate",s.id,"right"]) } label: { Image(systemName:"rotate.right") }
                    .disabled(!running).help(tr("Rotate","Повернуть"))
                Button {
                    save(s.id+".png",.png) { s.action(["screenshot",s.id,$0.path]) }
                } label: { Image(systemName:"camera") }.disabled(!running).help(tr("Screenshot","Снимок экрана"))
                Menu {
                    Button(tr("Open data folder","Открыть папку данных")) { s.action(["path",s.id]) }
                    Button(tr("Copy launch command","Скопировать команду запуска")) {
                        copyText("ANDROID_CLI_APKSIM=1 " + s.command.display)
                    }
                    Divider()
                    Button(tr("Reset application data…","Сбросить данные…"),role:.destructive) { confirm = true }
                        .disabled(s.phase.active || s.resetting || m.storage.busy)
                } label: { Image(systemName:"ellipsis") }.menuStyle(.borderlessButton).fixedSize()
            }.foregroundStyle(.secondary)
            if s.processID != nil && (running || s.phase == .stopping) {diagnostics}
            if s.profile == "foldable" && running { FoldControls(session:s) }
            Divider()
            HStack {
                Button(s.logging ? "● Logcat" : "Logcat") { s.openLogs() }
                    .tint(s.tab == 0 ? .indigo : .secondary).buttonStyle(.borderedProminent)
                Button("ADB") { s.openADB() }.tint(s.tab == 1 ? .indigo : .secondary).buttonStyle(.borderedProminent)
                Button(tr("Diagnostics","Диагностика")) { s.tab = 2 }
                    .tint(s.tab == 2 ? .indigo : .secondary).buttonStyle(.borderedProminent)
                Spacer()
                if let b = s.endpoint { Text(b.serial).textSelection(.enabled).monospaced() }
            }
            if s.tab == 0 { logs }
            else if s.tab == 1 { adb }
            else {
                if let record = s.attempt {
                    HStack {
                        Text(record.forcedStop == true ? tr("Forced stop","Принудительная остановка") : record.issue == .shutdownTimeout ? tr("Incomplete shutdown","Неполное закрытие") : record.outcome == .failed && record.reachedContent ?
                             tr("Failed after opening","Сбой после запуска") : record.outcome.title).font(.headline)
                        Spacer()
                        Button(copyReportTitle) { copyText(record.summary) }
                        Button(exportReportTitle) { exportReport(record.summary) }
                    }
                    if let message = s.history.message { Text(message).foregroundStyle(.orange).lineLimit(2).help(message) }
                }
                if let issue = s.issue {
                    let hint = issue == .nativeCrash && s.attempt?.summary.contains("FFmpeg decoder error") == true ?
                        tr("Native crash with an FFmpeg error. Retry without playing media and compare the reports. The cause is uncertain.",
                           "Нативный сбой и ошибка FFmpeg. Повторите без воспроизведения медиа и сравните отчёты. Причина сбоя не установлена.") : issue.hint(mode:s.mode, summary:s.attempt?.summary ?? "")
                    Label(hint,systemImage:"exclamationmark.triangle")
                        .foregroundStyle(.orange).lineLimit(4).layoutPriority(1).help(hint)
                }
                if !s.phase.active {
                    HStack {
                        Button(tr("Launch options","Параметры запуска")) { m.launchOptions = s.apk }
                        Button("APK Inspector") { m.inspect(s.apk.url) }
                        if let mode = s.issue?.retryMode(current:s.mode) {
                            Button(mode == .software ? tr("Retry with software graphics","Повторить с программной графикой") :
                                       tr("Retry with 30 s timeout","Повторить с таймаутом 30 с")) { m.retry(s) }
                                .buttonStyle(.borderedProminent).help(mode.title)
                        } else if s.issue == .unavailable {
                            Button(toolsTitle) { m.page = "tools" }
                        }
                    }.disabled(m.checking || s.resetting)
                }
                HStack {
                    Text(s.apk.url.lastPathComponent).lineLimit(1)
                    Spacer()
                    if case .failed(let code) = s.phase { Text("Exit \(code)") }
                    Button(tr("Copy raw log","Копировать исходный лог")) { copyText(s.diagnostic) }
                        .disabled(s.diagnostic.isEmpty)
                }
                output(s.diagnostic.isEmpty ? s.phase.title : s.diagnostic)
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading).padding(20)
        .sheet(isPresented:$showHost) { HostPanel(session:s,m:m) }
        .onChange(of:s.phase) { _,phase in if phase == .running && s.tab == 0 { s.openLogs() } }
        .onAppear { if running && s.tab == 0 { s.openLogs() } }
        .confirmationDialog(tr("Erase this instance’s data permanently?","Безвозвратно стереть данные экземпляра?"),isPresented:$confirm,titleVisibility:.visible) {
            Button(tr("Erase data","Удалить данные"),role:.destructive) { s.action(["reset",s.id],reset:true) }
            Button(cancel,role:.cancel) {}
        } message: { Text(s.apk.name + " · " + s.instanceLabel + "\n" + s.id) }
        .alert(tr("Operation failed","Ошибка операции"),isPresented:Binding(get:{ s.error != nil },set:{ if !$0 { s.error = nil } })) {
            Button("OK") { s.error = nil }
        } message: { Text(s.error ?? "") }
    }
    var logs: some View {
        let text = s.log.filtered(query,level).joined(separator:"\n")
        return VStack(spacing:12) {
            HStack {
                TextField(tr("Filter logs","Поиск в логах"),text:$query)
                Picker("",selection:$level) {
                    Text(tr("All","Все")).tag("")
                    ForEach(["V","D","I","W","E","F"],id:\.self) { Text($0).tag($0) }
                }.labelsHidden().frame(width:74)
                Button { paused.toggle() } label: { Image(systemName:paused ? "play.fill":"pause.fill") }
                    .help(tr("Pause / resume scrolling","Остановить / продолжить прокрутку"))
                Button { s.log = LogBuffer() } label: { Image(systemName:"trash") }.help(tr("Clear","Очистить"))
                Button { copyText(text) } label: { Image(systemName:"doc.on.doc") }.help(tr("Copy","Копировать"))
                Button(tr("Export","Экспорт")) {
                    save(s.id+".txt",.plainText) { url in
                        Task {
                            do { try await Task.detached { try text.write(to:url,atomically:true,encoding:.utf8) }.value }
                            catch { s.error = error.localizedDescription }
                        }
                    }
                }
            }
            output(text)
        }
    }
    var adb: some View {
        VStack(alignment:.leading,spacing:12) {
            Text(s.adb == nil ? tr("Requires ADB and a verified CLI / apksim version.","Нужны ADB и проверенная версия CLI / apksim.") :
                    tr("Single commands only","Только отдельные команды") + " · getprop, dumpsys, pm list packages, settings get")
                .foregroundStyle(.secondary)
            output(s.console)
            HStack {
                TextField("getprop ro.droidsim",text:$input).onSubmit { s.send(input) }
                if s.connecting { ProgressView().controlSize(.small) }
                Button(tr("Send","Выполнить")) { s.send(input) }
            }.disabled(s.connecting || s.endpoint == nil || !running)
        }
    }
    func output(_ text:String) -> some View {
        // A log must never contribute its document size to the split view.
        GeometryReader { area in
            SessionOutput(text:text,follow:s.tab != 0 || !paused)
                .frame(width:area.size.width,height:area.size.height)
                .clipShape(RoundedRectangle(cornerRadius:10))
        }
    }
}

private struct SessionOutput: NSViewRepresentable {
    let text: String
    let follow: Bool

    func makeNSView(context:Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.identifier = NSUserInterfaceItemIdentifier("pn.session.output")
        scroll.hasHorizontalScroller = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        if let view = scroll.documentView as? NSTextView {
            view.isEditable = false
            view.isSelectable = true
            view.isRichText = false
            view.isAutomaticLinkDetectionEnabled = false
            view.isHorizontallyResizable = false
            view.isVerticallyResizable = true
            view.textContainer?.widthTracksTextView = true
            view.textContainerInset = NSSize(width:8,height:10)
            view.font = .monospacedSystemFont(ofSize:12,weight:.regular)
            view.textColor = .textColor
            view.backgroundColor = .textBackgroundColor
            view.isAutomaticTextCompletionEnabled = false
        }
        return scroll
    }

    final class Coordinator { var followed = false }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func updateNSView(_ scroll:NSScrollView,context:Context) {
        guard let view = scroll.documentView as? NSTextView else { return }
        let changed = view.string != text
        let resume = follow && !context.coordinator.followed
        context.coordinator.followed = follow
        guard changed || resume else { return }
        let origin = scroll.contentView.bounds.origin
        if changed { view.string = text }
        if follow {
            view.scrollToEndOfDocument(nil)
        } else {
            scroll.contentView.scroll(to:origin)
            scroll.reflectScrolledClipView(scroll.contentView)
        }
    }
}

extension LaunchMode {
    var title: String {
        switch self {
        case .standard: return tr("Default","Обычный")
        case .slow: return tr("Slow startup · 30 s","Долгий запуск · 30 с")
        case .software: return tr("Software graphics · 30 s","Программная графика · 30 с")
        }
    }
}

extension LaunchIssue {
    var hint:String { hint(mode:.standard) }
    func hint(mode:LaunchMode, summary:String = "") -> String {
        switch self {
        case .graphics:
            if mode == .software {
                return tr("Graphics failed even in software mode. Save the report and compare on an Android device.",
                          "Ошибка графики повторилась в программном режиме. Сохраните отчёт и проверьте сборку на Android.")
            }
            return tr("Graphics initialization failed. Try software rendering with a 30 s timeout. It may run more slowly.",
                      "Ошибка графики. Попробуйте программный рендеринг с таймаутом 30 с. Он может работать медленнее.")
        case .unresponsive:
            if mode != .standard {
                return tr("The app stalled even with a 30 s timeout. Save the report, note the last action and compare another build.",
                          "Приложение зависло даже с таймаутом 30 с. Сохраните отчёт, запишите последнее действие и проверьте другую сборку.")
            }
            return tr("Android’s main thread stalled. Try a 30 s timeout once. If it stalls again, record the last action and save the report.",
                      "Главный поток Android не отвечает. Попробуйте таймаут 30 с. При повторном зависании запишите последнее действие и сохраните отчёт.")
        case .shutdownTimeout:
            return tr("Android screens did not finish in time, even though the process exited. Reopen the app and check that changes were saved.",
                      "Процесс завершился, но экраны Android не успели закрыться. Откройте приложение снова и проверьте сохранность изменений.")
        case .share:
            return tr("Android could not open the share menu. Save locally if possible and export via Mac → Download.",
                      "Нет обработчика меню «Поделиться». Если приложение позволяет, сохраните файл в Download и экспортируйте через кнопку Mac.")
        case .document:
            return tr("Android file picker unavailable. Transfer the file via Mac and select it from Download if the app has its own file browser.",
                      "Системный выбор файла недоступен. Передайте файл через кнопку Mac и откройте из Download, если у приложения есть свой проводник.")
        case .settings:
            return tr("This Android settings screen is unavailable. Skip that permission if optional, or test on a full Android device.",
                      "Этот экран настроек Android недоступен. Пропустите необязательное разрешение или проверьте действие на Android-устройстве.")
        case .missingHandler:
            return tr("No Android handler for this action. Skip it or try on a full Android device. Changing the launcher usually cannot help.",
                      "В Android нет обработчика действия. Пропустите этот шаг или проверьте его на Android-устройстве. Смена стартовой Activity обычно не поможет.")
        case .soLoader:
            return tr("SoLoader could not load a library. Check ABI and libraries in Inspector. Try a complete arm64 APK on a real device.",
                      "SoLoader не нашёл библиотеку. Проверьте ABI и библиотеки в APK Inspector. Сравните с полной arm64-сборкой на Android-устройстве.")
        case .nativeCrash:
            if summary.contains("JNI_OnLoad") {
                return tr("A native library crashed during initialization. Check fault_module and unimplemented_syscalls in the report. Compare the same build on Android. Changing Activity rarely helps.",
                          "Сбой при инициализации нативной библиотеки. Проверьте fault_module и unimplemented_syscalls в отчёте. Сравните с той же сборкой на Android. Смена Activity редко помогает.")
            }
            if summary.contains("stage = running"), summary.contains("profile = phone ") {
                return tr("If resizing triggered the crash, enable Fixed window in Launch options or try Foldable. Save the report for comparison.",
                          "Если сбой произошёл при изменении размера, включите «Фиксированное окно» в параметрах запуска или попробуйте Foldable. Сохраните отчёт для сравнения.")
            }
            return tr("Native Android crash. Note the last action and save the report. Compare another trusted build with separate data.",
                      "Нативный сбой Android. Запишите последнее действие и сохраните отчёт. Проверьте другую доверенную сборку с отдельными данными.")
        case .noEntry:
            return tr("No launch screen. Choose a known exported entry Activity in Launch options or use an APK with a launcher.",
                      "Не найден стартовый экран. В параметрах запуска выберите известную входную Activity или возьмите APK с ярлыком запуска.")
        case .abi:
            return tr("Incompatible CPU architecture. Choose an arm64-v8a APK or a universal build containing arm64-v8a. Check ABI in APK Inspector.",
                      "Несовместимая архитектура. Нужен APK arm64-v8a или универсальная сборка с arm64-v8a. Проверьте ABI в APK Inspector.")
        case .signature:
            return tr("Signature mismatch. Verify the publisher and signing certificate in APK Inspector before trying a trusted update.",
                      "Подписи различаются. Проверьте издателя и сертификат в APK Inspector. Выберите обновление с подписью исходного издателя.")
        case .downgrade:
            return tr("Older version rejected. Choose a newer APK or use a new file path and separate data in Launch options.",
                      "Версия старее установленной. Возьмите новую сборку или выберите другой путь к APK и отдельные данные в параметрах запуска.")
        case .jnaDarwin:
            return tr("JNA looked for libjnidispatch.so under darwin-arm64. Test on an Android device or emulator. Extending the timeout will not fix this.",
                      "JNA ищет libjnidispatch.so для darwin-arm64. Проверьте сборку на Android-устройстве или эмуляторе. Увеличение таймаута не поможет.")
        case .library:
            return tr("Native library failed to load. Check the ABI in APK Inspector and use a complete standalone APK.",
                      "Ошибка загрузки библиотеки. Проверьте ABI в APK Inspector и используйте полный самостоятельный APK.")
        case .invalidAPK:
            return tr("Invalid APK. Download the standalone file again from a trusted source and check its hash.",
                      "Некорректный APK. Заново скачайте самостоятельную сборку из доверенного источника и сверьте контрольную сумму.")
        case .fileChanged:
            return tr("File changed or unavailable. Return to Applications, refresh and check folder access.",
                      "APK изменён или недоступен. Вернитесь в «Приложения», обновите каталог и проверьте доступ к папке.")
        case .instanceBusy:
            return tr("Instance busy. Close the other window or use separate data in Launch options.",
                      "Экземпляр занят. Закройте другое окно или выберите отдельные данные в параметрах запуска.")
        case .unavailable:
            return tr("Could not start the engine. Recheck installed versions in Dependencies.",
                      "Не удалось запустить движок. Откройте «Компоненты» и проверьте установленные версии.")
        case .startupTimeout:
            return tr("No response before the startup deadline. Check the log, then try another trusted APK to isolate the problem.",
                      "Время запуска истекло. Проверьте лог и запустите другой доверенный APK для сравнения.")
        case .earlyExit:
            return tr("No ready event before exit. Check the entry Activity and the last lines of the log.",
                      "Выход до сигнала готовности. Проверьте входную Activity и последние строки лога.")
        case .other:
            return tr("Unknown cause. Save a report, note the last action and compare this build on an Android device.",
                      "Причина не определена. Сохраните отчёт, укажите последнее действие и сравните эту сборку на Android-устройстве.")
        }
    }
}
