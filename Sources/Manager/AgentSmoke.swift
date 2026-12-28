#if PN_AGENT_TEST
import Foundation
import Core
import SwiftUI

// Only compiled into the local synthetic smoke build. Never point at a user catalog.
@MainActor func agentSmoke(_ model:Model) async {
    guard !model.agent.enabled else { return }
    let base=URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent(".build")
    do {
        guard let run=ProcessInfo.processInfo.environment["PN_AGENT_RUN"],UUID(uuidString:run) != nil else { throw AgentError.invalid }
        let dir=base.appendingPathComponent("mcp-"+run)
        model.folder=nil
        model.page="mcp"
        await model.check()
        guard model.engine != nil else { throw AgentError.unavailable }
        model.files=try await model.scanner.scan(dir,tool:model.tools.aapt).sorted { $0.id<$1.id }
        guard model.files.count==4, model.files.allSatisfy({ ["dev.pn.hostprobe","dev.pn.counter","dev.pn.mediaprobe"].contains($0.package) }) else {
            throw AgentError.invalid
        }
        // Scale the approved list with copies of our own tiny counter, never a user directory.
        let first=model.files[0]
        for n in 5...100 {
            let path=dir.appendingPathComponent("\(n).apk")
            try FileManager.default.copyItem(at:first.url,to:path)
            var file=APK(url:path,size:first.size)
            file.modified=try path.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate
            file.package=first.package
            model.files.append(file)
        }
        let access=model.agent
        func marker(_ name:String) throws {
            try "ok".write(to:dir.appendingPathComponent(name),atomically:true,encoding:.utf8)
        }
        func wait(_ condition:()->Bool) async throws {
            for _ in 0..<1200 {
                if condition() { return }
                try await Task.sleep(for:.milliseconds(100))
            }
            throw AgentError.unavailable
        }
        for i in 0...1 {
            access.enable(model)
            guard access.enabled, (try? AgentPipe.listener()) == nil else { throw AgentError.unavailable }
            if i==0 {
                try marker("pending")
                try await wait { access.audit.filter { $0.contains("MCP · ") }.count>=2 && access.enabled }
            }
            try marker("ready\(i)")
            try await wait { !access.code.isEmpty }
            try await wait { FileManager.default.fileExists(atPath:dir.appendingPathComponent("approve\(i)").path) }
            await access.grant(model.files,control:true,logs:true,matching:"invalid")
            guard !access.granted else { throw AgentError.invalid }
            await access.grant(i==0 ? [model.files[0]] : model.files,control:i==1,logs:i==1,matching:access.code,minutes:60,maxActive:2)
            guard access.granted,let root=access.smokeFolder,let expires=access.expires,access.minutes==60,
                  try FileManager.default.contentsOfDirectory(atPath:root.path).isEmpty else { throw AgentError.invalid }
            try marker("granted\(i)")
            if i==0 {
                try await wait { FileManager.default.fileExists(atPath:dir.appendingPathComponent("revoke").path) }
                access.renew()
                guard let renewed=access.expires, renewed>expires else { throw AgentError.invalid }
                access.expireSoon()
                try await wait { !access.enabled }
                await access.close()
                guard !access.granted,access.code.isEmpty,access.previousSelection.count==1 else { throw AgentError.invalid }
                try marker("revoked")
            } else {
                func signal(_ name:String) async throws {
                    try await wait { FileManager.default.fileExists(atPath:dir.appendingPathComponent(name).path) }
                }
                try await signal("media")
                guard let media=access.sessions[access.keys[3]],media.phase == .running else { throw AgentError.invalid }
                let files=try MediaFile.scan(dir)
                let selected=files.filter{$0.url.lastPathComponent=="PN-test.wav" && $0.directory=="Alarms"}
                let transferred=try GuestFiles(media.id,root:media.engine.runRoot).importMedia(selected)
                print("Alarms copied",transferred.copied)
                try marker("transferred")
                try await signal("edit")
                let ids=access.keys
                guard ids.count==100 else { throw AgentError.invalid }
                let keep=access.sessions[ids[0]]
                guard keep?.phase == .running,access.sessions[ids[3]]?.phase == .running else { throw AgentError.invalid }
                let bad=APK(url:dir.appendingPathComponent("missing.apk"),size:1)
                await access.grant([bad],control:true,logs:true,matching:access.code)
                guard access.warning != nil,access.approved.count==100 else { throw AgentError.invalid }
                await access.grant([model.files[0]],control:true,logs:true,matching:access.code)
                guard access.sessions[ids[0]] === keep,keep?.phase == .running else { throw AgentError.invalid }
                await access.grant([model.files[0],model.files[1]],control:true,logs:true,matching:access.code)
                guard access.expires==expires,access.maxActive==2,
                      try FileManager.default.contentsOfDirectory(atPath:root.path).count==1 else { throw AgentError.invalid }
                try marker("edited")
                try await signal("conditions")
                let policy=TestPolicy(mode:.software,sound:false,standardPermissions:false)
                await access.grant([model.files[0]],control:true,logs:false,matching:access.code,policy:policy)
                guard access.sessions.isEmpty,access.attempts.isEmpty else { throw AgentError.invalid }
                access.runBatch(model,profile:"phone",repeats:3)
                guard access.testing else { throw AgentError.invalid }
                try marker("batch")
                try await wait { !access.testing }
                guard access.batchRows.count==3,access.batchRows.allSatisfy({ $0.count==15 && $0[4].count==64 }),
                      try FileManager.default.contentsOfDirectory(atPath:root.path).isEmpty else { throw AgentError.invalid }
                try ReportCSV.batch(access.batchRows).write(to:dir.appendingPathComponent("batch.csv"),atomically:true,encoding:.utf8)
                let reviews=Reviews.shared
                let runs=model.history.items.filter{$0.isAgent && $0.reviewable}
                reviews.recordAgentRuns(runs)
                guard let run=runs.first,let row=reviews.entries.first(where:{$0.run==run.id}),
                      runs.count>=4,reviews.entries.count==runs.count,
                      Set(reviews.entries.map(\.run))==Set(runs.map(\.id)),
                      reviews.entries.filter({$0.status == .works}).count==1,
                      row.status == .untested,row.durationMS==run.durationMS,row.agent,
                      !reviews.save(ObservationEntry(run,id:run.id,status:.works,note:"Owner")) else {throw AgentError.invalid}
                reviews.delete(row.id)
                guard reviews.entries.contains(where:{$0.id==row.id}) else {throw AgentError.invalid}
                print("PASS automatic MCP journal, read-only rows and single rating")
                try marker("completed")
                try await signal("cancel")
                access.runBatch(model,profile:"phone",repeats:5)
                try await wait { access.sessions.values.contains { $0.phase.active } }
                access.cancelBatch()
                try await wait { !access.testing }
                guard !access.sessions.values.contains(where:{ $0.phase.active }),access.results.count<5 else { throw AgentError.invalid }
                try marker("cancelled")
                try await wait { !access.enabled }
                await access.close()
            }
            guard !FileManager.default.fileExists(atPath:root.path), FileManager.default.fileExists(atPath:first.url.path),
                  access.warning==nil else { throw AgentError.unavailable }
        }
        try marker("done")
    } catch { print("Agent smoke failed",error,model.agent.warning ?? "") }
    NSApp.terminate(nil)
}
#endif
