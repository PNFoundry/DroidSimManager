#if PN_HISTORY_TEST
import SwiftUI
import Core
import AVKit
import WebKit

// Offline only. A fixed local stub prints artificial CLI lines, never invokes android.
@MainActor func historyCheck(_ m: Model) async {
    let dir = URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent(".build")
    let result = dir.appendingPathComponent("history-result.txt")
    do {
        m.folder = nil
        try await Task.sleep(for:.milliseconds(800))
        let stub = dir.appendingPathComponent("stub-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at:stub) }
        let script = """
        #!/bin/sh
        if [ "$4" = "ctl" ]; then exit 3; fi
        echo 'DROIDSIM-RUN entry component=dev.pn.fake/.Main how=MAIN/LAUNCHER'
        i=0
        while [ $i -lt 100 ]; do
            echo 'E Test: \(String(repeating:"long_directory/",count:16))'
            i=$((i + 1))
        done
        case "$*" in
            *--renderer*)
                echo 'E AndroidRuntime: FATAL EXCEPTION: main'
                echo 'E AndroidRuntime: java.lang.UnsatisfiedLinkError: Native library (com/sun/jna/darwin-arm64/libjnidispatch.so) not found in resource path (/private/should-never-be-saved)'
                echo 'E AndroidRuntime:     at com.sun.jna.Native.loadNativeDispatchLibraryFromClasspath(Native.java:134)'
                exit 1
                ;;
            *--anr-timeout*) echo 'DROIDSIM-RUN idle'; exit 0 ;;
            *phone-small*) echo 'Failed to initialize EGL'; exit 1 ;;
            *foldable*) echo 'DROIDSIM-RUN anr process=dev.pn.fake waited_ms=5001'; exit 3 ;;
        esac
        echo 'Fatal signal 11 (SIGSEGV), code 2, fault addr 0xabcd'
        echo 'E AndroidRuntime: Caused by: java.lang.IllegalStateException: should-never-be-saved'
        echo 'DROIDSIM-RUN anr process=dev.pn.fake waited_ms=5002'
        exit 3
        """
        try script.write(to:stub,atomically:true,encoding:.utf8)
        try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:stub.path)
        guard let window = NSApp.windows.first(where:{ $0.title.contains("DroidSim") }) else { throw Failure.unavailable("window") }
        window.setContentSize(NSSize(width:870,height:560))
        func first<T:NSView>(_ type:T.Type, in root:NSView?) -> T? {
            guard let root else { return nil }
            if let instance = root as? T { return instance }
            for child in root.subviews {
                if let result = first(type,in:child) { return result }
            }
            return nil
        }
        let language=InterfaceLanguage.shared
        language.choice="en"
        guard catalog == "Applications" else { throw Failure.unavailable("English") }
        language.choice="ru"
        guard catalog == "Приложения" else { throw Failure.unavailable("Russian") }
        try await Task.sleep(for:.milliseconds(300))
        var candidate=APK(url:stub,size:script.utf8.count,metadata:"package: name='dev.pn.options' versionCode='1'")
        candidate.activities=["dev.pn.options.MainActivity"]
        m.launchOptions = candidate
        try await Task.sleep(for:.milliseconds(800))
        guard let sheet=window.attachedSheet, let content=sheet.contentView,
              let area=first(NSScrollView.self,in:content) else { throw Failure.unavailable("options sheet") }
        let initialSize=sheet.frame.size
        func capture(_ view:NSView,_ name:String) throws {
            guard let image=view.bitmapImageRepForCachingDisplay(in:view.bounds) else {throw Failure.unavailable(name)}
            view.cacheDisplay(in:view.bounds,to:image)
            try image.representation(using:.png,properties:[:])?.write(to:dir.appendingPathComponent(name+".png"))
        }
        try capture(content,"options059")

        m.testExpandHost=true
        try await Task.sleep(for:.milliseconds(800))
        guard let document=area.documentView else { throw Failure.unavailable("options body") }
        print("options",initialSize,sheet.frame.size,area.bounds,document.bounds)
        guard sheet.frame.size == initialSize, document.bounds.height > area.bounds.height,
              area.bounds.height < content.bounds.height - 90 else { throw Failure.unavailable("fixed sheet footer") }
        area.contentView.scroll(to:NSPoint(x:0,y:document.bounds.height-area.contentView.bounds.height))
        area.reflectScrolledClipView(area.contentView)
        try await Task.sleep(for:.milliseconds(400))
        guard area.documentVisibleRect.maxY >= document.bounds.maxY - 5 else { throw Failure.unavailable("sheet scroll") }
        if let shot=content.bitmapImageRepForCachingDisplay(in:content.bounds) {
            content.cacheDisplay(in:content.bounds,to:shot)
            try shot.representation(using:.png,properties:[:])?.write(to:dir.appendingPathComponent("options-ru.png"))
        }
        m.launchOptions=nil
        try await Task.sleep(for:.milliseconds(500))
        guard window.attachedSheet == nil else { throw Failure.unavailable("dismiss options") }
        m.page="player"
        for _ in 0..<95 {
            try await Task.sleep(for:.milliseconds(100))
            if let v=first(AVPlayerView.self,in:window.contentView), v.isReadyForDisplay, (v.player?.currentTime().seconds ?? 0)>5.5 { break }
        }
        let player=first(AVPlayerView.self,in:window.contentView)
        print("AVKit",player?.isReadyForDisplay ?? false,player?.player?.currentTime().seconds ?? -1)
        guard let player, player.isReadyForDisplay, (player.player?.currentTime().seconds ?? 0)>5.5 else {
            throw Failure.unavailable("MP4 playback")
        }
        m.page="browser"
        for _ in 0..<80 {
            try await Task.sleep(for:.milliseconds(100))
            if first(WKWebView.self,in:window.contentView)?.title == "PN local" { break }
        }
        guard let web=first(WKWebView.self,in:window.contentView), web.title == "PN local",
              !web.configuration.websiteDataStore.isPersistent,
              !web.configuration.defaultWebpagePreferences.allowsContentJavaScript else {
            throw Failure.unavailable("local web")
        }
        print("PASS language, fixed sheet, AVKit and private WebKit")
        m.page = "history"
        try await Task.sleep(for:.milliseconds(500))
        guard m.history.items.isEmpty else { throw Failure.unavailable("isolated empty state") }
        m.page = "catalog"
        try await Task.sleep(for:.milliseconds(350))
        m.engine = Engine(stub.path)
        let file = APK(url:stub,size:script.utf8.count,metadata:"package: name='dev.pn.fake' versionCode='1' versionName='1.0'")
        for mode in [LaunchMode.standard,.software] {
            m.launch(file,mode:mode)
            guard let s = m.sessions.first else { throw Failure.unavailable("session") }
            await s.waitForStop()
            guard s.tab == 2, let record = s.attempt, !record.summary.contains("should-never-be-saved"),
                  s.diagnostic.utf8.count > 23000 else { throw Failure.unavailable("diagnostic report") }
            if mode == .software {
                guard s.phase == .failed(1), s.issue == .jnaDarwin, record.summary.contains("darwin-arm64/libjnidispatch.so")
                    else { throw Failure.unavailable("JNA lookup") }
            } else {
                guard s.phase == .failed(3), s.issue == .nativeCrash, record.summary.contains("SIGSEGV"),
                      record.summary.contains("5002") else { throw Failure.unavailable("native crash") }
            }
        }
        guard let winView = window.contentView else { throw Failure.unavailable("window content") }
        func snapshot(_ name:String) async throws {
            try await Task.sleep(for:.milliseconds(850))
            guard let bitmap = winView.bitmapImageRepForCachingDisplay(in:winView.bounds) else { throw Failure.unavailable("image") }
            winView.cacheDisplay(in:winView.bounds,to:bitmap)
            print(name,window.frame.size,winView.bounds.size)
            try bitmap.representation(using:.png,properties:[:])?.write(to:dir.appendingPathComponent(name+".png"))
        }
        func goBack() async throws {
            guard let event = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:.command,
                timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,
                characters:"[",charactersIgnoringModifiers:"[",isARepeat:false,keyCode:33)
                else { throw Failure.unavailable("local event") }
            _ = window.performKeyEquivalent(with:event)
            try await Task.sleep(for:.milliseconds(400))
            guard m.page == "catalog" else { throw Failure.unavailable("back to catalog") }
        }
        func findOutput(_ view:NSView) -> NSScrollView? {
            if view.identifier?.rawValue == "pn.session.output" { return view as? NSScrollView }
            for child in view.subviews {
                if let result = findOutput(child) { return result }
            }
            return nil
        }
        try await snapshot("diagnostic-after")
        func findSidebar(_ view:NSView) -> NSOutlineView? {
            if let outline = view as? NSOutlineView { return outline }
            for child in view.subviews {
                if let result = findSidebar(child) { return result }
            }
            return nil
        }
        guard let sidebar = findSidebar(winView), let pane = sidebar.enclosingScrollView,
              pane.bounds.height <= winView.bounds.height + 1, pane.visibleRect.height > 300,
              sidebar.numberOfRows >= 4 else { throw Failure.unavailable("visible sidebar") }
        guard let scroll = findOutput(winView), let textView = scroll.documentView as? NSTextView,
              textView.string.contains("darwin-arm64/libjnidispatch.so"),
              scroll.bounds.height > 70, scroll.bounds.height < winView.bounds.height - 180,
              textView.bounds.height > scroll.bounds.height, scroll.convert(scroll.bounds,to:winView).minX > 150,
              window.isVisible, !window.styleMask.contains(.fullScreen) else { throw Failure.unavailable("bounded diagnostic scroll area") }
        let visible = scroll.documentVisibleRect
        print("diagnostic viewport",visible,"document",textView.bounds)
        guard visible.maxY >= textView.bounds.maxY - 5 else { throw Failure.unavailable("log tail") }
        try await goBack()
        guard let failed = m.sessions.first else { throw Failure.unavailable("failed session") }
        m.page = failed.id
        try await Task.sleep(for:.milliseconds(350))
        failed.tab = 0
        failed.log.add(Data((failed.diagnostic + "\n").utf8))
        try await Task.sleep(for:.milliseconds(400))
        guard findOutput(winView) != nil else { throw Failure.unavailable("logcat") }
        failed.console = failed.diagnostic
        failed.tab = 1
        try await Task.sleep(for:.milliseconds(400))
        guard findOutput(winView) != nil else { throw Failure.unavailable("ADB output") }
        try await goBack()
        m.page = failed.id
        failed.tab = 2
        try await Task.sleep(for:.milliseconds(400))
        guard m.page == failed.id else { throw Failure.unavailable("session reentry") }

        m.launchOptions = failed.apk
        try await Task.sleep(for:.milliseconds(600))
        guard window.attachedSheet?.frame.size == initialSize else { throw Failure.unavailable("session options") }
        m.launchOptions = nil
        try await Task.sleep(for:.milliseconds(450))
        guard m.page == failed.id && !failed.phase.active else { throw Failure.unavailable("session cancel") }

        let saved = History()
        await saved.load()
        guard saved.items.count == 2, saved.items[0].mode == "software", saved.items[1].mode == "standard",
              saved.items[0].id != saved.items[1].id else { throw Failure.unavailable("history reload") }
        m.history.items = []
        sidebar.selectRowIndexes(IndexSet(integer:3),byExtendingSelection:false)
        try await Task.sleep(for:.seconds(2))
        guard m.page == "history", m.history.rendered == saved.items.first?.id else { throw Failure.unavailable("rendered selection") }
        guard let view = NSApp.windows.first(where:{ $0.title.contains("DroidSim") })?.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in:view.bounds) else { throw Failure.unavailable("window") }
        view.cacheDisplay(in:view.bounds,to:rep)
        try rep.representation(using:.png,properties:[:])?.write(to:dir.appendingPathComponent("history-ui.png"))
        try await goBack()
        guard m.page == "catalog" else { throw Failure.unavailable("history back") }
        m.page = "tools"
        try await Task.sleep(for:.milliseconds(350))
        m.history.rendered=nil
        m.page = "history"
        try await Task.sleep(for:.milliseconds(600))
        guard m.history.rendered == saved.items.first?.id, window.isVisible, !window.styleMask.contains(.fullScreen) else {
            throw Failure.unavailable("history reentry")
        }
        m.page = failed.id
        // Exercise the same retry action as the button, without real APKs or desktop consent.
        m.profile = "tablet"
        m.launch(file,mode:.standard,profileOverride:"phone-small")
        guard let source = m.sessions.first else { throw Failure.unavailable("retry source") }
        await source.waitForStop()
        guard source.issue == .graphics else { throw Failure.unavailable("graphics detection") }
        try await snapshot("retry-graphics")
        m.retry(source)
        guard let retried = m.sessions.first, retried !== source, retried.mode == .software,
              retried.profile == "phone-small", !retried.host.notify else { throw Failure.unavailable("graphics retry") }
        await retried.waitForStop()
        guard retried.issue == .jnaDarwin else { throw Failure.unavailable("software argument") }
        m.launch(file,profileOverride:"foldable")
        guard let stalled=m.sessions.first else { throw Failure.unavailable("ANR session") }
        await stalled.waitForStop()
        guard stalled.issue == .unresponsive else { throw Failure.unavailable("ANR detection") }
        m.retry(stalled)
        guard let slow = m.sessions.first, slow.mode == .slow, slow.profile == "foldable" else {
            throw Failure.unavailable("timeout retry")
        }
        await slow.waitForStop()
        guard slow.attempt?.outcome == .ended else { throw Failure.unavailable("timeout argument") }
        m.page="catalog"
        try await snapshot("start0511")
        let dropped=dir.appendingPathComponent("Counter-1.0.apk")
        guard !m.dropAPKs([stub]), m.dropAPKs([dropped]), m.incoming?.url==dropped else { throw Failure.unavailable("APK drop") }
        try await Task.sleep(for:.milliseconds(600))
        guard let chooser=window.attachedSheet?.contentView else { throw Failure.unavailable("APK actions") }
        try capture(chooser,"action0511")
        m.incoming=nil
        try await Task.sleep(for:.milliseconds(400))
        AboutPanel.shared.show()
        AboutPanel.shared.show()
        try await Task.sleep(for:.milliseconds(400))
        let about=NSApp.windows.filter { $0 is NSPanel && $0.isVisible && $0.title.contains("DroidSim") }
        guard about.count==1, let info=about.first?.contentView else { throw Failure.unavailable("About window") }
        try capture(info,"about0511")
        about.first?.close()
        m.folder=dir
        m.files=(0..<15).map { APK(url:dir.appendingPathComponent("Example-\($0).apk"),size:100,metadata:"native-code: 'x86_64'") }
        try await snapshot("catalog40")
        func catalogScroll(_ view:NSView) -> NSScrollView? {
            if view.identifier?.rawValue == "pn.catalog.scroll" { return view as? NSScrollView }
            for child in view.subviews {
                if let result = catalogScroll(child) { return result }
            }
            return nil
        }
        guard let catalogView = catalogScroll(winView), catalogView.hasVerticalScroller,
              catalogView.verticalScroller != nil, catalogView.scrollerStyle == .legacy,
              let rows = catalogView.documentView, rows.bounds.height > catalogView.bounds.height else {
            throw Failure.unavailable("catalog scrollbar")
        }
        catalogView.contentView.scroll(to:NSPoint(x:0,y:120))
        catalogView.reflectScrolledClipView(catalogView.contentView)
        try await Task.sleep(for:.milliseconds(200))
        guard catalogView.documentVisibleRect.minY > 50 else { throw Failure.unavailable("catalog scrolling") }
        m.page="inspector"
        try await snapshot("inspector40")
        m.page="catalog"
        m.profiles=["phone","phone-small","tablet","foldable"]
        let slot=NamedInstance(name:"Тестовый планшет",profile:"tablet",mode:.slow)
        var named=file
        named.named=slot
        m.launch(named,mode:slot.mode,profileOverride:slot.profile)
        guard let tablet=m.sessions.first, tablet.id != slow.id, tablet.profile=="tablet",
              m.instances.list(file)==[slot] else { throw Failure.unavailable("named launch") }
        await tablet.waitForStop()
        m.launchOptions=named
        try await Task.sleep(for:.milliseconds(700))
        guard let dialog=window.attachedSheet, let form=dialog.contentView, dialog.frame.size==initialSize,
              let image=form.bitmapImageRepForCachingDisplay(in:form.bounds) else { throw Failure.unavailable("named options") }
        form.cacheDisplay(in:form.bounds,to:image)
        try image.representation(using:.png,properties:[:])?.write(to:dir.appendingPathComponent("named40.png"))
        m.launchOptions=nil
        try await Task.sleep(for:.milliseconds(400))
        m.page="catalog"
        m.files=[file]
        if let attempt=tablet.attempt {
            let entry=ObservationEntry(attempt,id:attempt.id,status:.unstable,note:"Сбой после открытия профиля. Проверка переноса длинного текста.",name:file.name)
            guard Reviews.shared.save(entry),Reviews.shared.latest(file)?.id==entry.id else {throw Failure.unavailable("catalog rating")}
        }
        window.setContentSize(NSSize(width:920,height:640))
        try await snapshot("instances40")
        window.setContentSize(NSSize(width:1360,height:640))
        try await snapshot("statusWide058")

        m.page="mcp"
        m.files=(0..<29).map { APK(url:dir.appendingPathComponent("Example-\($0).apk"),size:100) }
        window.setContentSize(NSSize(width:1120,height:940))
        try await snapshot("agent53")
        m.page="tools"
        m.components=["Android CLI","apksim","ADB","aapt2","Homebrew"].map { Component(id:$0,path:nil,version:nil,link:"https://developer.android.com/cli") }
        window.setContentSize(NSSize(width:870,height:560))
        try await snapshot("setup54")
        let themeKey="pn.interfaceTheme"
        let priorTheme=UserDefaults.standard.object(forKey:themeKey)
        defer { UserDefaults.standard.set(priorTheme,forKey:themeKey) }
        for theme in ["light","dark","system"] {
            UserDefaults.standard.set(theme,forKey:themeKey)
            try await snapshot("theme056-"+theme)
            guard let bar=window.toolbar,bar.items.contains(where:{$0.view != nil}) else { throw Failure.unavailable("toolbar") }
            if theme != "system" {
                m.launchOptions=candidate
                try await Task.sleep(for:.milliseconds(500))
                guard let body=window.attachedSheet?.contentView else {throw Failure.unavailable("theme sheet")}
                try capture(body,"options059-"+theme)
                m.launchOptions=nil
                try await Task.sleep(for:.milliseconds(400))
                let dark=window.effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
                guard dark==(theme=="dark") else { throw Failure.unavailable("theme "+theme) }
            }
        }
        let savedAppearance=NSApp.appearance
        defer { NSApp.appearance=savedAppearance }
        let keys=["pn.apkAction","catalogRefreshSeconds","catalogSort","catalogReverse","catalogPinActive","pn.resourceSeconds"]
        let originals=keys.map { UserDefaults.standard.object(forKey:$0) }
        defer {
            for (key,value) in zip(keys,originals) { UserDefaults.standard.set(value,forKey:key) }
        }
        m.folder=nil
        for dark in [false,true] {
            NSApp.appearance=NSAppearance(named:dark ? .darkAqua:.aqua)
            InterfaceLanguage.shared.choice="en"
            UserDefaults.standard.set(dark ? "light":"dark",forKey:themeKey)
            try await Task.sleep(for:.milliseconds(500))
            guard window.effectiveAppearance.name != NSApp.effectiveAppearance.name else { throw Failure.unavailable("forced theme") }
            await m.maintenance.perform(.settings,m)
            try await snapshot(dark ? "reset0511-dark":"reset0511-light")
            guard InterfaceLanguage.shared.choice=="system",window.effectiveAppearance.name==NSApp.effectiveAppearance.name else { throw Failure.unavailable("system appearance") }
        }
        NSApp.appearance=savedAppearance
        print("PASS reset in both themes, APK chooser and single About panel")
        m.page="media"
        try await snapshot("media056")
        m.page="tools"
        try await mockInstallation(m) {
            try await snapshot("managed54")
            for mode in [CleanupMode.overview,.space,.uninstall] {
                m.testCleanup=mode
                try await Task.sleep(for:.milliseconds(850))
                guard let body=window.attachedSheet?.contentView else { throw Failure.unavailable("disk space sheet") }
                try capture(body,"disk0513-"+mode.rawValue)
                m.testCleanup=nil
                try await Task.sleep(for:.milliseconds(400))
            }
            print("PASS disk usage and uninstall preview")
        }
        m.page="matrix"
        let scaleKey="pn.journal.scale"
        let oldScale=UserDefaults.standard.object(forKey:scaleKey)
        defer {UserDefaults.standard.set(oldScale,forKey:scaleKey)}
        window.setContentSize(NSSize(width:1120,height:770))
        for scale in [80,100,150] {
            UserDefaults.standard.set(scale,forKey:scaleKey)
            try await snapshot("matrix059-\(scale)")
        }
        if let attempt=tablet.attempt {
            let item=ObservationEntry(attempt,id:attempt.id,status:.untested,note:"")
            guard item.observedActivity=="dev.pn.fake/.Main",item.requestedActivity=="auto" else {throw Failure.unavailable("activity metadata")}
            let panel=NSHostingView(rootView:EntryEditor(value:item).background(Color.white).environment(\.colorScheme,.light))
            panel.frame.size=panel.fittingSize
            panel.layoutSubtreeIfNeeded()
            try capture(panel,"editor059")
        }
        m.page="catalog"
        let stuck=dir.appendingPathComponent("stuck-\(UUID().uuidString)")
        defer {try? FileManager.default.removeItem(at:stuck)}
        let shell="""
        #!/bin/sh
        if [ "$4" = "ctl" ]; then
          if [ "$6" = "ping" ]; then exit 3; fi
          exec /bin/sleep 15
        fi
        trap '' TERM
        echo 'DROIDSIM-RUN idle'
        exec /bin/sleep 20
        """
        try shell.write(to:stuck,atomically:true,encoding:.utf8)
        try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:stuck.path)
        let frozen=Session(file,Engine(stuck.path),"foldable",nil,.standard,nil,History(),"stub")
        frozen.start()
        for _ in 0..<30 where frozen.phase == .starting {try await Task.sleep(for:.milliseconds(100))}
        guard frozen.phase == .running else {throw Failure.unavailable("synthetic start")}
        frozen.updateDisplay()
        frozen.checkControl()
        for _ in 0..<85 where frozen.readingDisplay || frozen.lastProbe==nil {try await Task.sleep(for:.milliseconds(100))}
        guard frozen.lastProbe == .timeout,frozen.displayMessage != nil,frozen.error==nil else {throw Failure.unavailable("nonmodal timeout")}
        frozen.forceStop()
        await frozen.waitForStop()
        guard frozen.processID==nil,frozen.attempt?.forcedStop==true,frozen.attempt?.probe == .timeout,
              frozen.attempt?.needsReview==true,frozen.issue==nil else {throw Failure.unavailable("force stop")}
        print("PASS timeouts, no modal, forced stop and Activity metadata")
        let disabled=History()
        disabled.enabled=false
        let simulated=Attempt(apk:file,mode:.standard,profile:"phone",activity:nil,tools:"test",date:Date(),outcome:.ended,
                              code:0,readyMS:3,durationMS:60,issue:nil,evidence:Evidence(""),crash:false,stage:"running",agent:true)
        await disabled.add(simulated)
        guard disabled.items.isEmpty,!Reviews.shared.entries.contains(where:{$0.run==simulated.id}) else {throw Failure.unavailable("disabled history")}
        disabled.enabled=true
        await disabled.add(simulated)
        await disabled.load()
        await disabled.clear()
        guard Reviews.shared.entries.filter({$0.run==simulated.id}).count==1 else {throw Failure.unavailable("journal independence")}
        print("PASS disabled history, reload deduplication and clear")
        guard !m.agent.enabled, !m.agent.granted else { throw Failure.unavailable("MCP enabled by default") }
        try "PASS matrix, MCP off, session options, retry mode and profile, bounded JNA diagnostics, back, Logcat, ADB, session reentry, sidebar, two modes, empty, reload, history view, back, tools and reentry\n".write(to:result,atomically:true,encoding:.utf8)
    } catch {
        try? "FAIL \(error)\n".write(to:result,atomically:true,encoding:.utf8)
    }
    NSApp.terminate(nil)
}
#endif
