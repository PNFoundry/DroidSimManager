import SwiftUI
import AVKit
import UniformTypeIdentifiers
import WebKit
import Core

@MainActor @Observable final class LocalPlayer {
    let player = AVPlayer()
    var name = ""
    var failed = false
    private var observation:NSKeyValueObservation?
    private var scopedURL:URL?

    static var sample: URL? {
#if PN_UI_TEST || PN_HISTORY_TEST
        return URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("Fixture/PN-Test.mp4")
#else
        return Bundle.main.url(forResource:"PN-Test",withExtension:"mp4")
#endif
    }

    func choose() {
        let picker = NSOpenPanel()
        picker.resolvesAliases = false
        picker.allowedContentTypes = [.movie,.audio]
        picker.begin { [weak self] answer in
            if answer == .OK, let url = picker.url { self?.open(url) }
        }
    }

    func open(_ url:URL) {
        close()
        guard url.isFileURL, ["mp4","m4v","mov","mp3","m4a","aac","wav","aiff","caf","flac","ogg"].contains(url.pathExtension.lowercased())
        else { failed=true; return }
        if url.startAccessingSecurityScopedResource() { scopedURL=url }
        guard let info=try? url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey]),
              info.isRegularFile == true, info.isSymbolicLink != true else { close(); failed=true; return }
        name = url.lastPathComponent
        let asset = AVURLAsset(url:url,options:[AVURLAssetAllowsCellularAccessKey:false,
            AVURLAssetAllowsExpensiveNetworkAccessKey:false,AVURLAssetAllowsConstrainedNetworkAccessKey:false,
            AVURLAssetReferenceRestrictionsKey:AVAssetReferenceRestrictions.forbidAll.rawValue])
        let item = AVPlayerItem(asset:asset)
        observation = item.observe(\.status,options:[.new]) { [weak self] item,_ in
            if item.status == .failed {
                Task { @MainActor in if self?.player.currentItem === item { self?.failed=true } }
            }
        }
        player.allowsExternalPlayback = false
        player.replaceCurrentItem(with:item)
        player.play()
    }

    func close() {
        observation=nil
        player.pause()
        player.replaceCurrentItem(with:nil)
        scopedURL?.stopAccessingSecurityScopedResource()
        scopedURL=nil
        name=""
        failed=false
    }
}

struct PlaybackView:NSViewRepresentable {
    let player:AVPlayer
    func makeNSView(context:Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .inline
        view.showsFullScreenToggleButton = false
        view.player=player
        return view
    }
    func updateNSView(_ view:AVPlayerView,context:Context) {}
}

struct PlayerPane: View {
    @LocalState private var model = LocalPlayer()
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text(tr("Player","Плеер")).font(.largeTitle.bold())
                Spacer()
                Button(tr("Test audio and video","Тест звука и видео"),systemImage:"waveform") {
                    if let sample=LocalPlayer.sample { model.open(sample) } else { model.failed=true }
                }
                Button(tr("Open file…","Открыть файл…"),systemImage:"folder") { model.choose() }.buttonStyle(.borderedProminent)
            }
            Text(tr("Plays local files on this Mac. Android apps use their own decoders. Export a file from the session’s Mac panel first.",
                    "Воспроизведение на Mac. Приложения Android используют свои декодеры. Файл из сеанса можно сначала экспортировать через панель Mac."))
                .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            if model.failed {
                Label(tr("Cannot play this file. Check its format and access.","Файл не воспроизводится. Проверьте формат и доступ."),systemImage:"exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
            if model.name.isEmpty {
                ContentUnavailableView(tr("Local audio and video","Локальные аудио и видео"),systemImage:"play.rectangle",
                    description:Text(tr("MP4, MOV, M4V, MP3, M4A, AAC, WAV, AIFF, CAF · Test clip with a 6 s tone",
                                        "MP4, MOV, M4V, MP3, M4A, AAC, WAV, AIFF, CAF · Тестовый ролик со звуком, 6 с")))
                    .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.center)
            } else {
                GeometryReader { area in
                    PlaybackView(player:model.player).frame(width:area.size.width,height:area.size.height)
                }
                HStack {
                    Text(model.name).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button(tr("Replay","Сначала")) { model.player.seek(to:.zero); model.player.play() }
                    Button(tr("Close","Закрыть")) { model.close() }
                }
            }
        }.padding(22).onDisappear { model.close() }
#if PN_HISTORY_TEST
        .onAppear {
            model.player.isMuted=true
            if let sample=LocalPlayer.sample { model.open(sample) }
        }
#endif
    }
}

