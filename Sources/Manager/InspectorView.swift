import SwiftUI
import Core
import ImageIO

extension InspectorPage {
    var title:String {
        switch self {
        case .overview: tr("Overview","Обзор")
        case .manifest: "AndroidManifest.xml"
        case .permissions: tr("Permissions","Разрешения")
        case .activities: "Activities"
        case .services: "Services"
        case .receivers: "Broadcast Receivers"
        case .providers: "Content Providers"
        case .filters: "Intent Filters"
        case .links: "Deep & App Links"
        case .signature: tr("Signing certificate","Подпись")
        case .files: tr("All files","Все файлы")
        case .dex: "DEX"
        case .libraries: tr("Native libraries","Библиотеки")
        case .resources: tr("Resources","Ресурсы")
        }
    }
}

@MainActor @Observable final class InspectorModel {
    var url:URL?
    var result:Inspection?
    var error:String?
    var loading = false
    var section:InspectorPage = .overview
    var query = ""
    var sequence = UUID()
    private var worker:Task<Void,Never>?

    func open(_ url:URL) {
        worker?.cancel()
        sequence = UUID()
        let current = sequence
        self.url = url
        section = .overview
        query = ""
        result = nil
        error = nil
        guard url.isFileURL, url.pathExtension.lowercased()=="apk" else {
            loading = false
            error = tr("Choose a local .apk file.","Выберите локальный файл .apk.")
            return
        }
        loading = true
        worker = Task {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                let report = try await Inspection.inspect(url,tools:Tools.scoped(Maintenance.activeHome))
                guard current == sequence else { return }
                result = report
            } catch {
                guard current == sequence else { return }
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
            loading = false
        }
    }
    func cancel() { sequence = UUID(); worker?.cancel(); loading = false }
    func choose() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.init(filenameExtension:"apk") ?? .data]
        p.begin { if $0 == .OK, let url = p.url { self.open(url) } }
    }
}

struct InspectorView: View {
    @Bindable var model: InspectorModel
    let m:Model
    @FocusState private var sectionsFocused:Bool
    @LocalState private var dropping = false
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                VStack(alignment:.leading,spacing:4) {
                    Text("APK Inspector").font(.title.bold())
                    Text(model.url?.lastPathComponent ?? tr("Static analysis","Статический анализ"))
                        .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                }
                Spacer()
                if model.loading { Button(cancel) { model.cancel() } }
                Button(tr("Inspect another APK…","Исследовать другой APK…"),systemImage:"folder") { model.choose() }
            }
            Text(tr("Technical details only. Inspection does not launch the app.","Здесь можно изучить APK без запуска приложения.")).foregroundStyle(.secondary)
            if let url=model.url {
                HStack {
                    Button(m.engine==nil ? tr("Set up for launch…","Настроить запуск…") : launch) { m.receive(url,preferred:"launch") }.buttonStyle(.borderedProminent)
                    Button(tr("Add to catalog…","Добавить в каталог…")) { m.receive(url,preferred:"add") }
                }.disabled(model.loading || m.checking)
            }
            if let report = model.result {
                HStack(alignment:.top,spacing:14) {
                    List(InspectorPage.allCases,id:\.self,selection:$model.section) { item in
                        Text(item.title).font(.callout).tag(item)
                    }.listStyle(.sidebar).frame(width:177)
                        .focused($sectionsFocused)
                        .onAppear { sectionsFocused=true }
                    InspectorDetail(report:report,section:model.section,query:$model.query)
                        .id(model.section).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                }.onChange(of:model.section) { _,_ in model.query = "" }
            } else if model.loading {
                ProgressView(tr("Reading APK and checking signature…","Чтение APK и проверка подписи…")).frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                ContentUnavailableView(tr("Drop one APK here","Перетащите сюда один APK"),systemImage:"doc.text.magnifyingglass",
                   description:Text(model.error ?? tr("No installation or Android launch. Analysis stays on this Mac.",
                                                     "Локальный анализ без установки и запуска приложения.")))
                    .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.center)
            }
        }.padding(20).overlay { if dropping { RoundedRectangle(cornerRadius:12).stroke(.indigo,lineWidth:3) } }
        .dropDestination(for:URL.self) { urls,_ in
            return m.dropAPKs(urls)
        } isTargeted: { dropping = $0 }
    }
}

