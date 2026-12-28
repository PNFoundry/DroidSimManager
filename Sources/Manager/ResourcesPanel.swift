import SwiftUI
import Core

struct ResourcesPanel:View {
    let m:Model
    @AppStorage("pn.resourceSeconds") private var seconds=2
    @LocalState private var readings=[String:ResourceSample]()
    private let intervals=[2,5,10,30]
    private func size(_ n:Int64)->String { ByteCountFormatter.string(fromByteCount:n,countStyle:.memory) }
    private func line(_ cpu:Double?,_ bytes:Int64)->String {
        (cpu.map{String(format:"%.1f%%",$0)} ?? "—")+"   ·   "+size(bytes)
    }
    private func row(_ session:Session)->some View {
        let value=readings[session.id]
        let name=[session.apk.name,session.apk.named?.name ?? session.apk.version,session.profile].compactMap{$0}.joined(separator:" · ")
        let metric=value.map{line($0.cpu,$0.bytes)} ?? "—"
        let peak=value.map{size($0.peak)} ?? "—"
        let hint=session.instanceLabel+" · PID "+String(session.processID ?? 0)+" · "+tr("Peak ","Пик ")+peak
        return Button {
            m.page=m.agent.sessions.values.contains(where:{$0===session}) ? "mcp":session.id
        } label:{
            VStack(alignment:.leading,spacing:1) {
                Text(name).font(.caption.bold()).lineLimit(1).truncationMode(.middle)
                Text(metric).monospacedDigit().foregroundStyle(.secondary)
            }.frame(maxWidth:.infinity,alignment:.leading)
        }.buttonStyle(.plain).help(hint)
    }
    var body:some View {
        let active=(m.sessions+m.agent.sessions.values.sorted{$0.id<$1.id}).filter{$0.phase.active}
        let roots=Dictionary(uniqueKeysWithValues:active.compactMap { s in s.processID.map{(s.id,$0)} })
        let interval=intervals.contains(seconds) ? seconds:2
        if !active.isEmpty {
            VStack(alignment:.leading,spacing:5) {
                HStack {
                    Text(tr("CPU · RAM","ЦП · ОЗУ")).font(.caption.bold())
                    Spacer()
                    Picker(tr("Sample interval","Интервал замеров"),selection:$seconds) {
                        ForEach(intervals,id:\.self){ Text(String($0)+tr(" s"," с")).tag($0) }
                    }.labelsHidden().controlSize(.small).fixedSize()
                }
                ScrollView {
                    VStack(alignment:.leading,spacing:4) {
                        ForEach(active) { session in
                            row(session)
                        }
                    }
                }.frame(height:CGFloat(min(active.count,3))*37)
                if active.count>1, readings.count==active.count,Set(readings.keys)==Set(roots.keys) {
                    let values=readings.values
                    Text("Σ  "+line(values.contains{$0.cpu==nil} ? nil:values.compactMap(\.cpu).reduce(0,+),values.map(\.bytes).reduce(0,+)))
                        .fontWeight(.medium).monospacedDigit()
                }
                Divider()
            }.font(.caption).lineLimit(1).minimumScaleFactor(0.8)
            .task(id:"\(interval)"+roots.sorted{$0.key<$1.key}.map{"\($0.key):\($0.value)"}.joined()) {
                readings=[:]
                guard !roots.isEmpty else { return }
                while !Task.isCancelled {
                    let previous=readings
                    let fresh=await Task.detached(priority:.utility) { ResourceSample.sample(roots,previous:previous) }.value
                    guard !Task.isCancelled else { return }
                    readings=fresh
                    try? await Task.sleep(for:.seconds(interval))
                }
            }.onDisappear { readings=[:] }
        }
    }
}
