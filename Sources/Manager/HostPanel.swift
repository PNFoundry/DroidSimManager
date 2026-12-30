import SwiftUI
import Core

struct TextInputPanel: View {
    @Bindable var session: Session
    @Environment(\.dismiss) var dismiss
    @LocalState private var draft = ""
    @LocalState private var message = ""
    @LocalState private var busy = false
    private var running:Bool { session.phase == .running }
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text(tr("One-time text input","Разовый ввод текста")).font(.title2.bold())
                Spacer()
                Button(tr("Done","Готово")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Text(session.apk.name+" · "+session.id).lineLimit(1).font(.caption.monospaced()).textSelection(.enabled)
            Text(tr("Select a login field in Android. Enter test_user here and click Send. The text goes directly to the focused field without changing the clipboard.",
                    "Выберите поле логина в Android. Введите здесь test_user и нажмите «Отправить». Текст попадёт в активное поле без изменения буфера обмена."))
                .fixedSize(horizontal:false,vertical:true)
            Text(tr("The engine may log text. Never send passwords, tokens or personal data.",
                    "Движок может записать текст в журнал. Не отправляйте пароли, токены и личные данные."))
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
            if busy { ProgressView().controlSize(.small) }
            if !message.isEmpty { Text(message).font(.callout).textSelection(.enabled) }
        }.frame(width:465).padding(20).interactiveDismissDisabled(busy)
    }
}
