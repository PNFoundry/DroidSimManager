import SwiftUI
import Core

enum ReviewStatus:String,Codable,CaseIterable {
    case works,partial,unstable,fails,hung,untested,note
    var label:String {
        switch self {
        case .works:return tr("Works","Работает")
        case .partial:return tr("Partially works","Частично работает")
        case .unstable:return tr("Unstable","Нестабильно")
        case .hung:return tr("Hung after launch","Зависание после запуска")
        case .fails:return tr("Does not work","Не работает")
        case .untested:return tr("Needs testing","Требует проверки")
        case .note:return tr("Observation","Наблюдение")
        }
    }
    var color:Color {
        switch self {
        case .works:return .green
        case .partial,.unstable:return .orange
        case .fails,.hung:return .red
        case .untested:return .secondary
        case .note:return .blue
        }
    }
}
struct ObservationEntry:Identifiable,Codable {
    var id=UUID()
    var status:ReviewStatus
    var note:String
    var date=Date()
    var edited:Date?
    var agent=false
    var run:UUID
    var package:String,version:String,bytes:Int?,sha:String?
    var profile:String,mode:String,instance:String,conditions:String,manager:String,renderer:String
    var appName:String
    var linkedToAgent:Bool?
    var forcedStop:Bool?
    var requestedActivity:String?, observedActivity:String?
    var outcome:Outcome?,issue:String?,readyMS:Int?,durationMS:Int?,probe:String?
    var sourceIsAgent:Bool { agent || linkedToAgent == true || conditions.components(separatedBy:" · ").first == "MCP" }
    init(_ attempt:Attempt?,id:UUID,status:ReviewStatus,note:String,agent:Bool=false,name:String="") {
        run=id;self.status=status;self.note=note;self.agent=agent
        package=attempt?.package ?? "?";version=attempt?.version ?? "—"
        bytes=attempt?.apkBytes;sha=attempt?.apkSHA256
        profile=attempt?.profile ?? "";mode=attempt?.mode ?? "";instance=attempt?.instance ?? ""
        conditions=attempt?.conditions ?? ""
        let lines=attempt?.summary.components(separatedBy:"\n") ?? []
        manager=lines.first?.components(separatedBy:" · ").first ?? ""
        renderer=lines.first(where:{$0.hasPrefix("renderer = ")}) ?? ""
        requestedActivity=lines.first(where:{$0.hasPrefix("profile = ")})?.components(separatedBy:" · activity = ").dropFirst().first
        observedActivity=lines.first(where:{$0.hasPrefix("entry = ")}).map{String($0.dropFirst(8))}
        outcome=attempt?.outcome
        issue=attempt?.issue?.rawValue
        readyMS=attempt?.readyMS
        durationMS=attempt?.durationMS
        linkedToAgent=attempt?.isAgent
        forcedStop=attempt?.forcedStop
        probe=attempt?.probe?.rawValue
        appName=name
    }
    var detail:String { [manager,profile,mode,renderer,conditions,instance,observedActivity ?? "",sha ?? ""].filter{!$0.isEmpty}.joined(separator:" · ") }
    var stamp:String {
        let f=DateFormatter();f.locale=InterfaceLanguage.shared.locale
        f.dateFormat=InterfaceLanguage.shared.russian ? "dd.MM.yyyy, HH:mm":"yyyy-MM-dd HH:mm"
        return f.string(from:date)
    }
    func matches(_ file:APK)->Bool {
        guard let code=file.code,code != "?",package==file.package,version.hasSuffix(" #"+code) else {return false}
        return bytes==file.size
    }
}

