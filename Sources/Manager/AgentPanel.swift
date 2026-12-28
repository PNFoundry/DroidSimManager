import SwiftUI
import Core

struct AgentPanel:View {
    let model:Model
    @Bindable var access:AgentAccess
    @LocalState private var renew=false
    @LocalState private var available:CGFloat=550
    @LocalState private var selected=Set<String>()
    @LocalState private var editing=false
    @LocalState private var policy=TestPolicy()
    @LocalState private var profile="phone"
    @LocalState private var repeats=1
    @LocalState private var minutes=30
    @LocalState private var limit=4
    @LocalState private var search=""
    @LocalState private var showList=false
    @LocalState private var test=false
    @LocalState private var allowLogs=false
    @LocalState private var confirm=false
    @LocalState private var reviewed:[APK]=[]
    @LocalState private var reviewedCode=""
    private var files:[APK] { model.files.filter { selected.contains($0.id) } }
    private var helper:String {
        Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/DroidSimMCP").path
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text("MCP").font(.largeTitle.bold())
                Text(tr("Local preview","Локальный доступ")).foregroundStyle(.secondary)
                Spacer()
                if access.stopping { ProgressView().controlSize(.small) }
                if access.enabled {
                    if !access.granted {
                        Button(tr("Reconnect","Переподключить")) { access.reconnect(model) }.disabled(access.preparing)
                    }
                    Button(tr("Revoke & stop","Отозвать и остановить"),role:.destructive) { access.revoke() }
                } else {
                    Button(access.lastEnd == nil ? tr("Enable pairing","Разрешить подключение") : tr("Pair again","Подключить снова")) { access.enable(model) }
                        .buttonStyle(.borderedProminent).disabled(access.stopping || access.preparing)
                }
            }
            if let reason=access.lastEnd { Text(reason).foregroundStyle(.secondary) }
            if access.enabled && access.code.isEmpty {
                Label(tr("Waiting for agent_connect","Ожидается вызов agent_connect"),systemImage:"clock")
            }
            if let warning=access.warning { Text(warning).foregroundStyle(.orange) }
            ScrollView {
                VStack(alignment:.leading,spacing:14) {
                    if !access.granted {
                        pairing
                    }
                    if !access.granted || editing {
                        if access.granted {
                            Text(tr("Removing an APK stops its test instance. Changing test settings resets all test instances. The original expiry still applies.",
                                    "При исключении APK его тестовый экземпляр остановится. Изменение условий сбросит все тестовые экземпляры. Срок доступа останется прежним.")).foregroundStyle(.orange)
                        }
                        selectionPanel
                        if !access.granted {
                            Picker(tr("Access duration","Срок доступа"),selection:$minutes) {
                                ForEach(AgentAccess.durations,id:\.self) { Text("\($0) "+tr("min","мин")).tag($0) }
                            }
                        }
                        Divider()
                        Text(tr("Read-only by default. Shares APK metadata, manifest, permissions and tool versions. Data may be sent to your agent provider.",
                                "По умолчанию доступны только сведения о выбранных APK, манифест, разрешения и версии инструментов. Данные могут попасть к провайдеру агента."))
                        Toggle(tr("Allow test launches, screenshots, view trees and input","Разрешить тестовые запуски, снимки, дерево экранов и ввод"),isOn:$test)
                            .onChange(of:test) { _,enabled in if !enabled { allowLogs=false; policy=TestPolicy() } }
                        if test {
                            if !access.granted {
                                Picker(tr("Simultaneous MCP instances","Одновременные запуски MCP"),selection:$limit) {
                                    ForEach(1...4,id:\.self) { Text("\($0)").tag($0) }
                                }
                            }
                            Picker(tr("Launch mode","Режим запуска"),selection:$policy.mode) {
                                ForEach(LaunchMode.allCases,id:\.self) { Text($0.title).tag($0) }
                            }
                            Toggle(tr("Share launch output and Logcat","Передавать журнал запуска и Logcat"),isOn:$allowLogs)
                            Toggle(tr("Enable sound","Включить звук"),isOn:$policy.sound)
                            Toggle(tr("Use standard Manager permissions","Стандартные разрешения менеджера"),isOn:$policy.standardPermissions)
                            Text(policy.standardPermissions ?
                                tr("Only camera, microphone, location, Bluetooth scan/connect and contact reading are denied by flag. Other permissions may be granted.",
                                   "Флаг запрещает только камеру, микрофон, геолокацию, поиск и подключение Bluetooth и чтение контактов. Остальные разрешения могут быть выданы.") :
                                tr("Requests denial of all runtime permissions.","Запрашивается запрет всех разрешений времени выполнения.")).font(.caption)
                            Text(tr("One disposable instance per APK. No VM isolation. Do not sign in or enter secrets. Cleanup runs on disconnect and may fail if interrupted.",
                                    "У каждого APK свой тестовый экземпляр. Изоляции виртуальной машины нет. Не входите в аккаунты и не вводите секреты. При отключении запускается очистка. После сбоя могут остаться тестовые данные."))
                                .foregroundStyle(.orange)
                        }
                        Button((editing ? tr("Apply changes","Обновить доступ") : tr("Review access","Подтвердить доступ")) + " · \(files.count) APK") {
                            reviewed=files
                            reviewedCode=access.code
                            confirm=true
                        }
                            .buttonStyle(.borderedProminent).disabled(access.code.isEmpty || files.isEmpty || access.preparing)
                        if access.preparing {
                            ProgressView(value:Double(access.preparingCount),total:Double(max(1,reviewed.count))) {
                                Text("SHA-256 · \(access.preparingCount) / \(reviewed.count)")
                            }
                        }
                    } else {
                        HStack {
                            Label(access.control ? tr("Test control","Управление тестами") : tr("Read only","Только чтение"),systemImage:"checkmark.circle.fill")
                            .font(.headline).foregroundStyle(.green)
                            Spacer()
                            Button(tr("Edit access","Изменить доступ")) {
                                test=access.control
                                selected=Set(access.approved.values.map(\.id))
                                allowLogs=access.logs
                                policy=access.policy
                                minutes=access.minutes; limit=access.maxActive; search=""
                                editing=true
                            }.disabled(access.testing || access.preparing)
                        }
                        if let end=access.expires {
                            HStack {
                                Text("\(access.approved.count) APK · "+tr("Remaining","Осталось"))
                                Text(timerInterval:Date.distantPast...end,countsDown:true).monospacedDigit()
                                Button(tr("Renew","Продлить")) { renew=true }
                                    .confirmationDialog(tr("Restart the \(access.minutes) min timer for this client?","Начать отсчёт \(access.minutes) мин заново для этого клиента?"),isPresented:$renew,titleVisibility:.visible) {
                                        Button(tr("Renew","Продлить")) { access.renew() }
                                    }
                            }
                        }
                        if access.control {
                            Text(access.policy.mode.title + " · " + options(access.policy,access.logs)).font(.caption)
                            Text(tr("Active instances","Активные экземпляры")+" · \(access.activeCount) / \(access.maxActive)")
                        }
                        ForEach(access.keys.filter { access.sessions[$0]?.phase.active == true },id:\.self) { key in
                            approvedRow(key)
                        }
                        DisclosureGroup(tr("Other approved APKs","Остальные разрешённые APK"),isExpanded:$showList) {
                            LazyVStack {
                                ForEach(access.keys.filter { access.sessions[$0]?.phase.active != true },id:\.self) { key in
                                    approvedRow(key)
                                }
                            }
                        }
                        if access.control { batchPanel }
                    }
                    if !access.audit.isEmpty {
                        Divider()
                        Text(tr("Action log","Журнал действий")).font(.headline)
                        ScrollView {
                            LazyVStack(alignment:.leading) {
                                ForEach(Array(access.audit.enumerated()),id:\.offset) { _,line in Text(line).font(.caption.monospaced()) }
                            }.frame(maxWidth:.infinity,alignment:.leading)
                        }.frame(height:min(available*0.45,CGFloat(access.audit.count)*24))
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(4)
            }
        }.padding(20)
        .background(GeometryReader { area in
            Color.clear.onChange(of:area.size.height,initial:true) { _,h in available=h }
        })
        .onChange(of:access.enabled) { _,enabled in
            if !enabled { renew=false; selected.removeAll(); test=false; allowLogs=false; confirm=false; editing=false; policy=TestPolicy(); minutes=30; limit=4; search="" }
        }
        .confirmationDialog(editing ? tr("Apply changes with the original expiry?","Применить изменения с прежним сроком доступа?") : tr("Codes match? Allow access for \(minutes) min?","Коды совпадают? Разрешить доступ на \(minutes) мин?"),
                            isPresented:$confirm,titleVisibility:.visible) {
            Button(test ? tr("Allow test control","Разрешить управление тестами") : tr("Allow read access","Разрешить чтение")) {
                let targets=reviewed,control=test,logs=allowLogs,code=reviewedCode,conditions=policy,duration=minutes,maximum=limit
                Task {
                    await access.grant(targets,control:control,logs:logs,matching:code,policy:conditions,minutes:duration,maxActive:maximum)
                    editing=access.granted && access.warning != nil
                }
            }
            Button(cancel,role:.cancel) {}
        } message: {
            Text([reviewedCode, " · \(reviewed.count) APK", (test ? ["\n",policy.mode.title," · ",options(policy,allowLogs),"\n",tr("When history is on, MCP runs stay in the journal after history cleanup.","При включённой истории прогоны MCP остаются в журнале после очистки истории.")].joined() : "")].joined())
        }
    }

