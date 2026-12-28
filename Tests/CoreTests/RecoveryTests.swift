import Testing
import Foundation
@testable import Core

@Test func targetedRetries() {
    #expect(LaunchIssue.detect("DROIDSIM-RUN renderer=gpu",status:1) == .other)
    #expect(LaunchIssue.detect("Failed to initialize EGL",status:1) == .graphics)
    #expect(LaunchIssue.graphics.retryMode(current:.slow) == .software)
    #expect(LaunchIssue.graphics.retryMode(current:.software) == nil)
    #expect(LaunchIssue.unresponsive.retryMode(current:.standard) == .slow)
    #expect(LaunchIssue.unresponsive.retryMode(current:.slow) == nil)
    #expect(LaunchIssue.unresponsive.retryMode(current:.software) == nil)
    #expect(LaunchIssue.detect("SIGBUS\nEGL_BAD_ALLOC",status:3) == .nativeCrash)
    #expect(LaunchIssue.nativeCrash.retryMode(current:.standard) == nil)
    #expect(Outcome.timedOut.classify("DROIDSIM-RUN anr",code:3) == .startupTimeout)
    #expect(Outcome.noReadyMarker.classify("",code:0) == .earlyExit)
}

@Test func missingHandlers() {
    let optional = "DROIDSIM-RUN start-not-resolved intent=act=android.intent.action.OPEN_DOCUMENT\n"
    let prefix = "E AndroidRuntime: android.content.ActivityNotFoundException: No Activity found to handle Intent { act="
    #expect(LaunchIssue.detect(optional,status:1) == .other)
    #expect(LaunchIssue.detect(optional + prefix + "android.settings.MANAGE_APP_USE_FULL_SCREEN_INTENT",status:1) == .settings)
    #expect(LaunchIssue.detect(prefix + "android.intent.action.CHOOSER",status:1) == .share)
    #expect(LaunchIssue.detect(prefix + "android.intent.action.OPEN_DOCUMENT",status:1) == .document)
    #expect(LaunchIssue.detect(prefix + "android.intent.action.VIEW",status:1) == .missingHandler)
    #expect(Outcome.ended.classify(prefix,code:0) == nil)
}

@Test func retainedRecoveryMarkers() {
    for (line,issue) in [("com.facebook.soloader.SoLoaderDSONotFoundError: couldn't find DSO to load: libdl.so",LaunchIssue.soLoader),
                         ("ActivityNotFoundException: No Activity found to handle Intent { act=android.intent.action.SEND }",.share),
                         ("Failed to create EGL context",.graphics), ("SIGBUS",.nativeCrash)] {
        let trace=LaunchTrace()
        trace.ingest(Data(String(repeating:"DROIDSIM-RUN filler\n",count:600).utf8))
        trace.ingest(Data((line + " private-suffix\n").utf8))
        let tail=Data(String(repeating:"filler\n",count:5000).utf8)
        trace.ingest(tail)
        let report=trace.report(tail:tail)
        #expect(LaunchIssue.detect(report,status:1) == issue)
        #expect(!Evidence(report).description.contains("private-suffix"))
    }
}

@Test func shutdownWarningIsNotACrash() throws {
    let message="W droidsim-am: quit (window window-close): the activities did not finish within 5000 ms; exiting 0"
    let file=APK(url:URL(fileURLWithPath:"/x.apk"),size:1,metadata:"package: name='dev.test' versionCode='1'")
    for outcome in [Outcome.ended,.stopped] {
        let issue=outcome.classify(message,code:0)
        #expect(issue == .shutdownTimeout)
        let record=Attempt(apk:file,mode:.standard,profile:"phone",activity:nil,tools:"test",date:Date(),
            outcome:outcome,code:0,readyMS:1500,durationMS:7000,issue:issue,evidence:Evidence(message),crash:false,stage:"running")
        let restored=try JSONDecoder().decode(Attempt.self,from:JSONEncoder().encode(record))
        #expect(restored.needsReview && restored.issue == .shutdownTimeout && restored.code == 0)
        #expect(Compatibility(file,history:[restored]).failures == 0)
        #expect(outcome.classify("quit requested",code:0) == nil)
    }
}

@Test func abiAndLauncherIcons() {
    func file(_ raw:String) -> APK { APK(url:URL(fileURLWithPath:"/test.apk"),size:1,metadata:raw) }
    #expect(file("native-code: 'x86_64'").intelOnly)
    #expect(!file("native-code: 'x86_64' 'arm64-v8a'").intelOnly)
    #expect(!file("").intelOnly)
    let metadata="""
    application-icon-160:'res/a.png'
    application-icon-320:'res/b.webp'
    application-icon-640:'res/mipmap-anydpi-v26/custom.xml'
    application: label='Example' icon='res/mipmap-anydpi-v26/custom.xml'
    """
    let paths=APK.iconCandidates(metadata,members:["res/drawable-xxxhdpi/custom.png","res/mipmap/ic_launcher.png","res/drawable/banner.jpg"])
    #expect(paths == ["res/b.webp","res/a.png","res/drawable-xxxhdpi/custom.png","res/mipmap/ic_launcher.png"])
    #expect(APK.iconCandidates("application-icon-320:'res/../x.png'",members:[]).isEmpty)
    #expect(thumbnail(Data("invalid".utf8),104) == nil)
}

@Test func recentUsesStartTimeAndPinsActive() {
    func file(_ name:String) -> APK { APK(url:URL(fileURLWithPath:"/\(name).apk"),size:1) }
    let a=file("A"), b=file("B"), c=file("C"), d=file("D")
    var other=c
    other.separateData=true
    let now=Date()
    let record=Attempt(apk:other,mode:.standard,profile:"phone",activity:nil,tools:"test",date:now,
        outcome:.ended,code:0,readyMS:500,durationMS:5000,issue:nil,evidence:Evidence(""),crash:false,stage:"running")
    let recent=RecentLaunches(history:[record],sessions:[(b.id,now.addingTimeInterval(-2),true),(d.id,now.addingTimeInterval(-1),true)])
    #expect(recent.ordered([a,b,c,d]).map(\.id) == [d.id,b.id,c.id,a.id])
}
