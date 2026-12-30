import SwiftUI
import Core

struct InstallRequest:Identifiable {
    let id=UUID()
    let steps:[SetupStep]
    let full:Bool
}

struct Dependencies:View {
    @Bindable var m:Model
    @LocalState private var guide:Component?
    @LocalState private var request:InstallRequest?
    @LocalState private var action:ServiceAction?
    private var service:Maintenance { m.maintenance }
    private var busy:Bool { m.checking || m.setupRunning || m.servicing }
    private var needsBrew:Bool { m.tools.brew==nil && m.tools.cli==nil }
    private func prepare(_ steps:[SetupStep],full:Bool=false) {
        if needsBrew { guide=m.components.first { $0.id=="Homebrew" }; return }
        request=InstallRequest(steps:steps,full:full)
    }
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                HStack {
                    Text(toolsTitle).font(.largeTitle.bold())
                    Spacer()
                    if m.checking { ProgressView().controlSize(.small) }
                    Button(tr("Find components","Найти компоненты")) { Task { await m.check() } }.disabled(busy)
                }
                if let url=m.awaitingTools {
                    HStack {
                        Label(url.lastPathComponent,systemImage:"shippingbox").lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button(tr("Back to APK","Вернуться к APK")) { m.receive(url,preferred:"launch") }.disabled(busy)
                        Button(cancel) { m.awaitingTools=nil }.disabled(busy)
                    }
                } else if m.engine != nil && !busy {
                    Button(tr("Continue to Applications →","Перейти к приложениям →")) { m.page="catalog" }.buttonStyle(.borderedProminent)
                }
                Text(tr("Android CLI and apksim launch apps. aapt2 reads APK metadata. ADB enables the console. Homebrew is optional if you already have the CLI.",
                        "Для запуска нужны Android CLI и apksim. aapt2 читает сведения об APK. ADB нужен для консоли. При наличии CLI Homebrew необязателен."))
                EnvironmentCard(m:m,action:$action)
                Text("SDK · "+m.tools.sdkRoot).font(.caption.monospaced()).textSelection(.enabled)
                let missing=SetupStep.missing(m.tools)
                if !missing.isEmpty && (service.privateHome==nil || m.tools.cli != nil) {
                    Button(tr("Install missing components","Установить недостающие компоненты")) { prepare(missing,full:true) }
                        .buttonStyle(.borderedProminent).disabled(!m.canService)
                }
                if let interrupted=m.interruptedStep, !busy {
                    Label(tr("Installation incomplete","Установка не завершена")+" · "+interrupted,systemImage:"exclamationmark.triangle").foregroundStyle(.orange)
                    Text(tr("Recheck components and retry missing steps. If the destination is occupied, inspect it first. Existing files are preserved.",
                            "Проверьте компоненты и повторите недостающие шаги. Если путь занят, проверьте его содержимое. Файлы сохраняются.")).font(.caption)
                }
                if let issue=m.interruptedStep,!busy,let step=SetupStep(rawValue:issue) {
                    HStack {
                        if missing.contains(step) {
                            Button(tr("Retry…","Повторить…")) { prepare(missing.filter{$0 == step || $0 == .cli}) }
                                .disabled(!m.canService)
                        }
                        if let component=m.components.first(where:{$0.id==issue && $0.version==nil}) {
                            Button(tr("Guide","Инструкция")) { guide=component }
                        }
                    }
                }
                if m.setupRunning || m.servicing {
                    HStack { ProgressView().controlSize(.small); if m.setupRunning { Button(cancel) { m.cancelSetup() } } }
                }
                if !m.progress.isEmpty { Text(verbatim:m.progress).font(.caption.monospaced()).textSelection(.enabled) }
                ForEach(m.components) { c in
                    Divider()
                    HStack {
                        Image(systemName:c.version != nil ? "checkmark.circle.fill":"exclamationmark.triangle.fill")
                            .foregroundStyle(c.version != nil ? Color.green : .orange)
                        VStack(alignment:.leading,spacing:5) {
                            Text(c.id).bold()
                            if let path=c.path {
                                Text(path).font(.caption).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle).help(path)
                                PackageOrigin(service:service,item:c)
                            }
                            if let reason=c.reason { Text(reason).foregroundStyle(.orange).font(.caption) }
                        }.textSelection(.enabled)
                        Spacer()
                        if let v=c.version { Text(v).foregroundStyle(.secondary) }
                        if c.link != nil {
                            if c.version==nil { Button(tr("Guide","Инструкция")) { guide=c } }
                            if c.path != nil {
                                ComponentMenu(m:m,item:c,action:$action)
                            } else if service.privateHome==nil || m.tools.cli != nil {
                                Button(tr("Install","Установить")) {
                                    if let step=SetupStep(rawValue:c.id) {
                                        prepare(missing.filter { $0 == step || $0 == .cli })
                                    } else { guide=c }
                                }.disabled(!m.canService)
                            }
                        }
                    }
                    if let paths=service.locations[c.id],paths.count>1 || c.path==nil {
                        DisclosureGroup(tr("Detected paths","Найденные пути")+" · "+String(paths.count)) {
                            ForEach(paths,id:\.self) { path in
                                HStack {
                                    Image(systemName:c.path==path ? "checkmark.circle":"lock")
                                    Text(path).font(.caption.monospaced()).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                                    Button { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath:path)]) } label: { Image(systemName:"folder") }
                                }
                            }
                        }.font(.caption)
                    }
                }
                MaintenancePanel(m:m,action:$action)
            }.padding(24)
        }
        .sheet(item:$action) { request in
            ServiceReview(m:m,action:request)
        }
        .sheet(item:$guide) { item in
            SetupSheet(m:m,item:item,plan:[])
        }
