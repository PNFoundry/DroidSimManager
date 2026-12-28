import Foundation
import Darwin

public struct TransferLimits:Sendable,Equatable {
    public static let mib:Int64=1_048_576
    public static let manualChoices=[128,256,512,1024]
    public static let autoChoices=[32,64,128,256]
    public static let batchChoices=[256,512,1024]
    public let manual,automatic,batch:Int64
    public init(manual:Int=1024,automatic:Int=256,batch:Int=1024) {
        self.manual=Int64(Self.manualChoices.contains(manual) ? manual:1024)*Self.mib
        self.automatic=Int64(Self.autoChoices.contains(automatic) ? automatic:256)*Self.mib
        self.batch=Int64(Self.batchChoices.contains(batch) ? batch:1024)*Self.mib
    }
    public var policy:Int { Int(automatic/Self.mib)*10000+Int(batch/Self.mib) }
}

private struct FileStamp:Hashable,Sendable {
    let device:dev_t, inode:ino_t, size:Int64
    let modified,changed:timespec
    init(_ info:stat) {
        device=info.st_dev; inode=info.st_ino; size=info.st_size
        modified=info.st_mtimespec; changed=info.st_ctimespec
    }
    static func ==(a:Self,b:Self)->Bool {
        a.device==b.device && a.inode==b.inode && a.size==b.size &&
        a.modified.tv_sec==b.modified.tv_sec && a.modified.tv_nsec==b.modified.tv_nsec &&
        a.changed.tv_sec==b.changed.tv_sec && a.changed.tv_nsec==b.changed.tv_nsec
    }
    func hash(into hasher:inout Hasher) {
        hasher.combine(device); hasher.combine(inode); hasher.combine(size)
        hasher.combine(modified.tv_sec); hasher.combine(changed.tv_nsec)
    }
}

public struct MediaFile:Sendable,Identifiable {
    public let url:URL
    public let directory:String
    public let added,modified:Date
    fileprivate let stamp:FileStamp
    public var size:Int64 { stamp.size }
    public var id:String { url.path }
    public var name:String { url.lastPathComponent }
    public static let folders=["Pictures","Movies","Music","Alarms","Ringtones","Notifications"]
    public static let androidFolders=folders+["Download","DCIM","Documents"]
    public static func destination(_ url:URL,sub:String="")->String {
        switch url.pathExtension.lowercased() {
        case "jpg","jpeg","png","heic","webp","gif": return "Pictures"
        case "mov","mp4","m4v": return "Movies"
        case "mp3","aac","m4a","wav","aiff","ogg","flac","caf":
            return ["Alarms","Ringtones","Notifications"].contains(sub) ? sub:"Music"
        default: return "Download"
        }
    }
    static func safe(_ name:String)->Bool {
        Archive.safe(name) && !name.hasPrefix(".") && !name.contains("/") && name.utf8.count<=240
    }
    init(_ url:URL,_ directory:String,_ info:stat,added:Date?=nil) throws {
        guard url.isFileURL,Self.safe(url.lastPathComponent),info.st_mode&S_IFMT==S_IFREG,
              info.st_nlink==1,info.st_size>=0 else { throw HostError.file }
        self.url=url; self.directory=directory; stamp=FileStamp(info)
        self.added=added ?? Date(timeIntervalSince1970:Double(info.st_birthtimespec.tv_sec))
        modified=Date(timeIntervalSince1970:Double(info.st_mtimespec.tv_sec))
    }
    public static func picked(_ url:URL) throws -> Self {
        guard url.isFileURL else { throw HostError.file }
        let fd=open(url.path,O_RDONLY|O_NOFOLLOW_ANY|O_CLOEXEC|O_NONBLOCK)
        guard fd>=0 else { throw HostError.file }
        defer { close(fd) }
        var info=stat()
        guard fstat(fd,&info)==0 else { throw HostError.file }
        return try Self(url,destination(url,sub:url.deletingLastPathComponent().lastPathComponent),info)
    }
    func input() throws -> FileHandle {
        let fd=open(url.path,O_RDONLY|O_NOFOLLOW_ANY|O_CLOEXEC|O_NONBLOCK)
        guard fd>=0 else { throw HostError.file }
        let handle=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        try validate(handle)
        return handle
    }
    func validate(_ handle:FileHandle) throws {
        var info=stat()
        guard fstat(handle.fileDescriptor,&info)==0,info.st_nlink==1,FileStamp(info)==stamp else { throw HostError.changed }
    }
    public static func scan(_ root:URL) throws -> [MediaFile] { try inventory(root,guest:false) }
    fileprivate static func inventory(_ root:URL,guest:Bool) throws -> [MediaFile] {
        let base=open(root.path,O_RDONLY|O_DIRECTORY|O_NOFOLLOW_ANY|O_CLOEXEC)
        guard base>=0 else { throw HostError.unavailable }
        defer { close(base) }
        var result=[MediaFile]()
        for sub in guest ? androidFolders:[""]+folders {
            let fd=openat(base,sub.isEmpty ? ".":sub,O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC)
            guard fd>=0 else { continue }
            guard let stream=fdopendir(fd) else { close(fd);continue }
            defer { closedir(stream) }
            let folder=sub.isEmpty ? root:root.appendingPathComponent(sub)
            var seen=0
            while seen<4000, result.count<2000, let entry=readdir(stream) {
                try Task.checkCancellation()
                seen+=1
                let name=withUnsafePointer(to:&entry.pointee.d_name) {
                    $0.withMemoryRebound(to:CChar.self,capacity:1024) { String(validatingUTF8:$0) }
                }
                guard let name,safe(name) else { continue }
                let url=folder.appendingPathComponent(name,isDirectory:false)
                let kind=guest ? sub:destination(url,sub:sub)
                if !guest && kind=="Download" { continue }
                var info=stat()
                guard fstatat(fd,name,&info,AT_SYMLINK_NOFOLLOW)==0,info.st_mode&S_IFMT==S_IFREG else { continue }
                let added=guest ? nil:try? url.resourceValues(forKeys:[.addedToDirectoryDateKey]).addedToDirectoryDate
                if let file=try? Self(url,kind,info,added:added) { result.append(file) }
            }
        }
        return result.sorted{$0.name.localizedStandardCompare($1.name) == .orderedAscending}
    }
}

