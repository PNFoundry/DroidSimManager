import Foundation

public enum ReportCSV {
    // Treat all APK-derived fields as text, including spreadsheet formula prefixes.
    static func cell(_ value:String) -> String {
        var safe=value.replacingOccurrences(of:"\r",with:" ").replacingOccurrences(of:"\n",with:" ").replacingOccurrences(of:"\t",with:" ")
        if let first=safe.trimmingCharacters(in:.whitespacesAndNewlines).first, "=+-@＝＋－＠".contains(first) {
            safe="'"+safe
        }
        return "\""+safe.replacingOccurrences(of:"\"",with:"\"\"")+"\""
    }
    public static func encode(_ table:[[String]]) -> String {
        "\u{FEFF}"+table.map { row in row.map(cell).joined(separator:",") }.joined(separator:"\r\n")+"\r\n"
    }
    public static func batch(_ rows:[[String]]) -> String {
        encode([["app","package","version","version_code","sha256","profile","mode","muted","deny_all","round",
                 "ready_ms","probe","probe_ms","outcome","issue"]]+rows)
    }
    public static func matrix(_ groups:[LaunchGroup]) -> String {
        let dates=ISO8601DateFormatter()
        var table=[["package","version","apk_bytes","sha256","profile","mode","conditions","total","ready",
                    "startup_failures","runtime_failures","shutdown_warnings","last_issue","latest_utc","latest_ready_ms"]]
        for g in groups {
            let a=g.latest
            let build=[a.package,a.version,a.apkBytes.map(String.init) ?? "",a.apkSHA256 ?? "",a.profile,a.mode,a.conditions ?? ""]
            let counts=[g.total,g.ready,g.startupFailures,g.runtimeFailures,g.shutdownWarnings].map(String.init)
            let detail=[g.issue?.rawValue ?? "",dates.string(from:a.date),a.readyMS.map(String.init) ?? ""]
            table.append(build+counts+detail)
        }
        return encode(table)
    }
}
