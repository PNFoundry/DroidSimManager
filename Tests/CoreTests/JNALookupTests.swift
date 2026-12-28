import Testing
import Foundation
@testable import Core

private let jnaLine = """
E AndroidRuntime: java.lang.UnsatisfiedLinkError: Native library (com/sun/jna/darwin-arm64/libjnidispatch.so) not found in resource path (/private/test-user/runtime.jar)
"""

@Test func darwinJNADiagnostic() {
    #expect(LaunchIssue.detect(jnaLine,status:1) == .jnaDarwin)
    #expect(LaunchIssue.detect(jnaLine.replacingOccurrences(of:"darwin-arm64",with:"android-arm64"),status:1) == .library)
    #expect(LaunchIssue.detect("java.lang.UnsatisfiedLinkError: dlopen failed: library \"libother.so\" not found",status:1) == .library)
    #expect(LaunchIssue.detect("SIGSEGV\n" + jnaLine,status:1) == .nativeCrash)
    let evidence = Evidence(jnaLine)
    #expect(evidence.indicators.contains("JNA darwin-arm64/libjnidispatch.so missing"))
    #expect(!evidence.description.contains("test-user"))
    #expect(!evidence.description.contains("runtime.jar"))
}

@Test func jnaLookupSurvivesLargeLogs() {
    let trace = LaunchTrace()
    trace.ingest(Data(String(repeating:"DROIDSIM-RUN generic\n",count:600).utf8))
    let error = Data((jnaLine+"\n").utf8)
    trace.ingest(error.prefix(63))
    trace.ingest(error.dropFirst(63))
    let tail = Data(String(repeating:"test\n",count:10000).utf8)
    trace.ingest(tail)
    let report = trace.report(tail:tail)
    #expect(LaunchIssue.detect(report,status:1) == .jnaDarwin)
    #expect(!Evidence(report).description.contains("test-user"))
}
