import Foundation
import Testing
@testable import Core

private let fixture059=APK(url:URL(fileURLWithPath:"/example.apk"),size:64,metadata:"package: name='pn.example' versionCode='1'")
private func attempt059(agent:Bool=true,ready:Int?=1,result:Outcome = .stopped,
                        probe:ProbeState?=nil,forced:Bool=false)->Attempt {
    Attempt(apk:fixture059,mode:.standard,profile:"phone",activity:nil,tools:"test",date:Date(),
            outcome:result,code:0,readyMS:ready,durationMS:60,issue:nil,evidence:Evidence(""),
            crash:false,stage:"running",agent:agent,probe:probe,forcedStop:forced)
}

@Test func journalEligibilityAndOrigins() {
    let a=attempt059(),b=attempt059(agent:false)
    #expect(a.isAgent && !b.isAgent)
    #expect(a.reviewable && b.reviewable)
    #expect(!attempt059(ready:nil).reviewable)
    #expect(!attempt059(ready:nil,result:.notStarted).reviewable)
    #expect(attempt059(ready:nil,result:.failed).reviewable)
    #expect(LaunchGroup.matrix([a,b]).count==2)
    #expect(LaunchGroup.matrix([a,attempt059()]).count==1)
    #expect(AgentTool.compatibility_rate.valid(["app":"a1","rating":"hung","text":"Frozen after start"]))
}

@Test func legacyAttemptAndTimeoutSemantics() throws {
    let a=attempt059(probe:.timeout),b=attempt059(probe:.window,forced:true)
    #expect(a.issue==nil && !a.needsReview)
    #expect(b.issue==nil && b.needsReview)
    #expect(Compatibility(fixture059,history:[a,b]).successes==0)
    #expect(LaunchGroup.matrix([a,b]).first?.shutdownWarnings==1)
    var legacy=try #require(JSONSerialization.jsonObject(with:JSONEncoder().encode(a)) as? [String:Any])
    for key in ["forcedStop","probe","conditions"] {legacy.removeValue(forKey:key)}
    legacy["summary"]="source = MCP · fixed_size = true"
    let read=try JSONDecoder().decode(Attempt.self,from:JSONSerialization.data(withJSONObject:legacy))
    #expect(read.isAgent && read.forcedStop==nil && read.probe==nil)
}

@Test func stopStubbornJobOnly() async throws {
    let runner=Runner()
    let other=try await runner.start(Command("/bin/sleep",["15"]))
    defer {other.stop()}
    let job=try await runner.start(Command("/bin/sh",["-c","trap '' TERM; echo ready; exec /bin/sleep 15"]))
    defer {job.stop()}
    for _ in 0..<50 where !job.output.text.contains("ready") {try await Task.sleep(for:.milliseconds(50))}
    try #require(job.output.text.contains("ready"))
    job.stop()
    for _ in 0..<60 where job.running {try await Task.sleep(for:.milliseconds(50))}
    #expect(!job.running && other.running)
}
