import Testing
import Foundation
@testable import Core

private func sample(_ code:String = "17",size:Int = 125) -> APK {
    APK(url:URL(fileURLWithPath:"/example.apk"),size:size,
        metadata:"package: name='dev.pn.example' versionCode='\(code)' versionName='1.0'")
}
private func record(_ outcome:Outcome,_ ms:Int?,_ logs:String="") -> Attempt {
    Attempt(apk:sample(),mode:.standard,profile:"phone",activity:nil,tools:"test",date:Date(),
        outcome:outcome,code:1,readyMS:ms,durationMS:7000,issue:.nativeCrash,
        evidence:Evidence(logs),crash:false,stage:ms == nil ? "engine startup":"running")
}

@Test func localCompatibility() {
    let list=[record(.failed,nil), record(.failed,2400,"Caused by: androidx.media3.decoder.ffmpeg.FfmpegDecoderException: Buffer render error: -2"),
              record(.ended,1000),record(.stopped,nil),record(.notStarted,nil)]
    let result=Compatibility(sample(),history:list)
    #expect(result.startupFailures==1 && result.runtimeFailures==1)
    #expect(result.decoderErrors)
    #expect(Compatibility(sample("18"),history:list).failures==0)
    #expect(Compatibility(sample(size:126),history:list).failures==0)
    var another=sample()
    another.package="dev.pn.another"
    #expect(Compatibility(another,history:list).failures==0)
}

@Test func decoderEvidence() {
    let trace=LaunchTrace()
    trace.ingest(Data(String(repeating:"DROIDSIM-RUN generic\n",count:600).utf8))
    trace.ingest(Data("Caused by: androidx.media3.decoder.ffmpeg.FfmpegDecoderException: Buffer render error: -2 privatepayload\n".utf8))
    let tail=Data((String(repeating:"frame\n",count:10000)+"Fatal signal 11 (SIGSEGV)\n").utf8)
    trace.ingest(tail)
    let report=trace.report(tail:tail)
    let e=Evidence(report)
    #expect(e.indicators.contains("buffer render -2"))
    #expect(!e.description.contains("privatepayload"))
    #expect(LaunchIssue.detect(report,status:1) == .nativeCrash)
    let list=[record(.failed,nil,"DROIDSIM-RUN window-frame first-content since_start_ms=1234")]
    #expect(Compatibility(sample(),history:list).runtimeFailures == 1)
}

@Test func previousHistoryCompatibility() throws {
    let json=try JSONEncoder().encode(record(.failed,1800))
    var fields=try #require(JSONSerialization.jsonObject(with:json) as? [String:Any])
    fields.removeValue(forKey:"apkBytes")
    let legacy=try JSONDecoder().decode(Attempt.self,from:JSONSerialization.data(withJSONObject:fields))
    #expect(Compatibility(sample(),history:[legacy]).runtimeFailures==1)
    #expect(Compatibility(sample(size:999),history:[legacy]).failures==0)
}

@Test func matrixBySettingsAndOutcome() throws {
    let other=Attempt(apk:sample(),mode:.standard,profile:"phone",activity:nil,tools:"test",date:.now,
        outcome:.stopped,code:0,readyMS:3,durationMS:9,issue:nil,evidence:Evidence(""),crash:false,stage:"running",agent:true)
    let list=[record(.failed,nil),record(.failed,10),record(.ended,10),record(.stopped,nil),record(.notStarted,nil),other]
    let groups=LaunchGroup.matrix(list)
    #expect(groups.count==2)
    let mixed=try #require(groups.first { $0.mixed })
    #expect(mixed.total==3 && mixed.ready==2 && mixed.startupFailures==1 && mixed.runtimeFailures==1)
    #expect(LaunchGroup.matrix([record(.failed,100)])[0].mixed==false)
    #expect(LaunchGroup.matrix([record(.notStarted,nil),record(.stopped,nil)]).isEmpty)
}

@Test func differentDigestsSeparateEqualSizeBuilds() {
    let tests=["a","b","a"].map { hex in
        Attempt(apk:sample(),mode:.standard,profile:"phone",activity:nil,tools:"test",date:.now,outcome:.stopped,
                code:0,readyMS:1,durationMS:4,issue:nil,evidence:Evidence(""),crash:false,stage:"running",
                agent:true,fingerprint:String(repeating:hex,count:64))
    }
    let groups=LaunchGroup.matrix(tests)
    #expect(groups.map(\.total).sorted()==[1,2])
    let csv=ReportCSV.matrix(groups)
    #expect(csv.contains(String(repeating:"a",count:64)))
    #expect(!csv.contains("example.apk"))
}
