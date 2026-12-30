import Core
import SwiftUI

struct TestPolicy:Equatable {
    var mode:LaunchMode = .standard
    var sound=false
    var standardPermissions=false
}

@MainActor @Observable final class AgentAccess {
    private var listener:AgentPipe?
    private var peer:AgentPipe?
    private var worker:Task<Void,Never>?
    private var handshake:Task<Void,Never>?
    private var expiry:Task<Void,Never>?
    private var cleanup:Task<Void,Never>?
    private var folder:URL?
#if PN_AGENT_TEST
    var smokeFolder:URL? { folder }
#endif
    private var pins:[String:AgentPin]=[:]
    private var hashing:Task<AgentPin,Error>?
    private var clockDeadline:ContinuousClock.Instant?
    private(set) var expires:Date?
    private(set) var preparingCount=0
    private(set) var maxActive=4
    private(set) var minutes=30
    static let durations=[15,30,60,120,240]
    var activeCount:Int { sessions.values.filter { $0.phase.active }.count }
    private var validTime:Bool { clockDeadline.map { .now < $0 } ?? false }
    var keys:[String] { approved.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending } }
    private var savedLogs:[String:String]=[:]
    private(set) var batchRows:[[String]]=[]
    private(set) var policy=TestPolicy()
    private(set) var attempts:[String:[Attempt]]=[:]
    private var nextID=1
    private var cachedManifest:(key:String,manifest:Manifest)?
    private var performing=false
    private var batch:Task<Void,Never>?
    private(set) var results:[String]=[]
    private(set) var progress=""
    var testing:Bool { batch != nil }
    private(set) var code=""
    private(set) var control=false
    private(set) var logs=false
    private(set) var approved:[String:APK]=[:]
    private(set) var sessions:[String:Session]=[:]
    private(set) var audit:[String]=[]
    private(set) var preparing=false
    private(set) var stopping=false
    private(set) var warning:String?
    var enabled:Bool { listener != nil }
    var granted:Bool { !approved.isEmpty }
    var sidebar:String { granted ? "MCP · "+tr("Active","Активен") : enabled ? "MCP · "+tr("Waiting","Ожидание") : "MCP" }

    private func record(_ text:String) {
        audit.insert(Date().formatted(date:.omitted,time:.standard)+"  "+text,at:0)
        if audit.count>60 { audit.removeLast() }
    }

    private(set) var lastEnd:String?
    var previousSelection = Set<String>()
    func renew() {
        guard granted, validTime, let channel=peer, !preparing else { return }
        scheduleExpiry(channel)
        record(tr("Access renewed","Доступ продлён"))
    }
#if PN_AGENT_TEST
    func expireSoon() { if let peer { scheduleExpiry(peer,delay:1) } }
