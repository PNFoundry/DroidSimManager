import SwiftUI
import Core

struct HostPanel: View {
    @Bindable var session: Session
    let m:Model
    @Environment(\.dismiss) var dismiss
    @LocalState private var source:MediaFile?
    @LocalState private var draft = ""
    @LocalState private var link = ""
    @LocalState private var confirmLink = false
    @LocalState private var message = ""
    @LocalState private var busy = false
    @LocalState private var drop = false
    private var running:Bool { session.phase == .running }
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text(tr("Mac integration","Интеграция с Mac")).font(.title2.bold())
                Spacer()
                Button(tr("Done","Готово")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Text(session.apk.name+" · "+session.id).lineLimit(1).font(.caption.monospaced()).textSelection(.enabled)
            ScrollView {
                VStack(alignment:.leading,spacing:14) {
                    mediaControls
                    fileControls
                    Divider()
            Text(tr("One-time text input","Разовый ввод текста")).font(.headline)
            Text(tr("Paste test text yourself. The engine can log it. Do not send passwords, tokens or personal data.",
                    "Вставьте тестовый текст вручную. Движок может записать его в лог. Не отправляйте пароли, токены и личные данные."))
                .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            HStack {
                TextField(tr("Text for the focused Android field","Текст для активного поля Android"),text:$draft)
                Button(tr("Send","Отправить")) {
                    let text=draft
                    draft=""
                    busy=true
                    Task {
                        defer { busy=false }
                        do {
                            try await session.engine.typeText(session.id,text)
                            message=tr("Sent to the engine","Передано движку")
                        } catch { message=tr("Input failed. Focus an editable field.","Не удалось ввести текст. Выберите поле ввода.") }
                    }
                }.disabled(!running || busy || !HostInput.allowed(draft))
            }
            Divider()
            Text(tr("Open in the Mac browser","Открыть в браузере Mac")).font(.headline)
            HStack {
                TextField("https://example.org/",text:$link)
                Button(tr("Review…","Проверить…")) { confirmLink=true }.disabled(HostInput.web(link)==nil)
            }
            Text(tr("HTTPS only. No credentials, ports, query or fragment.",
                    "Только HTTPS без учётных данных, порта, параметров и фрагмента.")).font(.caption).foregroundStyle(.secondary)
            if busy { ProgressView().controlSize(.small) }
            if !message.isEmpty { Text(message).font(.callout).textSelection(.enabled) }
                }.padding(.trailing,8)
            }
        }.frame(width:545,height:475).padding(20).interactiveDismissDisabled(busy)
        .confirmationDialog(tr("Open this address in your default browser?","Открыть адрес в браузере по умолчанию?"),
                            isPresented:$confirmLink,titleVisibility:.visible) {
            Button(tr("Open","Открыть")) {
                if let url=HostInput.web(link),!NSWorkspace.shared.open(url) { message=tr("Browser unavailable","Браузер недоступен") }
            }
            Button(cancel,role:.cancel) {}
        } message: { Text(HostInput.web(link)?.absoluteString ?? "") }
    }

    private func library() {
        m.storage.opened=nil
        m.storage.selected=session.id
        dismiss()
        m.page="media"
    }
    private var mediaControls:some View {
        VStack(alignment:.leading) {
            Button(tr("Open instance storage","Открыть хранилище экземпляра")) { library() }
            Text(tr("Browse folders, add files and export downloads.","Просмотр папок, добавление файлов и экспорт загрузок.")).font(.caption)
            TransferBanner(session:session)
        }
    }
    private func review(_ url:URL) {
        do { source=try MediaFile.picked(url); message="" }
        catch { source=nil;message=mediaError(error) }
    }
    private var fileControls:some View {
        let limit=min(TransferLimits.current.manual,TransferLimits.current.batch)
        return GroupBox {
            VStack(alignment:.leading,spacing:8) {
                Text(tr("Manual transfer","Передача файлов вручную")).font(.headline)
                Text(tr("Drop a file. Media goes to its category, other files to Download.",
                        "Перетащите файл. Медиа попадут в свою категорию, остальные файлы в Download.")+" · "+mediaBytes(limit))
                    .font(.caption).fixedSize(horizontal:false,vertical:true)
                HStack {
                    Button(tr("Import…","Импорт…")) {
                        let picker=NSOpenPanel()
                        picker.resolvesAliases=false
                        picker.begin { if $0 == .OK,let url=picker.url { review(url) } }
                    }.disabled(!running)
                    Button(tr("Export…","Экспорт…")) { library() }
                }
                if let source {
                    Text(source.name+" · "+mediaBytes(source.size)+" → "+source.directory).font(.caption).lineLimit(2)
                    Text(source.size>limit ? mediaError(HostError.limit):tr("Only share trusted files. The app can read this copy.",
                         "Приложение сможет прочитать копию. Передавайте только доверенные файлы.")).foregroundStyle(.orange).font(.caption)
                    HStack {
                        Button(cancel) { self.source=nil }
                        Button(tr("Copy to this instance","Копировать в этот экземпляр")) {
                            self.source=nil
                            session.sendMedia([source])
                        }.buttonStyle(.borderedProminent).disabled(!running || source.size>limit || source.size==0)
                    }
                }
            }.frame(maxWidth:.infinity,alignment:.leading).padding(5)
        }.disabled(busy || session.transferring)
        .overlay { if drop { RoundedRectangle(cornerRadius:8).stroke(.indigo,lineWidth:3) } }
        .dropDestination(for:URL.self) { urls,_ in
            guard !busy,!session.transferring,running,urls.count==1,let url=urls.first,url.isFileURL else { return false }
            review(url)
            return true
        } isTargeted: { drop=$0 }
    }
}
