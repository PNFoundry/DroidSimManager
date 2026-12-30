import SwiftUI
import Core

struct IncomingAPK:Identifiable {
    let id=UUID()
    let url:URL
    var preferred:String?=nil
}

extension Model {
    func receive(_ url:URL, preferred:String?=nil) {
        guard url.isFileURL, url.pathExtension.lowercased()=="apk", !closing else { return }
        guard !servicing,!setupRunning,launchOptions==nil,incoming==nil else {
            notice=tr("Finish the current operation and reopen the APK.","Завершите текущую операцию и откройте APK снова.")
            return
        }
        awaitingTools=nil
        incoming=IncomingAPK(url:url,preferred:preferred)
    }

    func chooseAPK() {
        guard !closing,!servicing,!setupRunning else { return }
        let picker=NSOpenPanel()
        picker.allowedContentTypes=[.init(filenameExtension:"apk") ?? .data]
        if picker.runModal() == .OK, let url=picker.url { receive(url) }
    }

    func dropAPKs(_ urls:[URL])->Bool {
        guard !urls.isEmpty, urls.allSatisfy({ $0.isFileURL && $0.pathExtension.lowercased()=="apk" }) else { return false }
        if urls.count==1 { receive(urls[0]) }
        else { add(urls) }
        return true
    }
}

struct FirstSteps:View {
    let m:Model
    private var ready:Bool { m.engine != nil && !m.checking }
    var body:some View {
        GeometryReader { area in
            ScrollView {
                VStack(spacing:16) {
                    Text(tr("Launch your first APK","Запустите первый APK")).font(.title2.bold())
                    VStack(alignment:.leading,spacing:12) {
                        HStack {
                            Label(tr("Prepare Android tools","Подготовьте компоненты Android"),systemImage:ready ? "checkmark.circle.fill":"1.circle")
                            Spacer()
                            Button(ready ? toolsTitle : tr("Set up…","Настроить…")) { m.page="tools" }
                                .buttonStyle(.borderedProminent).tint(ready ? Color.secondary : .indigo).disabled(m.checking)
                        }
                        Divider()
                        HStack {
                            Label(tr("Choose a folder for your APKs","Выберите папку для APK"),systemImage:m.folder != nil ? "checkmark.circle.fill":"2.circle")
                            Spacer()
                            Button(choose,action:m.choose)
                        }
                        Divider()
                        Label(tr("Click Launch next to an app in the list.","Нажмите «Запустить» рядом с приложением в списке."),systemImage:"3.circle")
                    }.padding(16).background(.background,in:RoundedRectangle(cornerRadius:12))
                    HStack {
                        Button(tr("Open one APK…","Открыть один APK…")) { m.chooseAPK() }.buttonStyle(.borderedProminent)
                        Text(tr("or drop it here","или перетащите файл сюда")).foregroundStyle(.secondary)
                    }
                    HStack {
                        Text(tr("Try a sample","Попробуйте")).foregroundStyle(.secondary)
                        Link("Shattered Pixel Dungeon ↗",destination:URL(string:"https://f-droid.org/packages/com.shatteredpixel.shatteredpixeldungeon/")!)
                        Link("Telegram ↗",destination:URL(string:"https://telegram.org/android")!)
                    }.font(.callout)
                }.frame(maxWidth:510).padding(.vertical,8).frame(maxWidth:.infinity,minHeight:area.size.height)
            }
        }
    }
}