#endif
    private func scheduleExpiry(_ channel:AgentPipe,delay:Int?=nil) {
        expiry?.cancel()
        let seconds=delay ?? minutes*60
        expires=Date().addingTimeInterval(Double(seconds))
        let deadline=ContinuousClock.now.advanced(by:.seconds(seconds))
        clockDeadline=deadline
        expiry=Task {
            do { try await Task.sleep(until:deadline,clock:.continuous) } catch { return }
            if peer === channel, clockDeadline == deadline { expire() }
        }
    }
    private func expire() { revoke(reason:tr("Access expired","Срок доступа истёк")) }

    func reconnect(_ model:Model) {
        guard !granted, !preparing else { return }
        revoke(reason:tr("Restarting pairing","Повторное сопряжение"))
        Task { await cleanup?.value; enable(model) }
    }
    func enable(_ model:Model) {
        guard !enabled,!stopping,!model.closing,!model.servicing,!model.setupRunning else { return }
        warning=nil
        do {
            let server=try AgentPipe.listener()
            lastEnd=nil
            listener=server
            record("MCP · "+tr("waiting","ожидание"))
            worker=Task.detached { [weak self,weak model] in
                do {
                    let channel=try server.acceptOne()
                    guard let self,let model,await self.attach(server,channel) else { channel.end(); return }
                    while !Task.isCancelled {
                        let input=try channel.receive(limit:AgentPipe.maxRequest)
                        let output=await self.answer(input,channel,model)
                        try Task.checkCancellation()
                        try channel.sendData(output)
                    }
                } catch { }
                await self?.disconnected(server,model)
            }
        } catch {
            warning=tr("Cannot enable MCP. Check for another open Manager or a restricted temporary folder.",
                       "Не удалось включить MCP. Проверьте, нет ли второго менеджера или ограничений доступа к временной папке.")
        }
    }

    private func attach(_ server:AgentPipe,_ channel:AgentPipe) -> Bool {
        guard listener === server else { return false }
        peer=channel
        // Do not let an abandoned socket monopolize the only pairing slot.
        handshake=Task {
            do { try await Task.sleep(for:.seconds(8)) } catch { return }
            if peer === channel && code.isEmpty { channel.end() }
        }
        return true
    }
    private func disconnected(_ server:AgentPipe,_ model:Model?) {
        guard listener === server else { return }
        if let model, peer != nil, !granted, !preparing, !model.closing {
            reconnect(model)
        } else {
            revoke(reason:tr("Client disconnected","Соединение с клиентом потеряно"))
        }
    }

    func grant(_ files:[APK], control:Bool, logs:Bool, matching presented:String, policy requested:TestPolicy = .init(), minutes:Int=30, maxActive:Int=4) async {
        guard presented==code, Self.durations.contains(minutes),(1...4).contains(maxActive), Set(files.map(\.id)).count==files.count,
              let channel=peer,!code.isEmpty,!testing,!preparing,!files.isEmpty else { return }
        preparing=true
        preparingCount=0
        defer { preparing=false; hashing=nil }
        while performing && peer === channel { try? await Task.sleep(for:.milliseconds(50)) }
        guard peer === channel else { return }
        let policy=control ? requested : TestPolicy()
        let reuse=self.control==control && self.logs==(control && logs) && self.policy==policy
        let fresh=folder == nil
        let root=folder ?? FileManager.default.temporaryDirectory.appendingPathComponent("pn-agent-"+UUID().uuidString)
        var staged:[String:AgentPin]=[:]
        do {
            if fresh { try FileManager.default.createDirectory(at:root,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700]) }
            var scope:[String:APK]=[:]
            let previous=Dictionary(uniqueKeysWithValues:approved.map { ($0.value.id,$0.key) })
            for file in files {
                guard peer === channel else { throw AgentError.disconnected }
                if reuse,let key=previous[file.id],let original=approved[key],let pinned=pins[key],
                   original.modified==file.modified,original.size==file.size {
                    scope[key]=original
                    staged[key]=pinned
                } else {
                    // A stale request for a removed ID must never reach another APK.
                    let key="apk"+String(nextID)
                    nextID+=1
                    let task=Task.detached(priority:.utility) { try AgentPin(file) }
                    hashing=task
                    staged[key]=try await task.value
                    scope[key]=file
                }
                preparingCount+=1
            }
            guard peer === channel else { throw AgentError.disconnected }
            guard fresh || validTime else { expire(); throw AgentError.disconnected }
            let removed=approved.filter { scope[$0.key] == nil }
            let retired=removed.keys.compactMap { sessions.removeValue(forKey:$0) }
            attempts=attempts.filter { scope[$0.key] != nil }
            results=[]; batchRows=[]; progress=""
            cachedManifest=nil
            approved=scope
            savedLogs=savedLogs.filter { scope[$0.key] != nil }
            pins=staged
            previousSelection=Set(files.map(\.id))
            folder=root
            self.control=control
            self.policy=policy
            self.logs=control && logs
            warning=nil
            record((control ? "Test" : "Inspector")+" · \(scope.count) APK")
            if fresh {
                self.minutes=minutes
                self.maxActive=maxActive
                scheduleExpiry(channel)
            }
            for s in retired { s.closing=true; s.requestStop() }
            await dispose(retired)
        } catch {
            if fresh { try? FileManager.default.removeItem(at:root) }
            if peer === channel { warning=tr("Access unchanged. Refresh the catalog and check disk space.",
                                              "Доступ не изменился. Обновите каталог и проверьте свободное место.") }
        }
    }

    private func dispose(_ owned:[Session]) async {
        for s in owned {
            await s.waitForStop()
            // Reserved UUIDs only. No path, package or instance supplied by the agent.
            guard !s.phase.active, s.issue != .instanceBusy else { continue }
            do { _=try await s.engine.call(["reset",s.id],timeout:10) }
            catch { warning=tr("Check residual test data for ","Проверьте остаточные тестовые данные ") + s.id }
        }
    }

    func revoke(reason:String? = nil) {
        guard enabled else { return }
        let work=worker, copies=folder, owned=Array(sessions.values)
        stopping=true
        batch?.cancel()
        expiry?.cancel()
        handshake?.cancel(); handshake=nil
        hashing?.cancel()
        expires=nil; clockDeadline=nil
        worker?.cancel()
        peer?.end()
        listener?.stopListening()
        listener=nil; peer=nil; worker=nil; folder=nil
        cachedManifest=nil
        code=""; control=false; logs=false
        approved=[:]; pins=[:]; savedLogs=[:]; batchRows=[]; sessions=[:]; attempts=[:]
        results=[]; progress=""; policy=TestPolicy()
        for s in owned { s.closing=true; s.requestStop() }
        lastEnd=reason ?? tr("Access revoked","Доступ отозван")
        record(lastEnd ?? "MCP")
        cleanup=Task {
            await work?.value
            await batch?.value
            while preparing { try? await Task.sleep(for:.milliseconds(50)) }
            await dispose(owned)
            if let copies {
                do { try FileManager.default.removeItem(at:copies) }
                catch { warning=tr("Temporary folder cleanup failed.","Не удалось удалить временную папку.") }
            }
            stopping=false
        }
    }
    func close() async { revoke(); await cleanup?.value }

    private func answer(_ input:Data,_ connection:AgentPipe,_ m:Model) async -> Data {
        if preparing { return (try? JSONSerialization.data(withJSONObject:AgentReply.failure("Access update in progress. Refresh apps_list shortly."))) ?? Data() }
        performing=true
        defer { performing=false }
        var result=AgentReply.failure("Invalid request.")
        if connection === peer,!m.closing,
           let request=try? JSONSerialization.jsonObject(with:input) as? JSONObject,
           let name=request["name"] as? String,let tool=AgentTool(rawValue:name),
           let args=request["arguments"] as? JSONObject,tool.valid(args) {
            do {
                result=try await perform(tool,args,m)
            } catch is ArchiveError {
                result=AgentReply.failure("Cannot verify the approved APK. Check the source, free space and approve the build again.")
            } catch { result=AgentReply.failure("Operation failed or timed out. Check instance_status in Manager.") }
            let target=(args["app"] as? String).flatMap { approved[$0] == nil ? nil : $0 } ?? ""
            record(name+" "+target+(result["isError"] as? Bool == true ? " ×":" ✓"))
        }
        guard peer === connection else { return Data() }
        return (try? JSONSerialization.data(withJSONObject:result)) ?? Data()
    }

    private func perform(_ tool:AgentTool,_ args:JSONObject,_ m:Model, ownerLaunch:Bool=false) async throws -> JSONObject {
        if granted && !validTime { expire(); throw AgentError.disconnected }
        if tool == .agent_connect {
            handshake?.cancel(); handshake=nil
            if code.isEmpty { code=String(Int.random(in:100000...999999)) }
            var state:JSONObject=["code":code,"approved":granted,"control":control,"logs":logs]
            if granted,let expires {
                state["expiresUTC"]=ISO8601DateFormatter().string(from:expires)
                state["maxActive"]=control ? maxActive : 0
            }
            return try AgentReply.json(state)
        }
        guard granted else { return AgentReply.failure("Approval required in Manager → MCP.") }
        guard validTime else { expire(); throw AgentError.disconnected }
        guard !tool.control || control else { return AgentReply.failure("Read-only grant.") }
        switch tool {
        case .batch_status: return try AgentReply.json(["active":testing,"progress":progress,"results":results] as JSONObject)
        case .apps_list:
            return try AgentReply.json(keys.compactMap { key -> JSONObject? in
                guard let f=approved[key] else { return nil }
                return ["app":key,"name":f.label ?? f.package ?? key,"package":f.package ?? "?","version":f.version ?? "?","versionCode":f.code ?? "?","abi":f.abi ?? "?"]
            })
        case .profiles_list: return try AgentReply.json(m.profiles)
        case .dependencies_status:
            return try AgentReply.json(m.components.map { ["tool":$0.id,"version":$0.version ?? "unknown"] })
        case .instance_list: return try AgentReply.json(sessions.keys.sorted().compactMap { key in sessions[key].map { status(key,$0) } })
        default: break
        }
        guard let key=args["app"] as? String,let pin=pins[key] else { return AgentReply.failure("Not an approved app.") }
        if !tool.control {
            let file=try await materialize(pin,key:key)
            defer { discard(file.url) }
            let page=args["page"] as? Int ?? 0
            if tool == .app_libraries {
                let paths=try await Task.detached { try Inspection.libraryPaths(file.url) }.value
                return try AgentReply.json(Array(paths.dropFirst(page*100).prefix(100)))
            }
            if tool == .app_manifest || tool == .app_permissions {
                let manifest:Manifest
                let currentTools=m.tools
                if let cache=cachedManifest,cache.key==key {
                    manifest=cache.manifest
                } else {
                    let result=try await Task.detached { try await Inspection.readManifest(file.url,tools:currentTools) }.value
                    guard let parsed=result.manifest else { return AgentReply.failure(result.problem) }
                    try Task.checkCancellation()
                    cachedManifest=(key,parsed)
                    manifest=parsed
                }
                if tool == .app_permissions {
                    return try AgentReply.json(Array((manifest.sections[.permissions] ?? []).dropFirst(page*256).prefix(256)))
                }
                let xml=manifest.xml
                if args["page"] != nil { return try AgentReply.xmlPage(xml,page:page) }
                guard xml.utf8.count<=524288 else { return AgentReply.failure("Large manifest. Request app_manifest with page=0, then follow nextPage.") }
                return AgentReply.text(xml)
            }
            let currentTools=m.tools
            let report=try await Task.detached { try await Inspection.inspect(file.url,tools:currentTools) }.value
            return try AgentReply.json(["package":file.package ?? "?","version":file.version ?? "?","versionCode":file.code ?? "?","minSDK":file.minSDK ?? "?",
                    "targetSDK":report.manifest?.targetSDK ?? "?","abi":report.apk.abi ?? "?","sha256":report.sha256,
                    "signatureVerified":report.verified.map(String.init) ?? "unknown","exportedActivities":Array(file.activities.prefix(100)),
                    "libraries":report.libraries.count,"dex":report.dex.count] as JSONObject)
        }
        if testing && !ownerLaunch && ![AgentTool.instance_status,.attempts_list,.logs_read,.crash_report].contains(tool) {
            return AgentReply.failure("Owner batch in progress. Check batch_status.")
        }
        if tool == .instance_launch || tool == .instance_restart {
            let restarting=tool == .instance_restart
            let previous=sessions[key]
            let selected=restarting ? previous?.profile : args["profile"] as? String
            guard let profile=selected,m.profiles.contains(profile),
                  let engine=m.engine,!m.checking,!pin.source.intelOnly,pin.source.hasActivities != false else {
                return AgentReply.failure("Check profile, ABI, Activity and installed dependencies.")
            }
            if restarting,let previous {
                guard previous.phase != .starting && previous.phase != .stopping else { return AgentReply.failure("Wait for a stable state.") }
                previous.requestStop()
                await previous.waitForStop()
                try Task.checkCancellation()
            }
            guard previous?.phase.active != true else { return AgentReply.failure("Stop this app before changing profile.") }
            guard activeCount<maxActive else { return AgentReply.failure("Active test limit reached. Stop an active instance first.") }
            var scoped=try await materialize(pin,key:key)
            guard m.validateEnvironment(),m.engine != nil,!m.closing,activeCount<maxActive else { discard(scoped.url); throw AgentError.disconnected }
            savedLogs[key]=nil
            scoped.named=NamedInstance(id:sessions[key]?.apk.named?.id ?? UUID(),name:"MCP "+key,profile:profile)
            let s=Session(scoped,engine,profile,nil,policy.mode,nil,m.history,m.versions)
            s.fingerprint=pin.digest
            s.host.denyAll = !policy.standardPermissions
            s.host.muted = !policy.sound
            s.completed={ [weak self,weak s] item in
                guard let self,let s else { return }
                self.discard(s.apk.url)
                guard self.sessions[key] === s else { return }
                if self.logs { self.savedLogs[key]=self.logText(s) }
                s.log=LogBuffer()
                s.diagnostic=""
                self.attempts[key]=Array(([item]+(self.attempts[key] ?? [])).prefix(10))
            }
            if logs {
                s.changed={ [weak s] in
                    if let s,s.phase == .running,!s.logging { s.openLogs() }
                }
            }
            sessions[key]=s
            s.start()
            return try AgentReply.json(status(key,s))
        }
        guard let s=sessions[key] else { return AgentReply.failure("Launch this app first.") }
        switch tool {
        case .instance_status: return try AgentReply.json(status(key,s))
        case .compatibility_rate:
            guard m.history.enabled,!s.phase.active,let last=s.attempt,last.id==attempts[key]?.first?.id,
                  last.apkSHA256==pin.digest,m.history.items.contains(where:{$0.id==last.id}),
                  last.outcome != .notStarted,last.outcome != .stopped || last.reachedContent,
                  let rating=FunctionalRating(rawValue:args["rating"] as? String ?? ""),let note=args["text"] as? String else {
                return AgentReply.failure("Requires a completed test and enabled history.")
            }
            guard let status=ReviewStatus(rawValue:rating.rawValue),Reviews.shared.rateAgent(last,status:status,note:note,name:s.apk.name) else { return AgentReply.failure("Already rated or journal unavailable.") }
            return AgentReply.text("Saved as an MCP rating.")
        case .attempts_list:
            return try AgentReply.json((attempts[key] ?? []).map(\.summary))
        case .crash_report:
            guard let attempt=attempts[key]?.first else { return AgentReply.failure("No completed attempt yet.") }
            return AgentReply.text(attempt.summary)
        case .instance_stop:
            s.requestStop()
            return try AgentReply.json(status(key,s))
        case .logs_read:
            guard logs else { return AgentReply.failure("Logcat was not approved.") }
            return AgentReply.text(savedLogs[key] ?? logText(s))
        default:break
        }
        guard s.phase == .running else { return AgentReply.failure("Instance is not ready.") }
        let engine=s.engine, id=s.id
        switch tool {
        case .instance_probe: return try AgentReply.json(await probe(s))
        case .device_view_tree:
            let bytes=try await Runner().bytes(engine.command(["ctl",id,"dump-views"]),timeout:5,limit:524288)
            return AgentReply.text(String(decoding:bytes,as:UTF8.self))
        case .device_screenshot:
            let bytes=try await engine.capture(id)
            return ["content":[["type":"image","mimeType":"image/png","data":bytes.base64EncodedString()]],"isError":false]
        case .device_text:
            guard let text=args["text"] as? String else { throw AgentError.invalid }
            try await engine.typeText(id,text)
        case .device_tap,.device_swipe:
            let display=try await engine.display(id)
            try Task.checkCancellation()
            let fields=tool == .device_tap ? ["x","y"] : ["x","y","x2","y2"]
            var input=["ctl",id,"input",tool == .device_tap ? "tap":"swipe"]
            for field in fields {
                guard let i=args[field] as? Int,i < (field.first=="x" ? display.width : display.height) else {
                    return AgentReply.failure("Point outside the current Android display.")
                }
                input.append(String(i))
            }
            _=try await engine.call(input,timeout:5)
        case .device_back: _=try await engine.call(["ctl",id,"back"],timeout:5)
        case .instance_rotate: _=try await engine.call(["ctl",id,"rotate","right"],timeout:5)
        case .instance_resize:
            guard s.profile=="foldable",let value=args["width"] as? Int,let width=DisplayWidth(rawValue:value) else {
                return AgentReply.failure("Select the foldable profile.")
            }
            let size=try await engine.display(id,resizingTo:width)
            return try AgentReply.json(["width":size.width,"height":size.height])
        default: throw AgentError.invalid
        }
        return AgentReply.text("Sent. Verify the resulting screen.")
    }

    private func logText(_ s:Session)->String {
            let output=s.launchOutput
            let startup=output.utf8.count>32768 ? String(decoding:output.utf8.prefix(16384),as:UTF8.self)+"\n…\n"+String(decoding:output.utf8.suffix(16384),as:UTF8.self) : output
            let tail=s.log.lines.suffix(100).joined(separator:"\n")
            return ("[launch]\n"+startup+"\n[logcat]\n"+String(decoding:tail.utf8.suffix(16000),as:UTF8.self))
    }

    private func discard(_ url:URL) {
        do { try FileManager.default.removeItem(at:url) }
        catch { warning=tr("Temporary APK cleanup failed.","Не удалось удалить временный APK.") }
    }

    private func materialize(_ pin:AgentPin,key:String) async throws -> APK {
        guard let folder,let channel=peer,validTime else { throw AgentError.disconnected }
        let task=Task.detached(priority:.utility) { try pin.snapshot(in:folder) }
        let copy=try await withTaskCancellationHandler(operation:{ try await task.value },onCancel:{ task.cancel() })
        guard !Task.isCancelled,peer === channel,validTime,pins[key]?.digest==pin.digest else {
            discard(copy.url)
            throw AgentError.disconnected
        }
        return copy
    }

    private func status(_ key:String,_ s:Session)->JSONObject {
        return ["app":key,"mode":s.mode.rawValue,"muted":s.host.muted,"denyAll":s.host.denyAll,"profile":s.profile,"phase":s.phase.key,"issue":s.issue?.rawValue ?? "-",
                "outcome":s.attempt?.outcome.rawValue ?? "-","durationMs":s.attempt?.durationMS ?? -1]
    }
}