public enum MediaMatch:Equatable,Sendable {
    case absent, identical(String), different(String), unverified(String)
}

/// Only remember the verdict for a pair of unchanged file identities, never file data.
public struct MediaComparison:Sendable {
    private struct Pair:Hashable,Sendable { let a,b:FileStamp }
    private var cache=[Pair:Bool]()
    public init() {}
    public mutating func compare(_ files:[MediaFile],with guest:[MediaFile]) throws -> [String:MediaMatch] {
        let index=Dictionary(grouping:guest,by:{$0.name.lowercased()})
        var answer=[String:MediaMatch]()
        if cache.count>4000 { cache.removeAll() }
        for item in files {
            try Task.checkCancellation()
            let candidates=index[item.name.lowercased()] ?? []
            guard let other=candidates.first(where:{$0.directory==item.directory}) ?? candidates.first else {
                answer[item.id] = .absent
                continue
            }
            let key=Pair(a:item.stamp,b:other.stamp)
            let folder=other.directory
            if item.size != other.size { answer[item.id] = .different(folder);continue }
            if item.size>1024*TransferLimits.mib { answer[item.id] = .unverified(folder);continue }
            do {
                if cache[key]==nil { cache[key]=try Self.equal(item,other) }
                answer[item.id]=cache[key]==true ? .identical(folder):.different(folder)
            } catch is CancellationError { throw CancellationError() }
              catch { answer[item.id] = .unverified(folder) }
        }
        return answer
    }
    private static func equal(_ a:MediaFile,_ b:MediaFile) throws -> Bool {
        let first=try a.input(),second=try b.input()
        defer { try? first.close();try? second.close() }
        var left=a.size
        while left>0 {
            try Task.checkCancellation()
            let n=min(262144,Int(left))
            guard let x=try first.read(upToCount:n),let y=try second.read(upToCount:n),
                  x.count==n,y.count==n else { throw HostError.changed }
            if x != y { return false }
            left-=Int64(n)
        }
        try a.validate(first);try b.validate(second)
        return true
    }
}

public struct MediaResult:Sendable {
    public var copied=0,existing=0,skipped=0
    public var bytes:Int64=0
    public var failures=[String:HostError]()
    public init() {}
}
public struct CopyProgress:Sendable {
    public let file:String
    public let completed,total:Int64
}
public typealias CopyObserver = @Sendable (CopyProgress)->Void

extension GuestFiles {
    public var storage:URL { folder.deletingLastPathComponent() }
    public func validatedStorage() throws -> URL {
        let fd=open(storage.path,O_DIRECTORY|O_RDONLY|O_NOFOLLOW_ANY|O_CLOEXEC)
        guard fd>=0 else { throw HostError.unavailable }
        close(fd)
        return storage
    }
    public func inventory() throws -> [MediaFile] { try MediaFile.inventory(storage,guest:true) }