struct APKActions:View {
    let m:Model
    let item:IncomingAPK
    @AppStorage("pn.apkAction") private var saved=""
    @LocalState private var remember=false
    @LocalState private var busy=false
    @LocalState private var error:String?
    private var order:[String] {
        let options=["launch","add","inspect"]
        if let preferred=item.preferred { return [preferred] }
        let first=saved
        return options.filter{$0==first}+options.filter{$0 != first}
    }
    private func finish(_ key:String) {
        if item.preferred==nil { saved=remember ? key : "" }
        m.incoming=nil
    }
    private func run() {
        guard m.canContinueAPK else {
            finish("launch")
            m.awaitingTools=item.url
            m.page="tools"
            return
        }
        busy=true
        Task {
            defer { busy=false }
            do {
                let apk=try await m.scanner.single(item.url,tool:m.tools.aapt)
                guard m.incoming?.id==item.id, m.canContinueAPK else { return }
                finish("launch")
                if let live=m.sessions.first(where:{ $0.apk.id==apk.id && $0.phase.active }) {
                    m.page=live.id
                } else if apk.hasActivities != false && (apk.intelOnly || !m.instances.list(apk).isEmpty ||
                            (apk.package != nil && m.files.contains { $0.id != apk.id && $0.package==apk.package })) {
                    m.afterChooser=apk
                } else { m.launch(apk) }
            } catch {
                self.error=tr("Could not read the APK. Check the file or inspect it.","Не удалось прочитать APK. Проверьте файл или откройте его в Inspector.")+" "+error.localizedDescription
            }
        }
    }
    private func add() {
        var target=m.folder
        if target==nil {
            let picker=NSOpenPanel()
            picker.canChooseDirectories=true
            picker.canChooseFiles=false
            picker.message=tr("Choose a folder for your APK catalog.","Выберите папку для каталога APK.")
            guard picker.runModal() == .OK, let url=picker.url else { return }
            target=url
        }
        guard let target else { return }
        busy=true
        Task {
            defer { busy=false }
            do {
                if item.url.deletingLastPathComponent().resolvingSymlinksInPath().path != target.resolvingSymlinksInPath().path {
                    try await m.scanner.copy([item.url],into:target)
                }
                finish("add")
                m.page="catalog"
                m.select(target)
            } catch { self.error=error.localizedDescription }
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Label(item.url.lastPathComponent,systemImage:"shippingbox.fill").font(.title3.bold()).lineLimit(2).truncationMode(.middle)
            Text(item.url.deletingLastPathComponent().path).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
            if item.preferred==nil {
                Text(tr("What would you like to do?","Что вы хотите сделать?")).font(.headline)
            }
            ForEach(order,id:\.self) { key in
                switch key {
                case "launch":
                    action(m.engine != nil ? tr("Launch app","Запустить приложение") : tr("Set up for launch…","Настроить запуск…"),
                           "play.fill",m.engine != nil ? tr("Without adding it to the catalog","Без добавления в каталог") :
                           tr("Check Android CLI and apksim, then return here","Проверить Android CLI и apksim и вернуться к файлу"),run)
                        .disabled(m.checking || m.storage.busy)
                case "add":
                    action(tr("Add to catalog","Добавить в каталог"),"folder.badge.plus",
                           m.folder.map{tr("Copy to ","Скопировать в ")+$0.path} ?? tr("Choose a folder for your APKs","Выбрать папку для APK"),add)
                default:
                    action(tr("Inspect APK","Исследовать APK"),"doc.text.magnifyingglass",
                           tr("Read technical details without launching","Посмотреть технические сведения без запуска")) {
                        finish("inspect")
                        m.inspect(item.url)
                    }
                }
            }
            if item.preferred==nil {
                Toggle(tr("Show my choice first next time","В следующий раз показывать мой выбор первым"),isOn:$remember)
            }
            Text(tr("Only launch APKs you trust. No VM isolation.","Запускайте только доверенные APK. Изоляции ВМ нет.")).font(.callout).foregroundStyle(.secondary)
            if let error { Text(error).foregroundStyle(.orange).lineLimit(4) }
            HStack {
                if busy || m.checking { ProgressView().controlSize(.small); Text(tr("Checking…","Проверка…")) }
                Spacer()
                Button(cancel) { m.incoming=nil }.keyboardShortcut(.cancelAction)
            }
        }.padding(24).frame(width:480).disabled(busy).interactiveDismissDisabled(busy)
        .onAppear { remember = !saved.isEmpty }
    }
    private func action(_ title:String,_ symbol:String,_ detail:String,_ perform:@escaping ()->Void)->some View {
        Button(action:perform) {
            HStack(spacing:12) {
                Image(systemName:symbol).font(.title2).foregroundStyle(.indigo).frame(width:28)
                VStack(alignment:.leading,spacing:3) {
                    Text(title).fontWeight(.semibold)
                    Text(detail).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                Image(systemName:"chevron.right").foregroundStyle(.secondary)
            }.padding(10).contentShape(Rectangle())
        }.buttonStyle(.bordered)
    }
}