#if PN_HISTORY_TEST
        .onChange(of:m.testInstall) { _,_ in prepare(SetupStep.missing(m.tools),full:true) }
#endif
        .sheet(item:$request) { proposal in
            SetupSheet(m:m,item:nil,plan:proposal.steps,full:proposal.full)
        }
    }
}

private struct SetupSheet:View {
    let m:Model
    let item:Component?
    let plan:[SetupStep]
    var full=false
    @LocalState private var repair=Maintenance.pendingRepair
    @LocalState private var privateTarget=true
    private var switchToPrivate:Bool { privateTarget && m.tools.toolHome==nil && plan != [.cli] }
    private var steps:[SetupStep] {
        switchToPrivate && full ? SetupStep.allCases.filter { $0 != .cli || m.tools.cli==nil } : plan
    }
    private func start() {
        let local=switchToPrivate, requested=steps, pending=repair
        let m=self.m
        dismiss()
        Task {
            if local {
                if m.tools.cli==nil {
                    guard requested.contains(.cli) else { m.progress=m.serviceBlocked; return }
                    await m.install([.cli])
                    guard m.tools.cli != nil, m.components.contains(where:{ $0.id=="Android CLI" && $0.version != nil }) else { return }
                }
                await m.maintenance.perform(.environment,m,repair:pending)
                guard m.tools.toolHome != nil, m.tools.cli != nil else { return }
                await m.install(requested.filter { $0 != .cli })
            } else { await m.install(requested) }
        }
    }
    @Environment(\.dismiss) private var dismiss
    private var sdk:String { Command(m.tools.sdkRoot,[]).display }
    private func instructions(_ step:SetupStep) -> String {
        switch step {
        case .cli: return "brew tap android/tap\nbrew install android-cli\nandroid --no-metrics --version"
        case .pack: return "ANDROID_CLI_APKSIM=1 android --no-metrics apksim -- version"
        case .adb,.build:
            let pkg=step == .adb ? "platform-tools":"build-tools/36.1.0"
            let path=step == .adb ? "platform-tools/adb":"build-tools/36.1.0/aapt2"
            return "mkdir -p \(sdk)\nandroid --no-metrics --sdk=\(sdk) sdk install --no-downgrade \(pkg)\n\(sdk)/\(path) version"
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            Text(item?.id ?? tr("Review installation","Проверка перед установкой")).font(.title2.bold())
            Divider()
            ScrollView {
                VStack(alignment:.leading,spacing:12) {
                    if let item {
                        if let step=SetupStep(rawValue:item.id) {
                            Text(step == .cli ?
                                 tr("1. Install Homebrew first or use Google's Apple Silicon instructions below.",
                                    "1. Установите Homebrew или выберите способ для Apple Silicon в инструкции Google ниже.") :
                                 tr("1. Install Android CLI first. Use the same CLI as the manager.","1. Сначала установите Android CLI. Используйте ту же CLI, что и менеджер."))
                            Text(tr("2. Run in Terminal. Review any terms before proceeding.","2. Выполните в Терминале. При появлении условий изучите их до продолжения."))
                            if m.tools.toolHome != nil,step != .cli {
                                command(step.commands(m.tools).map { (step == .pack ? "ANDROID_CLI_APKSIM=1 " : "")+$0.display }.joined(separator:"\n"))
                                Text(tr("Only use these commands for the private environment. Manual installations remain protected.",
                                        "Эти команды относятся к отдельной среде. Ручная установка останется защищённой.")).font(.caption)
                            } else { command(instructions(step)) }
                            if step == .pack {
                                Text(tr("The first version request downloads the experimental pack for this CLI version. If unavailable, check your CLI version before updating.",
                                        "При первом запросе версии CLI загружает экспериментальный пакет для своей версии. Если он недоступен, проверьте версию CLI перед обновлением."))
                            }
                            if step == .adb && m.tools.toolHome==nil {
                                Text(tr("Already downloaded the official Mac ZIP? Extract it and move the platform-tools folder into \(m.tools.sdkRoot). Check that platform-tools/adb is directly inside the SDK. Keep existing installations intact.",
                                        "Уже скачали официальный ZIP для Mac? Распакуйте и перенесите папку platform-tools в \(m.tools.sdkRoot). Проверьте путь platform-tools/adb без двойной вложенности. Существующую установку не заменяйте."))
                            }
                            if (step == .adb || step == .build) && m.tools.toolHome==nil {
                                Text(tr("Downloads is not searched. For another SDK root, launch Manager with ANDROID_HOME set or install in the SDK directory shown above.",
                                        "Менеджер не проверяет «Загрузки». Для другого SDK запустите менеджер с переменной ANDROID_HOME или используйте указанный выше каталог SDK."))
                            }
                            Text(tr("3. Return to Dependencies and click Find components.","3. Вернитесь в «Компоненты» и нажмите «Найти компоненты»."))
                        } else {
                            Text(tr("1. Download the official Homebrew .pkg for Apple Silicon.\n2. Open it and complete the macOS installer. Enter passwords only in the system dialog.\n3. Click Find components here and install missing components.",
                                    "1. Скачайте официальный .pkg Homebrew для Apple Silicon.\n2. Откройте пакет и пройдите установку macOS. Вводите пароль только в системном диалоге.\n3. Здесь нажмите «Найти компоненты» и установите недостающие компоненты."))
                            Link(tr("Homebrew releases","Выпуски Homebrew"),destination:URL(string:"https://github.com/Homebrew/brew/releases/latest")!)
                            command("/opt/homebrew/bin/brew --version")
                        }
                        if let link=item.link,let url=URL(string:link) { Link(tr("Official documentation","Официальная документация"),destination:url) }
                    } else {
                        if m.tools.toolHome==nil && plan != [.cli] {
                            Picker(tr("Install in","Установить в"),selection:$privateTarget) {
                                Text(tr("Manager environment","Среда менеджера")).tag(true)
                                Text(tr("System environment","Системная среда")).tag(false)
                            }.pickerStyle(.segmented)
                            Text(privateTarget ?
                                tr("Recommended. Separate packages and Android app data. The CLI launcher stays shared. Google may download additional CLI files. You can switch back later.",
                                   "Рекомендуем. Пакеты и данные Android хранятся отдельно. Загрузчик CLI остаётся общим. Google может загрузить файлы CLI. Можно вернуться в системную среду.") :
                                tr("Other projects may use this SDK. Manager records new installations. Removing them later may affect other projects.",
                                   "Этот SDK могут использовать другие проекты. Менеджер запомнит новые установки. Их удаление может затронуть другие проекты."))
                                .foregroundStyle(privateTarget ? Color.secondary : .orange)
                        }
                        if plan.contains(.cli) {
                            Text(tr("Homebrew installs the shared Android CLI launcher on this Mac.",
                                    "Homebrew установит общий загрузчик Android CLI на этом Mac.")).foregroundStyle(.orange)
                        }
                        Text(tr("Downloads from Google and, if needed, Homebrew. Missing tools only. Homebrew uses the available CLI version. Cancellation leaves installed packages in place.",
                                "Загрузка с серверов Google и при необходимости Homebrew. Установим только отсутствующие компоненты. Homebrew выберет доступную версию CLI. При отмене установленные пакеты сохранятся."))
                        let target=switchToPrivate ? Tools.scoped(m.maintenance.plannedHome) : m.tools
                        if switchToPrivate {
                            if let repair { RepairNotice(repair:repair) }
                            Text("HOME · "+m.maintenance.plannedHome).font(.caption.monospaced())
                        }
                        if let bytes=m.diskSpace(target) {
                            Text(tr("Available","Свободно")+" · "+ByteCountFormatter.string(fromByteCount:bytes,countStyle:.file))
                            if bytes<2_000_000_000 { Text(tr("Low disk space. Allow space for archives and backups.","Мало места. Оставьте запас для архивов и копий.")).foregroundStyle(.orange) }
                        }
                        ForEach(steps) { step in
                            Text(step.id).bold()
                            let commands=step.commands(step == .cli ? m.tools:target)
                            Text(verbatim:commands.isEmpty ? (switchToPrivate ? step.id+" · "+target.sdkRoot : instructions(step)) : commands.map { (step == .pack ? "ANDROID_CLI_APKSIM=1 " : "")+$0.display }.joined(separator:"\n"))
                                .font(.caption.monospaced()).textSelection(.enabled)
                        }
                        Text(tr("Review Google's terms before installing. The manager does not answer license prompts.",
                                "Перед установкой ознакомьтесь с условиями Google. Менеджер не отвечает на запросы принятия лицензий."))
                    }
                    Link(tr("Android SDK terms","Условия Android SDK"),destination:URL(string:"https://developer.android.com/studio/terms")!)
                }.frame(maxWidth:.infinity,alignment:.leading)
            }
            Divider()
            HStack {
                Spacer()
                Button(item == nil ? cancel : tr("Close","Закрыть")) { dismiss() }.keyboardShortcut(.cancelAction)
                if item==nil {
                    Button(tr("Install","Установить")) { start() }.buttonStyle(.borderedProminent)
                        .disabled(steps.isEmpty || !m.canService)
                    if !m.canService { Text(m.serviceBlocked).font(.caption).foregroundStyle(.orange) }
                }
            }
        }.padding(22).frame(width:545,height:440)
#if PN_HISTORY_TEST
        .onChange(of:m.testConfirm) { _,_ in if item==nil && full && !steps.isEmpty { start() } }
#endif
    }
    private func command(_ value:String) -> some View {
        VStack(alignment:.leading) {
            Text(verbatim:value).font(.callout.monospaced()).textSelection(.enabled)
            Button(tr("Copy commands","Скопировать команды")) { copyText(value) }
        }.padding(10).background(.quaternary,in:RoundedRectangle(cornerRadius:8))
    }
}
