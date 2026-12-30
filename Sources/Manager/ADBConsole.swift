import SwiftUI
import Core

struct CommandHelp:View {
    let name:String,syntax:String,detail:String,examples:[String]
    let select:(String)->Void
    @LocalState private var visible=false
    var body:some View {
        Button { visible=true } label:{ Label(name,systemImage:"info.circle") }
            .help(detail)
            .popover(isPresented:$visible) {
                VStack(alignment:.leading,spacing:10) {
                    Text(name).font(.headline)
                    Text(detail).fixedSize(horizontal:false,vertical:true)
                    Text(syntax).font(.body.monospaced())
                    Divider()
                    Text(tr("Insert an example without running it","Подставить пример без выполнения")).foregroundStyle(.secondary)
                    ForEach(examples,id: \.self) { example in
                        Button { visible=false;select(example) } label:{
                            Label(example,systemImage:"plus.circle").font(.callout.monospaced())
                        }.buttonStyle(.link)
                    }
                }.lineLimit(nil).padding().frame(width:410,alignment:.leading)
            }
    }
}

struct ADBConsole:View {
    @Bindable var session:Session
    @LocalState private var focus=0
    private var ready:Bool { session.phase == .running && session.endpoint != nil && !session.connecting }
    private func insert(_ command:String) {
        session.adbLine=command
        session.commands.resetCursor()
        focus+=1
    }
    var body:some View {
        VStack(alignment:.leading,spacing:9) {
            Text(session.adb == nil ? tr("Requires ADB and a verified CLI / apksim version.","Нужны ADB и проверенная версия CLI / apksim.") :
                 tr("Enter one command without adb shell. ↑ ↓ History","Введите одну команду без adb shell. ↑ ↓ История")).foregroundStyle(.secondary)
            LeadingFlow(spacing:8) {
                CommandHelp(name:"getprop",syntax:"getprop [key]",detail:tr("Read a property by key, such as the model or Android version.","Чтение свойства по ключу, например модели или версии Android."),examples:["getprop ro.droidsim","getprop ro.product.model","getprop ro.build.version.release"],select:insert)
                CommandHelp(name:"dumpsys",syntax:"dumpsys <service> [args]",detail:tr("Inspect a service. Choose battery, window or activity.","Состояние службы. battery — батарея, window — окна, activity — экраны приложений."),examples:["dumpsys activity activities","dumpsys battery","dumpsys window"],select:insert)
                CommandHelp(name:"pm list packages",syntax:"pm list packages [-3]",detail:tr("List installed packages. Use -3 for third-party apps.","Список установленных пакетов. Флаг -3 оставляет сторонние приложения."),examples:["pm list packages","pm list packages -3"],select:insert)
                CommandHelp(name:"settings get",syntax:"settings get <system|secure|global> <key>",detail:tr("Read a setting by namespace and key. Available keys depend on the engine.","Чтение настройки по разделу и ключу. Набор ключей зависит от движка."),examples:["settings get system screen_brightness"],select:insert)
            }.frame(maxWidth:.infinity,alignment:.leading).disabled(!ready)
            GeometryReader { area in
                SessionOutput(text:session.console,follow:true)
                    .frame(width:area.size.width,height:area.size.height)
                    .clipShape(RoundedRectangle(cornerRadius:10))
            }
            HStack {
                CommandField(session:session,line:session.adbLine,focus:focus,ready:ready).frame(height:24)
                if session.connecting { ProgressView().controlSize(.small) }
                Button(tr("Send","Выполнить")) { session.send(session.adbLine);focus+=1 }
                    .disabled(!ready || session.adbLine.trimmingCharacters(in:.whitespaces).isEmpty)
            }
        }
    }
}

// Handle navigation in the native field editor before it moves the insertion point.
private struct CommandField:NSViewRepresentable {
    let session:Session,line:String,focus:Int,ready:Bool
    func makeCoordinator()->Delegate { Delegate(session) }
    func makeNSView(context:Context)->NSTextField {
        let field=NSTextField()
        field.usesSingleLineMode=true
        field.placeholderString="getprop ro.droidsim"
        field.delegate=context.coordinator
        field.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        return field
    }
    func updateNSView(_ field:NSTextField,context:Context) {
        field.isEnabled=ready
        if field.stringValue != line { field.stringValue=line }
        if ready && context.coordinator.focus != focus {
            context.coordinator.focus=focus
            field.window?.makeFirstResponder(field)
        }
    }
    final class Delegate:NSObject,NSTextFieldDelegate {
        let session:Session
        var focus=0
        init(_ session:Session) { self.session=session }
        func controlTextDidChange(_ notification:Notification) {
            if let field=notification.object as? NSTextField { session.adbLine=field.stringValue }
        }
        func control(_ control:NSControl,textView:NSTextView,doCommandBy commandSelector:Selector)->Bool {
            switch commandSelector {
            case #selector(NSResponder.insertNewline(_:)):
                focus = -1
                session.send(session.adbLine)
                return true
            case #selector(NSResponder.moveUp(_:)),#selector(NSResponder.moveDown(_:)):
                let previous=commandSelector == #selector(NSResponder.moveUp(_:))
                let value=session.commands.navigate(previous:previous,draft:session.adbLine)
                session.adbLine=value
                textView.string=value
                textView.setSelectedRange(NSRange(location:value.utf16.count,length:0))
                return true
            default:return false
            }
        }
    }
}