@MainActor @Observable final class Reviews {
    static let shared=Reviews()
    private struct Legacy:Codable {let rating:ReviewStatus;let note:String;let date:Date}
    private let key="pn.functionalReviews.v1"
    private let url:URL
    private let store:UserDefaults
    private(set) var entries=[ObservationEntry]()
    private var locked=false
    var problem:String?
    init(url:URL?=nil,defaults:UserDefaults?=nil) {
#if PN_UI_TEST || PN_HISTORY_TEST || PN_AGENT_TEST
        self.url=url ?? FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        store=defaults ?? UserDefaults(suiteName:UUID().uuidString)!
#else
        self.url=url ?? FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("dev.pn.droidsim.manager/observations.json")
        store=defaults ?? .standard
#endif
        if FileManager.default.fileExists(atPath:self.url.path) {
            do {entries=try JSONDecoder().decode([ObservationEntry].self,from:Data(contentsOf:self.url))}
            catch {locked=true;problem=error.localizedDescription}
        }
    }
    func migrate(_ attempts:[Attempt]) {
        guard !locked,let bytes=store.data(forKey:key) else {return}
        do {
            let old=try JSONDecoder().decode([String:Legacy].self,from:bytes)
            var result=entries
            for (key,value) in old {
                guard let id=UUID(uuidString:String(key.dropFirst())) else {continue}
                let agent=key.first=="m"
                if result.contains(where:{$0.run==id && $0.agent==agent && $0.date==value.date}) {continue}
                var row=ObservationEntry(attempts.first{$0.id==id},id:id,status:value.rating,note:value.note,agent:agent)
                row.date=value.date
                result.append(row)
            }
            if commit(result.sorted{$0.date>$1.date}) { store.removeObject(forKey:key) }
        } catch {problem=error.localizedDescription}
    }
    @discardableResult private func commit(_ next:[ObservationEntry])->Bool {
        guard !locked else {return false}
        do {
            try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
            try JSONEncoder().encode(next).write(to:url,options:.atomic)
            entries=next;problem=nil;return true
        } catch {problem=error.localizedDescription;return false}
    }
    func clearJournal() throws {
        guard commit([]) else { throw PackageFailure.changed }
        store.removeObject(forKey:key)
    }
    // A run has a single technical record, independent of any later functional verdict.
    func recordAgentRuns(_ attempts:[Attempt]) {
        var known=Set(entries.filter(\.agent).map(\.run))
        var added=[ObservationEntry]()
        for run in attempts where run.isAgent && run.reviewable && known.insert(run.id).inserted {
            var row=ObservationEntry(run,id:run.id,status:.untested,note:"",agent:true)
            row.date=run.date
            added.append(row)
        }
        if !added.isEmpty { commit((added+entries).sorted{$0.date>$1.date}) }
    }
    func rateAgent(_ run:Attempt,status:ReviewStatus,note:String,name:String)->Bool {
        guard run.isAgent,run.reviewable,[.works,.partial,.unstable,.fails,.hung].contains(status),
              let index=entries.firstIndex(where:{$0.run==run.id && $0.agent}),entries[index].status == .untested else {return false}
        var next=entries
        next[index].status=status
        next[index].note=note
        next[index].appName=name
        next[index].edited=Date()
        return commit(next)
    }
    @discardableResult func save(_ entry:ObservationEntry)->Bool {
        guard !entry.sourceIsAgent,!entries.contains(where:{$0.agent && $0.run==entry.run}) else {return false}
        var updated=entries
        if let index=updated.firstIndex(where:{$0.id==entry.id}) {
            guard !updated[index].agent,updated[index].run==entry.run else {return false}
            updated[index]=entry;updated[index].edited=Date()
        } else {updated.insert(entry,at:0)}
        return commit(updated)
    }
    func delete(_ id:UUID) {
        guard entries.contains(where:{$0.id==id && !$0.sourceIsAgent}) else {return}
        commit(entries.filter{$0.id != id})
    }
    func latest(_ file:APK)->ObservationEntry? {entries.first{!$0.agent && $0.status != .note && $0.matches(file)}}
    func csv(_ rows:[ObservationEntry])->String {
        let f=ISO8601DateFormatter()
        var output=[["date","source","app","package","version","bytes","sha256","status","note","profile","mode","instance","conditions","manager","renderer","run","edited","requestedActivity","observedActivity","outcome","issue","readyMS","durationMS","probe","forcedStop"]]
        for row in rows {
            let a=[f.string(from:row.date),row.agent ? "MCP":"User",row.appName,row.package,row.version,row.bytes.map(String.init) ?? "",row.sha ?? ""]
            let settings=a+[row.status.rawValue,row.note,row.profile,row.mode,row.instance,row.conditions,row.manager,row.renderer,row.run.uuidString,row.edited.map{f.string(from:$0)} ?? ""]
            let metrics=[row.outcome?.rawValue ?? "",row.issue ?? "",row.readyMS.map(String.init) ?? "",row.durationMS.map(String.init) ?? "",row.probe ?? "",row.forcedStop.map(String.init) ?? ""]
            output.append(settings+[row.requestedActivity ?? "",row.observedActivity ?? ""]+metrics)
        }
        return ReportCSV.encode(output)
    }
}

private struct RatingChip:LayoutValueKey { static let defaultValue=false }
struct LeadingFlow:Layout {
    var spacing:CGFloat=14
    private func layout(_ width:CGFloat,_ views:Subviews)->([CGRect],CGSize) {
        var x:CGFloat=0,y:CGFloat=0,height:CGFloat=0,used:CGFloat=0
        var boxes=[CGRect]()
        for view in views {
            let ideal=view.sizeThatFits(.unspecified)
            var w=min(width,ideal.width)
            if view[RatingChip.self],width-x>=245 {w=min(w,width-x)}
            if x>0 && x+w>width {x=0;y+=height+4;height=0}
            let rect=CGRect(x:x,y:y,width:w,height:ideal.height)
            boxes.append(rect);height=max(height,ideal.height);used=max(used,rect.maxX);x+=w+spacing
        }
        return (boxes,CGSize(width:used,height:y+height))
    }
    func sizeThatFits(proposal:ProposedViewSize,subviews:Subviews,cache:inout ())->CGSize {
        layout(proposal.width ?? .infinity,subviews).1
    }
    func placeSubviews(in bounds:CGRect,proposal:ProposedViewSize,subviews:Subviews,cache:inout ()) {
        for (view,box) in zip(subviews,layout(bounds.width+0.5,subviews).0) {
            view.place(at:CGPoint(x:bounds.minX+box.minX,y:bounds.minY+box.minY),anchor:.topLeading,proposal:ProposedViewSize(box.size))
        }
    }
}
struct CatalogStatus:View {
    let m:Model
    let file:APK
    let report:Compatibility
    var body:some View {
        let latest=Reviews.shared.latest(file)
        if report.successes+report.failures>0 || latest != nil {
            LeadingFlow {
                if report.successes>0 {
                    Label(tr("Clean exits","Штатные завершения")+" · "+String(report.successes),systemImage:"checkmark.circle").foregroundStyle(.green)
                }
                if report.failures>0 { Text(report.label).foregroundStyle(.orange).help(report.label) }
                if let latest {
                    let title=[latest.status.label,latest.stamp,latest.note].filter{!$0.isEmpty}.joined(separator:" · ")
                    Button { m.focusReview=latest.id;m.page="matrix" } label:{
                        Text(title).lineLimit(1).foregroundStyle(latest.status.color)
                    }.buttonStyle(.plain).help(title).textSelection(.disabled).layoutValue(key:RatingChip.self,value:true)
                }
            }.font(.caption.weight(.medium)).fixedSize(horizontal:false,vertical:true)
        }
    }
}