    public func send(_ source:URL) throws {
        let item=try MediaFile.picked(source)
        guard item.size<=TransferLimits().manual else { throw HostError.limit }
        try copyIn(item,progress:nil)
    }
    public func receive(_ name:String,to destination:URL) throws {
        guard MediaFile.safe(name) else { throw HostError.file }
        let url=folder.appendingPathComponent(name,isDirectory:false)
        let item=try MediaFile.picked(url)
        try export(item,to:destination)
    }
    public func export(_ item:MediaFile,to destination:URL,limit:Int64=TransferLimits().manual,
                       progress:CopyObserver?=nil) throws {
        let dir=item.url.deletingLastPathComponent()
        guard destination.isFileURL,MediaFile.androidFolders.contains(dir.lastPathComponent),
              dir.deletingLastPathComponent().path==storage.path,
              item.size<=min(limit,TransferLimits().manual) else { throw HostError.file }
        let out=open(destination.deletingLastPathComponent().path,O_RDONLY|O_DIRECTORY|O_NOFOLLOW_ANY|O_CLOEXEC)
        guard out>=0 else { throw HostError.unavailable }
        defer { close(out) }
        try Self.copy(item,into:out,name:destination.lastPathComponent,progress:progress)
    }
    public func importMedia(_ files:[MediaFile],automatic:Bool=false,limits:TransferLimits=TransferLimits(),
                            progress:CopyObserver?=nil) throws -> MediaResult {
        var result=MediaResult()
        for item in files {
            try Task.checkCancellation()
            guard item.size>0,item.size<=limits.batch-result.bytes,item.size<=(automatic ? limits.automatic:limits.manual) else {
                result.skipped+=1;result.failures[item.id] = .limit;continue
            }
            do {
                try copyIn(item,progress:progress)
                result.bytes+=item.size
                result.copied+=1
            } catch HostError.exists { result.existing+=1 }
              catch is CancellationError { throw CancellationError() }
              catch { result.skipped+=1;result.failures[item.id]=error as? HostError ?? .file }
        }
        return result
    }
    private func copyIn(_ item:MediaFile,progress:CopyObserver?) throws {
        guard MediaFile.androidFolders.contains(item.directory) else { throw HostError.file }
        let fd=open(storage.path,O_RDONLY|O_DIRECTORY|O_NOFOLLOW_ANY|O_CLOEXEC)
        guard fd>=0 else { throw HostError.unavailable }
        defer { close(fd) }
        guard mkdirat(fd,item.directory,0o700)==0 || errno==EEXIST else { throw HostError.unavailable }
        let dir=openat(fd,item.directory,O_DIRECTORY|O_RDONLY|O_NOFOLLOW|O_CLOEXEC)
        guard dir>=0 else { throw HostError.unavailable }
        defer { close(dir) }
        try Self.copy(item,into:dir,name:item.name,progress:progress)
    }
    static func copy(_ item:MediaFile,into dir:Int32,name:String,progress:CopyObserver?) throws {
        try Task.checkCancellation()
        guard MediaFile.safe(name) else { throw HostError.file }
        var info=stat()
        guard fstatat(dir,name,&info,AT_SYMLINK_NOFOLLOW) != 0 else { throw HostError.exists }
        guard errno==ENOENT else { throw HostError.file }
        var volume=statfs()
        guard fstatfs(dir,&volume)==0,UInt64(volume.f_bavail)*UInt64(volume.f_bsize)>=UInt64(item.size)+16*1024*1024
        else { throw HostError.space }
        let input=try item.input()
        defer { try? input.close() }
        let temp=".pn-"+UUID().uuidString
        let dst=openat(dir,temp,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW|O_CLOEXEC,0o600)
        guard dst>=0 else { throw HostError.file }
        let output=FileHandle(fileDescriptor:dst,closeOnDealloc:true)
        defer { try? output.close();unlinkat(dir,temp,0) }
        var left=item.size,last=ContinuousClock.now
        progress?(CopyProgress(file:item.id,completed:0,total:item.size))
        while left>0 {
            try Task.checkCancellation()
            guard let part=try input.read(upToCount:min(262144,Int(left))),!part.isEmpty else { throw HostError.file }
            try output.write(contentsOf:part)
            left-=Int64(part.count)
            if last.duration(to:.now) >= .milliseconds(100) {
                progress?(CopyProgress(file:item.id,completed:item.size-left,total:item.size))
                last = .now
            }
        }
        try Task.checkCancellation()
        try item.validate(input)
        try output.close()
        guard renameatx_np(dir,temp,dir,name,UInt32(RENAME_EXCL))==0 else {
            throw errno==EEXIST ? HostError.exists:HostError.file
        }
    }
}