struct InspectorDetail: View {
    let report:Inspection
    let section:InspectorPage
    @Binding var query:String
    @LocalState private var problem:String?
    @LocalState private var preview:Member?

    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text(section.title).font(.headline)
                Spacer()
                if section == .manifest, let xml = report.manifest?.xml {
                    Button { copyText(xml) } label: { Image(systemName:"doc.on.doc") }.help(tr("Copy XML","Копировать XML"))
                    Button(tr("Save XML…","Сохранить XML…")) {
                        save("AndroidManifest.xml",.xml) { url in
                            Task {
                                do { try await Task.detached { try xml.write(to:url,atomically:true,encoding:.utf8) }.value }
                                catch { problem = error.localizedDescription }
                            }
                        }
                    }
                }
            }
            if let problem { Text(problem).foregroundStyle(.orange) }
            if section == .overview { overview }
            else if section == .signature {
                Text(verification).bold().foregroundStyle(report.verified == true ? Color.green : .orange)
                Text(tr("Signature validity does not establish trust in the publisher.","Проверка подписи не доказывает надёжность издателя."))
                ScrollView { Text(verbatim:report.signature).font(.caption.monospaced()).textSelection(.enabled) }
            } else {
                TextField(tr("Filter by text","Поиск по тексту"),text:$query).textFieldStyle(.roundedBorder)
                switch section {
                case .files,.dex,.libraries,.resources: files
                default:
                    if let manifest = report.manifest {
                        if section == .links {
                            Text(tr("Manifest declarations only. Domain verification has not been checked.",
                                    "Декларации манифеста. Подтверждение доменов не проверялось.")).font(.caption)
                        }
                        if section == .manifest {
                            Text(tr("Reconstructed XML · resource IDs may be numeric","Восстановленный XML · ресурсы могут быть обозначены числовыми ID")).font(.caption)
                        }
                        InspectorLines(lines:section == .manifest ? manifest.xml.components(separatedBy:"\n") : manifest.sections[section] ?? [],
                                       xml:section == .manifest,query:query)
                    } else { Text(report.manifestError ?? "aapt2").foregroundStyle(.orange).textSelection(.enabled) }
                }
            }
        }.sheet(item:$preview) { member in PreviewPane(report:report,member:member) }
    }

    var verification:String {
        switch report.verified {
        case true: tr("Signature verified","Подпись проверена")
        case false: tr("Signature verification failed","Подпись не прошла проверку")
        default: tr("Signature not verified","Подпись не проверена")
        }
    }
    var overview:some View {
        let a = report.apk
        return ScrollView {
            VStack(alignment:.leading,spacing:13) {
                Text(a.name).font(.title2.bold())
                Text(a.package ?? "—").monospaced()
                Divider()
                LabeledContent("Version",value:"\(a.version ?? "—")  ·  #\(a.code ?? "—")")
                LabeledContent("Min SDK / Target SDK",value:"\(a.minSDK ?? "—") / \(report.manifest?.targetSDK ?? "—")")
                LabeledContent("ABI",value:a.abi ?? "—")
                LabeledContent(tr("Size","Размер"),value:ByteCountFormatter.string(fromByteCount:Int64(a.size),countStyle:.file))
                LabeledContent("Files / DEX / .so",value:"\(report.members.count) / \(report.dex.count) / \(report.libraries.count)")
                Divider()
                HStack {
                    Text("SHA-256 · APK").bold()
                    Spacer()
                    Button { copyText(report.sha256) } label: { Image(systemName:"doc.on.doc") }
                }
                Text(report.sha256).font(.callout.monospaced()).fixedSize(horizontal:false,vertical:true)
                Label(verification,systemImage:report.verified == true ? "checkmark.seal":"exclamationmark.triangle")
                    .foregroundStyle(report.verified == true ? Color.green : .orange)
                if let error = report.manifestError { Text(error).foregroundStyle(.orange) }
            }.textSelection(.enabled).padding(6)
        }
    }
    var files:some View {
        let list:[Member] = switch section {
        case .dex: report.dex
        case .libraries: report.libraries
        case .resources: report.resources
        default: report.members
        }
        let items = query.isEmpty ? list : list.filter { $0.name.localizedCaseInsensitiveContains(query) }
        return VStack(alignment:.leading) {
            Text("\(items.count) / \(list.count)").font(.caption).foregroundStyle(.secondary)
            List(items) { file in
                HStack {
                    Text(file.name).font(.caption.monospaced()).textSelection(.enabled)
                    Spacer()
                    Text(ByteCountFormatter.string(fromByteCount:Int64(file.size),countStyle:.file)).font(.caption)
                    if file.isResource && !file.name.hasSuffix("/") {
                        Button { preview=file } label: { Image(systemName:"eye") }.buttonStyle(.borderless)
                    }
                }
            }
        }
    }
}

