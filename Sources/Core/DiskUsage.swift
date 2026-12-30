import Foundation
import Darwin

/// A read-only, bounded measurement. Never follows a symlink or crosses a volume.
public struct DiskUsage:Sendable,Equatable {
    public let url:URL
    public private(set) var bytes:Int64=0
    public private(set) var count=0
    public private(set) var partial=false
    private var fingerprint=0
    private let device:dev_t, inode:ino_t
    public init(_ url:URL,limit:Int=50000) throws {
        self.url=url
        guard url.isFileURL,limit>0 else { throw PackageFailure.unsafe }
        let fd=open(url.path,O_RDONLY|O_NONBLOCK|O_NOFOLLOW_ANY|O_CLOEXEC)
        guard fd>=0 else { throw PackageFailure.unsafe }
        defer { close(fd) }
        var state=stat()
        guard fstat(fd,&state)==0,state.st_uid==getuid() else { throw PackageFailure.unsafe }
        device=state.st_dev; inode=state.st_ino
        var hash=Hasher()
        func record(_ name:String,_ info:stat) {
            hash.combine(name);hash.combine(info.st_ino);hash.combine(info.st_size)
            hash.combine(info.st_ctimespec.tv_sec);hash.combine(info.st_ctimespec.tv_nsec)
        }
        record("",state)
        if state.st_mode&S_IFMT==S_IFREG {
            guard state.st_nlink==1 else { throw PackageFailure.unsafe }
            bytes=state.st_blocks*512;count=1
        } else {
            guard state.st_mode&S_IFMT==S_IFDIR else { throw PackageFailure.unsafe }
            var available=limit,total:Int64=0,files=0,incomplete=false
            let volume=state.st_dev
            func walk(_ dir:Int32,_ depth:Int) throws {
                guard depth<40,available>0 else { incomplete=true;return }
                var local=available
                try InstanceDisk.entries(dir,remaining:&local) { name,info in
                    guard available>0 else { incomplete=true;throw PackageFailure.unsafe }
                    available-=1
                    record(name,info)
                    guard info.st_dev==volume else { incomplete=true;return }
                    switch info.st_mode&S_IFMT {
                    case S_IFREG:
                        if info.st_nlink==1 { total+=info.st_blocks*512;files+=1 }
                    case S_IFDIR:
                        let child=openat(dir,name,O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC)
                        guard child>=0 else { incomplete=true;return }
                        defer { close(child) }
                        var actual=stat()
                        guard fstat(child,&actual)==0,actual.st_dev==volume,actual.st_ino==info.st_ino else { incomplete=true;return }
                        try walk(child,depth+1)
                    default: break
                    }
                }
                if local==0 { incomplete=true }
            }
            do { try walk(fd,0) }
            catch is CancellationError { throw CancellationError() }
            catch { incomplete=true }
            bytes=total;count=files;partial=incomplete
        }
        fingerprint=hash.finalize()
    }
    public func validate() throws {
        guard !partial,try DiskUsage(url)==self else { throw PackageFailure.changed }
    }
    /// Only registered Manager instance IDs supplied by the UI are eligible.
    public func stageInstance(in home:URL,registered:Set<String>,recovery:URL) throws -> URL {
        let id=url.lastPathComponent
        guard registered.contains(id),id.range(of:#"^pn-[a-f0-9]{24}$"#,options:.regularExpression) != nil,
              url.path==home.appendingPathComponent(".apksim/run/"+id).path else { throw PackageFailure.unsafe }
        try validate()
        let from=open(url.deletingLastPathComponent().path,O_RDONLY|O_DIRECTORY|O_NOFOLLOW_ANY|O_CLOEXEC)
        guard from>=0 else { throw PackageFailure.unsafe }
        defer { close(from) }
        let to=open(recovery.path,O_RDONLY|O_DIRECTORY|O_NOFOLLOW_ANY|O_CLOEXEC)
        guard to>=0 else { throw PackageFailure.unsafe }
        defer { close(to) }
        var s=stat()
        guard fstat(to,&s)==0,s.st_uid==getuid(),s.st_mode&0o077==0,
              fstatat(from,id,&s,AT_SYMLINK_NOFOLLOW)==0,s.st_dev==device,s.st_ino==inode,
              s.st_mode&S_IFMT==S_IFDIR,
              renameatx_np(from,id,to,id,UInt32(RENAME_EXCL))==0 else { throw PackageFailure.changed }
        guard fstatat(to,id,&s,AT_SYMLINK_NOFOLLOW)==0,s.st_dev==device,s.st_ino==inode else {
            _=renameatx_np(to,id,from,id,UInt32(RENAME_EXCL))
            throw PackageFailure.changed
        }
        return recovery.appendingPathComponent(id)
    }
}
