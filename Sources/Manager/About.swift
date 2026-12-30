import SwiftUI

enum ProductInfo {
    private static func value(_ key:String) -> String {
        Bundle.main.object(forInfoDictionaryKey:key) as? String ?? "—"
    }
    static let version=value("CFBundleShortVersionString")
    static let build=value("CFBundleVersion")
    static let beta=value("PNReleaseChannel")=="beta"
    static let title="PN: DroidSim Manager"+(beta ? " [BETA]" : "")
    static let repository="https://github.com/PNFoundry/DroidSimManager"
}

// Scope overrides to Manager windows. The Android theme observer tracks macOS itself.
struct WindowTheme:NSViewRepresentable {
    let theme:String
    final class Anchor:NSView {
        var mode="system"
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); apply() }
        func apply() {
            guard let window else { return }
            let name:NSAppearance.Name? = mode=="dark" ? .darkAqua : mode=="light" ? .aqua : nil
            if window.appearance?.name != name { window.appearance=name.flatMap { NSAppearance(named:$0) } }
        }
    }
    func makeNSView(context:Context)->Anchor { Anchor() }
    func updateNSView(_ view:Anchor,context:Context) {
        view.mode=theme
        DispatchQueue.main.async { [weak view] in view?.apply() }
    }
}

struct BrandSignature:View {
    var body:some View {
        VStack(spacing:8) {
            Text("PN FOUNDRY").font(.headline).tracking(1)
            Text("Built by curiosity.\nPowered by imagination.").multilineTextAlignment(.center).lineSpacing(5)
            Divider().frame(width:32)
            Text("Made by PN.").italic().foregroundStyle(.secondary)
        }
    }
}

@MainActor final class AboutPanel {
    static let shared=AboutPanel()
    private var panel:NSPanel?
    func show() {
        if panel==nil {
            let window=NSPanel(contentRect:.zero,styleMask:[.titled,.closable],backing:.buffered,defer:false)
            window.isReleasedWhenClosed=false
            window.isFloatingPanel=false
            window.contentView=NSHostingView(rootView:AboutContent())
            window.setContentSize(NSSize(width:460,height:450))
            window.center()
            panel=window
        }
        panel?.title=tr("About PN: DroidSim Manager","О программе PN: DroidSim Manager")
        panel?.makeKeyAndOrderFront(nil)
    }
}

private struct AboutContent:View {
    @AppStorage("pn.interfaceTheme") private var theme="system"
    @LocalState private var document:String?
    var body:some View {
        VStack(spacing:13) {
            Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:76,height:76)
            BetaName(name:"PN: DroidSim Manager").font(.title2)
            Text(tr("Version ","Версия ")+ProductInfo.version+" ("+ProductInfo.build+")").foregroundStyle(.secondary)
            HStack(spacing:16) {
                Link("GitHub",destination:URL(string:ProductInfo.repository)!)
                Link(tr("Releases","Релизы"),destination:URL(string:ProductInfo.repository+"/releases")!)
                Link(tr("Feedback","Обратная связь"),destination:URL(string:"https://t.me/pnfoundry/2")!)
            }
            Divider()
            BrandSignature()
            Divider()
            Text("© 2026 PN Foundry").foregroundStyle(.secondary)
            HStack {
                Button(tr("License","Лицензия")) { document="LICENSE" }
                Text("·")
                Button(tr("Third-party notices","Сторонние компоненты")) { document="THIRD_PARTY_NOTICES.md" }
            }.buttonStyle(.link)
        }.padding(24).background(WindowTheme(theme:theme))
        .sheet(isPresented:Binding(get:{document != nil},set:{if !$0 { document=nil }})) {
            let name=document ?? ""
            VStack {
                Text(name).font(.headline)
                ScrollView {
                    Text(verbatim:(try? String(contentsOf:Bundle.main.resourceURL!.appendingPathComponent(name),encoding:.utf8)) ?? tr("Document unavailable","Документ недоступен"))
                        .textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                }
                Button(tr("Done","Готово")) { document=nil }.keyboardShortcut(.cancelAction)
            }.padding().frame(width:580,height:440)
        }
    }
}