private struct InspectorLines: View {
    let lines:[String]
    let xml:Bool
    let query:String
    var body: some View {
        let matches = query.isEmpty ? Array(lines.indices) : lines.indices.filter { lines[$0].localizedCaseInsensitiveContains(query) }
        return VStack(alignment:.leading) {
            Text("\(matches.count) / \(lines.count)").font(.caption).foregroundStyle(.secondary)
            ScrollView {
                LazyVStack(alignment:.leading,spacing:xml ? 4 : 12) {
                    ForEach(matches,id:\.self) { i in
                        if xml {
                            HStack(alignment:.firstTextBaseline,spacing:8) {
                                Text(String(i+1)).foregroundStyle(.secondary).frame(width:42,alignment:.trailing)
                                Text(Self.color(lines[i],query:query)).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                            }.font(.system(.caption,design:.monospaced))
                        } else {
                            Text(verbatim:lines[i]).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                            Divider()
                        }
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(8)
            }.id(query).background(Color(nsColor:.textBackgroundColor),in:RoundedRectangle(cornerRadius:8))
        }
    }
    static func color(_ line:String,query:String) -> AttributedString {
        let text = String(line.prefix(8192))
        var row = AttributedString(text)
        for (regex,color) in [(#"</?[\w?.:-]+"#,Color.purple),(#"[\w:.-]+(?==)"#,.blue),(#""[^"]*""#,.green)] {
            var start = text.startIndex
            while let range = text.range(of:regex,options:.regularExpression,range:start..<text.endIndex) {
                if let part = Range(range,in:row) { row[part].foregroundColor=color }
                start=range.upperBound
            }
        }
        if !query.isEmpty,let part = row.range(of:query,options:.caseInsensitive) { row[part].backgroundColor = .yellow.opacity(0.45) }
        if line.utf8.count > text.utf8.count { row += AttributedString("…") }
        return row
    }
}

private struct PreviewPane: View {
    let report:Inspection
    let member:Member
    @Environment(\.dismiss) var dismiss
    @LocalState private var text:String?
    @LocalState private var image:NSImage?
    var body: some View {
        VStack(alignment:.leading) {
            HStack {
                Text(member.name).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button(tr("Done","Готово")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            if let image { Image(nsImage:image).resizable().scaledToFit() }
            else if let text { ScrollView { Text(verbatim:text).font(.caption.monospaced()).textSelection(.enabled) } }
            else { ProgressView() }
            Spacer()
        }.padding().frame(width:600,height:410)
        .task {
            do {
                switch try await report.preview(member) {
                case .text(let s): text=s
                case .image(let bytes):
                    let thumb = await Task.detached { thumbnail(bytes,1024) }.value
                    if let thumb { image=NSImage(cgImage:thumb,size:.zero) } else { text=tr("Preview unavailable","Нет предпросмотра") }
                }
            } catch { text=error.localizedDescription }
        }
    }
}
