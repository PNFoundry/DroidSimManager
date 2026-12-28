import Foundation
import Darwin

/// Sample only descendants of the CLI jobs supplied by Manager.
public struct ResourceSample:Sendable {
    public let bytes:Int64
    public let cpu:Double?
    public let peak:Int64
    private let ticks:[UInt64:UInt64]
    private let instant:UInt64

    private static func usage(_ pid:pid_t) -> rusage_info_v2? {
        var info=rusage_info_v2()
        let result=withUnsafeMutablePointer(to:&info) {
            $0.withMemoryRebound(to:rusage_info_t?.self,capacity:1) {
                proc_pid_rusage(pid,RUSAGE_INFO_V2,$0)
            }
        }
        return result==0 ? info:nil
    }
    public static func sample(_ roots:[String:pid_t],previous:[String:Self]) -> [String:Self] {
        var seen=Set<pid_t>(), rows=[String:Self]()
        for (key,root) in roots where root>1 && getppidOf(root)==getpid() {
            var pending=[root], times=[UInt64:UInt64](), footprint:Int64=0
            let instant=mach_absolute_time()
            var delta:UInt64=0
            let old=previous[key]
            while let pid=pending.popLast(), seen.count<512 {
                guard seen.insert(pid).inserted,let info=usage(pid) else { continue }
                let start=info.ri_proc_start_abstime
                let consumed=info.ri_user_time+info.ri_system_time
                times[start]=consumed
                if let prior=old?.ticks[start],consumed>=prior { delta+=consumed-prior }
                footprint+=Int64(info.ri_phys_footprint)
                var children=[pid_t](repeating:0,count:128)
                let count=children.withUnsafeMutableBytes { proc_listchildpids(pid,$0.baseAddress,Int32($0.count)) }
                if count>0 {
                    pending.append(contentsOf:children.prefix(Int(count)).filter{ $0>1 && getppidOf($0)==pid })
                }
            }
            guard !times.isEmpty,getppidOf(root)==getpid() else { continue }
            let load=old.flatMap { instant>$0.instant ? 100*Double(delta)/Double(instant-$0.instant):nil }
            rows[key]=Self(bytes:footprint,cpu:load,peak:max(footprint,old?.peak ?? 0),ticks:times,instant:instant)
        }
        return rows
    }
    private static func getppidOf(_ pid:pid_t) -> pid_t? {
        var bsd=proc_bsdinfo()
        let length=Int32(MemoryLayout.size(ofValue:bsd))
        guard proc_pidinfo(pid,PROC_PIDTBSDINFO,0,&bsd,length)==length else { return nil }
        return pid_t(bsd.pbi_ppid)
    }
}