@MainActor @Observable final class BrowserSession:NSObject,WKNavigationDelegate,WKUIDelegate {
    let web:WKWebView
    var address = ""
    var error = ""
    var shown = ""
    var back = false
    var next = false
    var busy = false
    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.mediaTypesRequiringUserActionForPlayback = .all
        web = WKWebView(frame:.zero,configuration:config)
        super.init()
        web.navigationDelegate=self
        web.uiDelegate=self
        web.allowsLinkPreview=false
    }
    func visit() {
        guard let url=HostInput.web(address) else {
            error=tr("Enter an HTTPS address without credentials, port, query or fragment.",
                     "Введите HTTPS-адрес без логина, пароля, порта, параметров и фрагмента.")
            return
        }
        error=""
        web.load(URLRequest(url:url,timeoutInterval:25))
    }
    func demo() {
        error=""
        address=""
        web.loadHTMLString("""
        <!doctype html><meta charset="utf-8"><title>PN local</title>
        <style>body{background:#16334d;color:white;font:18px system-ui;padding:9%}hr{border:2px solid #58dbc6}</style>
        <h1>PN WebKit</h1><hr><p>\(tr("Offline page · no network request","Локальная страница · без обращения к сети"))</p>
        """,baseURL:nil)
    }
    func webView(_ view:WKWebView,decidePolicyFor action:WKNavigationAction,decisionHandler:@escaping(WKNavigationActionPolicy)->Void) {
        let url = action.request.url
        let offline = url?.absoluteString == "about:blank"
        let allowed = url?.scheme?.lowercased() == "https" && url?.host != nil &&
            url?.user == nil && url?.password == nil && url?.port == nil
        guard action.targetFrame != nil, !action.shouldPerformDownload, offline || allowed else {
            if action.targetFrame?.isMainFrame == true { error=tr("Navigation blocked","Переход заблокирован") }
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }
    func webView(_ view:WKWebView,decidePolicyFor response:WKNavigationResponse,decisionHandler:@escaping(WKNavigationResponsePolicy)->Void) {
        if !response.canShowMIMEType {
            busy=false
            error=tr("This file cannot be displayed.","Этот файл нельзя отобразить.")
        }
        decisionHandler(response.canShowMIMEType ? .allow : .cancel)
    }
    func webView(_ view:WKWebView,didStartProvisionalNavigation navigation:WKNavigation!) {
        busy=true
        error=""
    }
    func webView(_ view:WKWebView,didCommit navigation:WKNavigation!) {
        shown = view.url?.absoluteString ?? ""
        address = shown == "about:blank" ? "" : shown
    }
    func webView(_ view:WKWebView,didFinish navigation:WKNavigation!) {
        busy=false
        back=view.canGoBack
        next=view.canGoForward
    }
    func webView(_ view:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError failure:Error) {
        busy=false
        if (failure as NSError).code != NSURLErrorCancelled { error=failure.localizedDescription }
    }
    func webView(_ view:WKWebView,didFail navigation:WKNavigation!,withError failure:Error) {
        busy=false
        error=failure.localizedDescription
    }
    func webView(_ webView:WKWebView,runOpenPanelWith parameters:WKOpenPanelParameters,initiatedByFrame frame:WKFrameInfo,completionHandler:@escaping([URL]?)->Void) {
        completionHandler(nil)
    }
    func webView(_ webView:WKWebView,requestMediaCapturePermissionFor origin:WKSecurityOrigin,initiatedByFrame frame:WKFrameInfo,type:WKMediaCaptureType,decisionHandler:@escaping(WKPermissionDecision)->Void) {
        decisionHandler(.deny)
    }
}

private struct WebSurface:NSViewRepresentable {
    let session:BrowserSession
    func makeNSView(context:Context) -> WKWebView { session.web }
    func updateNSView(_ nsView:WKWebView,context:Context) {}
    static func dismantleNSView(_ web:WKWebView,coordinator:()) { web.stopLoading() }
}

struct BrowserPane: View {
    @LocalState private var session = BrowserSession()
    var body: some View {
        @Bindable var browser = session
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text(tr("Browser","Браузер")).font(.largeTitle.bold())
                Spacer()
                Button(tr("Offline test","Локальный тест")) { browser.demo() }
                Button(tr("New session","Новый сеанс")) { session=BrowserSession() }
            }
            Text(tr("Mac WebKit · Temporary storage. JavaScript and uploads are off. Some sites may not work. Android WebView is separate.",
                    "WebKit на Mac · Временное хранилище. JavaScript и загрузка файлов отключены. Часть сайтов может не работать. WebView внутри Android работает отдельно."))
                .foregroundStyle(.secondary).font(.callout).fixedSize(horizontal:false,vertical:true)
            HStack {
                Button { browser.web.goBack() } label: { Image(systemName:"chevron.left") }.disabled(!browser.back)
                Button { browser.web.goForward() } label: { Image(systemName:"chevron.right") }.disabled(!browser.next)
                TextField("https://example.org/",text:$browser.address).textFieldStyle(.roundedBorder).onSubmit { browser.visit() }
                Button(tr("Open","Открыть")) { browser.visit() }.buttonStyle(.borderedProminent)
                if browser.busy { ProgressView().controlSize(.small) }
            }
            if !browser.error.isEmpty { Text(browser.error).foregroundStyle(.orange).lineLimit(2) }
            GeometryReader { area in
                WebSurface(session:session).id(ObjectIdentifier(session)).frame(width:area.size.width,height:area.size.height)
            }.overlay {
                if browser.shown.isEmpty && !browser.busy {
                    ContentUnavailableView(tr("Enter an HTTPS address","Введите адрес HTTPS"),systemImage:"globe",
                        description:Text(tr("Or open the local test page without a connection.",
                                             "Или откройте локальную тестовую страницу без сети.")))
                        .foregroundStyle(Color(nsColor:.labelColor))
                        .background(Color(nsColor:.textBackgroundColor))
                }
            }.clipShape(RoundedRectangle(cornerRadius:10))
        }.padding(22)
#if PN_HISTORY_TEST
        .onAppear { session.demo() }
#endif
    }
}
