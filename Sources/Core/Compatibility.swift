import Foundation

/// Local observations only. Version and code come from the v1 history schema.
public struct Compatibility: Equatable {
    public let successes:Int
    public let latestSuccessful:Bool?
    public let startupFailures: Int
    public let runtimeFailures: Int
    public let decoderErrors: Bool
    public var failures: Int { startupFailures + runtimeFailures }

    public init(_ apk:APK, history:[Attempt]) {
        let matching = history.filter { item in
            guard let package = apk.package, let code = apk.code, !code.isEmpty, code != "?",
                  item.package == package, item.version.hasSuffix(" #"+code),
                  item.outcome != .notStarted
            else { return false }
            if let bytes=item.apkBytes { return bytes == apk.size }
            return item.summary.contains(" · \(apk.size) bytes\n")
        }
        let failed = matching.filter { $0.outcome.needsReview }
        let clean = matching.filter { item in
            !item.needsReview && item.reachedContent && item.code == 0 && item.issue == nil && item.probe != .timeout &&
            !["signals = ","Java fatal exception","ANR","shutdown deadline exceeded"].contains(where:item.summary.contains)
        }
        successes=clean.count
        let reviewed=matching.filter { $0.needsReview }
        latestSuccessful=(clean+reviewed).max(by:{ $0.date<$1.date }).map { !$0.needsReview }
        runtimeFailures = failed.filter(\.reachedContent).count
        startupFailures = failed.count - runtimeFailures
        decoderErrors = failed.contains { $0.summary.contains("FfmpegDecoderException") }
    }
}

public struct LaunchGroup:Identifiable {
    public let attemptIDs:[UUID]
    public let latest:Attempt
    public var id:UUID { latest.id }
    public let total, ready, startupFailures, runtimeFailures, shutdownWarnings:Int
    public let issue:LaunchIssue?
    public var mixed:Bool { ready > runtimeFailures && startupFailures+runtimeFailures>0 }

    public static func matrix(_ history:[Attempt]) -> [LaunchGroup] {
        let eligible=history.filter(\.reviewable)
        let groups=Dictionary(grouping:eligible) { item -> [String] in
            // Do not infer settings for legacy reports or combine unidentified APKs.
            guard let settings=item.conditions,let size=item.apkBytes,item.package != "?",!item.version.hasSuffix("#?") else { return [item.id.uuidString] }
            return [item.package,item.version,String(size),item.apkSHA256 ?? "",item.profile,item.mode,settings,item.isAgent ? "MCP":"Manager"]
        }
        return groups.values.compactMap { items -> LaunchGroup? in
            guard let newest=items.max(by:{ $0.date<$1.date }) else { return nil }
            let errors=items.filter { $0.outcome.needsReview }
            let runtime=errors.filter(\.reachedContent).count
            return LaunchGroup(attemptIDs:items.map(\.id),latest:newest,total:items.count,ready:items.filter(\.reachedContent).count,
                startupFailures:errors.count-runtime,runtimeFailures:runtime,
                shutdownWarnings:items.filter { $0.issue == .shutdownTimeout || $0.forcedStop == true }.count,
                issue:items.filter(\.needsReview).max(by:{ $0.date<$1.date })?.issue)
        }.sorted { $0.latest.date>$1.latest.date }
    }
}
