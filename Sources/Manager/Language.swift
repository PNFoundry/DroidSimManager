import SwiftUI
import Core

@Observable final class InterfaceLanguage {
    static let shared = InterfaceLanguage()
    private static let key = "pn.interfaceLanguage"
#if PN_UI_TEST || PN_HISTORY_TEST || PN_AGENT_TEST
    var choice = "system"
#else
    var choice = UserDefaults.standard.string(forKey:key) ?? "system" {
        didSet { UserDefaults.standard.set(choice,forKey:Self.key) }
    }
#endif
    var russian: Bool { choice == "ru" || (choice != "en" && Locale.preferredLanguages.first?.hasPrefix("ru") == true) }
    var locale: Locale { Locale(identifier:russian ? "ru" : "en") }
}

func tr(_ english:String,_ russian:String) -> String {
    InterfaceLanguage.shared.russian ? russian : english
}

struct LanguagePicker: View {
    @Bindable var language = InterfaceLanguage.shared
    var body: some View {
        HStack(spacing:6) {
            Image(systemName:"globe")
            SidebarMenu(selection:$language.choice,options:[("system",tr("System","Системный")),("ru","Русский"),("en","English")])
        }.help(tr("Interface language · Язык интерфейса","Язык интерфейса · Interface language"))
    }
}

extension Compatibility {
    var label:String {
        var items:[String] = []
        if startupFailures > 0 { items.append(tr("Launch failures","Сбои запуска")+" · "+String(startupFailures)) }
        if runtimeFailures > 0 { items.append(tr("Failed after opening","Сбои после запуска")+" · "+String(runtimeFailures)) }
        if decoderErrors { items.append("FFmpeg") }
        return items.joined(separator:"   ")
    }
}

struct CompatibilityNotice: View {
    var body: some View {
        Label {
            Text(tr("Experimental Android runtime. Some APKs may fail to start. Video, audio, Google services and device features can be limited.",
                    "Экспериментальный движок. Часть APK может не запуститься. Видео, звук, сервисы Google и доступ к устройствам могут работать с ограничениями."))
                .font(.callout).fixedSize(horizontal:false,vertical:true)
        } icon: { Image(systemName:"exclamationmark.triangle.fill").foregroundStyle(.orange) }
        .frame(maxWidth:.infinity,alignment:.leading).padding(10)
        .background(.orange.opacity(0.09),in:RoundedRectangle(cornerRadius:10))
    }
}

struct BetaName:View {
    let name:String
    var body:some View {
        HStack(spacing:4) {
            Text(name)
            if ProductInfo.beta { Text("[BETA]").foregroundStyle(Color(red:0.95,green:0.14,blue:0.16)) }
        }.fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.68)
    }
}

struct SidebarMenu<Value:Hashable>:View {
    @Binding var selection:Value
    let options:[(Value,String)]
    @Environment(\.colorScheme) private var scheme
    var body:some View {
        Menu {
            ForEach(options,id:\.0) { entry in
                Button { selection=entry.0 } label:{
                    if entry.0==selection { Label(entry.1,systemImage:"checkmark") } else { Text(entry.1) }
                }
            }
        } label:{
            HStack {
                Text(options.first{$0.0==selection}?.1 ?? "—").lineLimit(1)
                Spacer()
                Image(systemName:"chevron.up.chevron.down").font(.caption)
            }.foregroundStyle(scheme == .dark ? Color.white:Color.black)
                .padding(.horizontal,7).frame(height:23)
                .background(scheme == .dark ? Color(white:0.24):Color(white:0.98),in:RoundedRectangle(cornerRadius:6))
                .overlay(RoundedRectangle(cornerRadius:6).stroke(.secondary.opacity(0.35)))
        }.buttonStyle(.plain).menuIndicator(.hidden).id(scheme)
    }
}
