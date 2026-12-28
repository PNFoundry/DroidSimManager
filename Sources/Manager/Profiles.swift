import SwiftUI
import Core

struct IntervalMenu:View {
    @AppStorage("catalogRefreshSeconds") private var seconds = 10
    @LocalState private var custom = ""
    @LocalState private var editing = false
    var body: some View {
        Menu {
            ForEach([10,60,3600,0],id:\.self) { value in
                Button {
                    seconds=value
                } label: {
                    let text = intervalTitle(value)
                    if seconds==value { Label(text,systemImage:"checkmark") } else { Text(text) }
                }
            }
            Divider()
            Button(tr("Custom…","Свой интервал…")) {
                custom=CatalogInterval.label(seconds > 0 ? seconds : 10)
                editing=true
            }
        } label: {
            Label(seconds == 0 ? tr("Off","Выкл.") : CatalogInterval.label(seconds), systemImage:"timer")
        }.fixedSize().help(tr("Automatic folder refresh","Автообновление папки"))
        .popover(isPresented:$editing) {
            VStack(alignment:.leading,spacing:10) {
                Text(tr("Refresh interval","Интервал обновления")).font(.headline)
                TextField("1s / 5m / 24h",text:$custom).textFieldStyle(.roundedBorder)
                    .onSubmit { apply() }
                Text(tr("Use seconds, minutes or hours (1s to 8760h).","Секунды, минуты или часы (от 1s до 8760h)."))
                    .font(.caption).foregroundStyle(CatalogInterval.parse(custom) == nil ? Color.orange : .secondary)
                HStack {
                    Spacer()
                    Button(cancel) { editing=false }.keyboardShortcut(.cancelAction)
                    Button(tr("Apply","Применить")) { apply() }
                        .keyboardShortcut(.defaultAction).disabled(CatalogInterval.parse(custom) == nil)
                }
            }.padding(16).frame(width:305)
        }
    }
    private func intervalTitle(_ seconds:Int) -> String {
        switch seconds {
        case 10: return tr("10 seconds","10 секунд")
        case 60: return tr("1 minute","1 минута")
        case 3600: return tr("1 hour","1 час")
        default: return tr("Off","Отключено")
        }
    }
    private func apply() {
        guard let value=CatalogInterval.parse(custom) else { return }
        seconds=value
        editing=false
    }
}

struct LaunchButton:View {
    let m:Model
    let file:APK
    let live:[Session]
    let duplicate:Bool

    var body:some View {
        let saved=m.instances.list(file)
        Menu {
            ForEach(live) { session in
                Button(tr("Open · ","Открыть · ") + session.instanceLabel) { m.page=session.id }
            }
            if !live.isEmpty { Divider() }
            if !live.contains(where:{ $0.id == file.instance }) {
                Button(tr("Launch options…","Параметры запуска…")) { m.launchOptions=file }
            }
            if !live.contains(where:{$0.id==file.separateID}) {
                Button(tr("Separate for this APK…","Отдельно для этого APK…")) {
                    var build=file.primary
                    build.separateData=true
                    m.launchOptions=build
                }
            }
            ForEach(saved) { slot in
                if !live.contains(where:{ $0.apk.named?.id == slot.id }) {
                    Button(slot.name + " · " + slot.profile + "…") {
                        var selected=file
                        selected.named=slot
                        m.launchOptions=selected
                    }
                }
            }
            Button(tr("New instance…","Новый экземпляр…"), systemImage:"plus") {
                var selected=file
                selected.named=NamedInstance(name:"",profile:m.profile)
                m.launchOptions=selected
            }
        } label: {
            Text(live.isEmpty ? launch : tr("Open","Открыть"))
        } primaryAction: {
            if let session=live.first { m.page=session.id }
            else if duplicate || file.intelOnly || !saved.isEmpty { m.launchOptions=file }
            else { m.launch(file) }
        }
        .buttonStyle(.borderedProminent).fixedSize()
        .disabled(m.checking || (file.hasActivities == false && live.isEmpty))
        .help(tr("Use the arrow to run another instance","Нажмите стрелку, чтобы запустить ещё один экземпляр"))
    }
}

enum InstanceChoice:Hashable { case main, path, named(UUID), create }

struct FoldControls:View {
    @Bindable var session:Session
    var body:some View {
        VStack(alignment:.leading,spacing:5) {
            HStack {
                Text(tr("Display","Экран")).font(.headline)
                Text(session.displaySize?.pixels ?? "—").monospacedDigit()
                Button { session.updateDisplay() } label: { Image(systemName:"arrow.clockwise") }.help(refresh)
                Spacer()
                ForEach(DisplayWidth.allCases,id:\.rawValue) { option in
                    Button(title(option)) { session.updateDisplay(option) }
                        .help(option.pixels)
                }
            }.disabled(session.readingDisplay)
            if let message=session.displayMessage {
                HStack {
                    Text(message).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)
                    Button(tr("Retry","Повторить")) {session.updateDisplay()}
                }
            }
            Text(tr("Changes display size only. Android may recreate the screen. Save your work first.",
                    "Меняется только размер экрана. Android может пересоздать экран. Сначала сохраните изменения."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }.onAppear { session.updateDisplay() }
    }
    private func title(_ width:DisplayWidth) -> String {
        switch width {
        case .narrow: return tr("Narrow","Узкий")
        case .medium: return tr("Medium","Средний")
        case .wide: return tr("Unfolded","Раскрыт")
        }
    }
}