extension AgentAccess {
    // A readable window is a signal only. Never infer that a tap took effect.
    private func probe(_ s:Session) async -> JSONObject {
        let start=ContinuousClock.now
        let (state,windows)=await s.probeWindows()
        let d=start.duration(to:.now).components
        return ["probe":state,"windows":windows,"elapsedMs":Int(d.seconds*1000 + d.attoseconds/1_000_000_000_000_000)]
    }

    var canRun:Bool { granted && control && !preparing && !testing && !performing && !sessions.values.contains { $0.phase.active } }
    func cancelBatch() { batch?.cancel() }

    func runBatch(_ m:Model, profile:String, repeats:Int) {
        guard canRun,let channel=peer,[1,3,5].contains(repeats),m.profiles.contains(profile),
              !m.closing,!m.checking,m.engine != nil else { return }
        let keys=self.keys
        results=[]; batchRows=[]
        progress="0 / \(keys.count*repeats)"
        record("Batch · \(profile) × \(repeats)")
        batch=Task {
            defer {
                batch=nil
                if peer === channel {
                    progress=Task.isCancelled ? tr("Cancelled","Прервано") : tr("Completed","Готово")
                    record(progress+" · \(results.count)")
                }
            }
            for n in 1...repeats {
                for key in keys {
                    guard !Task.isCancelled,peer === channel,!m.closing else { return }
                    guard let pin=pins[key] else { return }
                    let name=pin.source.package ?? "?"
                    let base=[key,name,pin.source.version ?? "",pin.source.code ?? "",pin.digest,profile,policy.mode.rawValue,
                              String(!policy.sound),String(!policy.standardPermissions),String(n)]
                    let prefix="\(key) · \(name) · \(profile) · \(policy.mode.rawValue) · #\(n)"
                    progress="\(results.count+1) / \(keys.count*repeats) · \(key)"
                    let response:JSONObject?
                    do { response=try await perform(.instance_launch,["app":key,"profile":profile],m,ownerLaunch:true) }
                    catch {
                        guard !Task.isCancelled,peer === channel else { return }
                        results.append(prefix+" · "+tr("Cannot verify APK. Check file and free space.","Ошибка проверки APK. Проверьте файл и место на диске."))
                        batchRows.append(base+["","","","verification_failed",""])
                        continue
                    }
                    guard peer === channel else { return }
                    guard response?["isError"] as? Bool == false, let s=sessions[key] else {
                        batchRows.append(base+["","","","skipped",""])
                        results.append(prefix+" · "+tr("Skipped. Check ABI, activity and tools.","Пропуск. Проверьте ABI, Activity и инструменты."))
                        continue
                    }
                    while s.phase == .starting && !Task.isCancelled { try? await Task.sleep(for:.milliseconds(200)) }
                    var signal="—",probeState="",probeMS=""
                    if s.phase == .running {
                        try? await Task.sleep(for:.seconds(2))
                        if !Task.isCancelled {
                            let info=await probe(s)
                            probeState=info["probe"] as? String ?? "?"
                            probeMS=String(info["elapsedMs"] as? Int ?? 0)
                            signal=(info["probe"] as? String ?? "?")+" \(info["elapsedMs"] as? Int ?? 0) ms"
                        }
                    }
                    if s.phase.active { s.requestStop() }
                    await s.waitForStop()
                    guard peer === channel else { return }
                    let a=s.attempt
                    let ready=a?.readyMS.map { "\($0) ms" } ?? "—"
                    let outcome=Task.isCancelled ? "cancelled" : a?.outcome.rawValue ?? "unknown"
                    batchRows.append(base+[a?.readyMS.map(String.init) ?? "",probeState,probeMS,outcome,a?.issue?.rawValue ?? ""])
                    results.append(prefix+" · ready \(ready) · UI \(signal) · "+(a?.issue?.rawValue ?? a?.outcome.rawValue ?? "?"))
                }
            }
        }
    }
}