    @ViewBuilder private var selectionPanel:some View {
        let visible=model.files.filter { $0.matches(search) }.sorted { $0.id<$1.id }
        HStack {
            Text(tr("Trusted builds","Доверенные сборки")).font(.headline)
            Spacer()
            Text("\(files.count) / \(model.files.count) APK")
            if editing { Button(cancel) { editing=false }.disabled(access.preparing) }
        }
        if model.files.isEmpty {
            Button(tr("Select an APK folder in Applications","Выбрать папку APK в «Приложениях»")) { model.page="catalog" }
        } else {
            HStack {
                TextField(tr("Name or package","Название или пакет"),text:$search).textFieldStyle(.roundedBorder)
                Button(tr("Select shown","Выбрать видимые")+" (\(visible.count))") { selected.formUnion(visible.map(\.id)) }
                if !access.previousSelection.isEmpty && !editing {
                    Button(tr("Previous","Прошлый выбор")) {
                        selected=access.previousSelection.intersection(model.files.map(\.id))
                        search=""
                    }.help(tr("Reselect paths only. Check the builds again.","Выбрать прежние пути. Проверьте сборки заново."))
                }
                Button(tr("Clear all","Снять все")) { selected.removeAll() }
            }
            ScrollView {
                LazyVStack(alignment:.leading,spacing:8) {
                    ForEach(visible) { file in
                        Toggle(isOn:Binding(get:{ selected.contains(file.id) },set:{ value in
                            if value { selected.insert(file.id) } else { selected.remove(file.id) }
                        })) {
                            VStack(alignment:.leading) {
                                Text(file.name).lineLimit(1)
                                Text(file.url.lastPathComponent).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(5)
            }.frame(height:min(max(145,available - (test ? 635 : 475)),CGFloat(max(1,visible.count))*50)).background(.quaternary,in:RoundedRectangle(cornerRadius:7))
            if !search.isEmpty {
                Text(tr("Filtering keeps earlier selections.","Фильтр сохраняет предыдущий выбор.")).font(.caption)
            }
        }
    }

    @ViewBuilder private func approvedRow(_ key:String)->some View {
        if let file=access.approved[key] {
            HStack {
                Text(key).monospaced()
                Text(file.name).lineLimit(1)
                Spacer()
                if let s=access.sessions[key] {
                    Text(s.profile)
                    Text(s.status).foregroundStyle(s.phase.color)
                    if s.phase.active {
                        Button(stopTitle) { s.requestStop() }.disabled(access.testing || access.preparing)
                    }
                }
            }
        }
    }

    private func options(_ value:TestPolicy,_ logs:Bool) -> String {
        let sound=value.sound ? tr("Sound on","Звук включён") : tr("Muted","Без звука")
        let permissions=value.standardPermissions ? tr("Standard permissions","Стандартные разрешения") : tr("Deny all","Запретить всё")
        return sound+" · "+permissions+" · "+tr("Logs","Журналы")+(logs ? " ✓":" —")
    }

    @ViewBuilder private var pairing:some View {
        Text(tr("1. Add this executable to your MCP client using stdio. Keep this Manager window open.",
                "1. Добавьте этот исполняемый файл в MCP-клиент с транспортом stdio. Оставьте менеджер открытым."))
        HStack {
            Text(helper).font(.caption.monospaced()).textSelection(.enabled).lineLimit(3).truncationMode(.middle)
            Spacer()
            Button(tr("Copy path","Скопировать путь")) { copyText(helper) }
        }
        Text(tr("2. Enable pairing, then ask the agent to call agent_connect. Approve only if both codes match.",
                "2. Разрешите подключение и попросите агента вызвать agent_connect. Сверьте коды перед выдачей доступа."))
        if !access.code.isEmpty { Label(access.code,systemImage:"link").font(.title2.monospacedDigit()) }
        Divider()
    }

    @ViewBuilder private var batchPanel:some View {
        Divider()
        Text(tr("Batch startup check","Пакетная проверка запуска")).font(.headline)
        Text(tr("Stop active tests first. Runs sequentially with the same test data, checks for a window after 2 seconds and requests stop. A window does not guarantee working input.",
                "Сначала остановите активные тесты. APK запускаются по очереди с сохранением тестовых данных. Через 2 секунды после готовности проверяем наличие окна и запрашиваем остановку. Отклик на ввод проверяйте отдельно.")).font(.caption)
        HStack {
            Picker(tr("Profile","Профиль"),selection:$profile) {
                ForEach(model.profiles,id:\.self) { Text($0).tag($0) }
            }
            Picker(tr("Runs","Повторы"),selection:$repeats) {
                ForEach([1,3,5],id:\.self) { Text("\($0)").tag($0) }
            }.frame(maxWidth:145)
        }.disabled(access.testing)
        HStack {
            if access.testing {
                Button(tr("Cancel batch","Остановить серию")) { access.cancelBatch() }
            } else {
                Button(tr("Run batch","Запустить серию")) { access.runBatch(model,profile:profile,repeats:repeats) }
                    .disabled(!access.canRun || model.engine == nil || model.checking || !model.profiles.contains(profile))
            }
            Text(access.progress)
            Spacer()
            if !access.results.isEmpty {
                Button("CSV…") { exportCSV("Batch",ReportCSV.batch(access.batchRows)) }
                Button(exportReportTitle) { exportReport(options(access.policy,access.logs)+"\n"+access.results.joined(separator:"\n")) }
            }
        }
        LazyVStack(alignment:.leading) {
            ForEach(Array(access.results.enumerated()),id:\.offset) { _,line in Text(line).font(.caption.monospaced()).textSelection(.enabled) }
        }
    }
}
