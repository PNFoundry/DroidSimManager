import Foundation
import Darwin

public struct StorageFolder:Identifiable,Sendable {
    public let id:String
    public var files=0, bytes:Int64=0
    fileprivate let device:dev_t, inode:ino_t
    public var name:String { (id as NSString).lastPathComponent }
    public var parent:String { (id as NSString).deletingLastPathComponent }
    public var android:String { "/sdcard/"+id }
}

public struct StorageTree:Sendable {
    public var folders=[StorageFolder]()
    public var bytes:Int64=0
    public var system:Int64=0
    public var cache:Int64=0
    public var files=0
    public var largest=[MediaFile]()
    public var partial=false
    public init() {}
}

/// Keep file operations relative to a verified, unchanged directory. Only the
/// selected package's external files and media trees are accessible under Android.
public struct InstanceDisk:Sendable {
    public let base:URL
    public let package:String
    public init(root:URL,id:String,package:String) throws {
        guard package.range(of:#"^[a-zA-Z0-9_]+(\.[a-zA-Z0-9_]+)*$"#,options:.regularExpression) != nil,
              package.utf8.count<=240 else { throw HostError.unavailable }
        self.package=package
        base=try GuestFiles(id,root:root).storage
    }
    private var scoped:[String] { ["Android/data/"+package+"/files","Android/media/"+package] }
    private func permitted(_ path:String) -> Bool {
        guard !path.isEmpty,path.split(separator:"/",omittingEmptySubsequences:false).allSatisfy({MediaFile.safe(String($0))}) else { return false }
        let first=path.split(separator:"/").first?.lowercased()
        if first=="android" { return scoped.contains { path==$0 || path.hasPrefix($0+"/") } }
        return first != "lost.dir"
    }
    private static func directory(_ url:URL) throws -> Int32 {
        let fd=open(url.path,O_RDONLY|O_DIRECTORY|O_NOFOLLOW_ANY|O_CLOEXEC)
        guard fd>=0 else { throw HostError.unavailable }
        return fd
    }
    static func entries(_ fd:Int32,remaining:inout Int,body:(String,stat)throws->Void) throws {
        let copy=dup(fd)
        guard copy>=0 else { throw HostError.unavailable }
        guard let stream=fdopendir(copy) else { close(copy);throw HostError.unavailable }
        defer { closedir(stream) }
        while remaining>0 {
            try Task.checkCancellation()
            errno=0
            guard let entry=readdir(stream) else {
                if errno != 0 { throw HostError.unavailable }
                break
            }
            remaining-=1
            let filename=withUnsafePointer(to:&entry.pointee.d_name) {
                $0.withMemoryRebound(to:CChar.self,capacity:1024) { String(validatingUTF8:$0) }
            }
            guard let name=filename,name != ".",name != ".." else { continue }
            var info=stat()
            guard fstatat(fd,name,&info,AT_SYMLINK_NOFOLLOW)==0 else { continue }
            try body(name,info)
        }
    }
    public static func inventory(_ root:URL) throws -> [String] {
        if !FileManager.default.fileExists(atPath:root.path) { return [] }
        let fd=try directory(root)
        defer { close(fd) }
        var limit=10000,names=[String]()
        try entries(fd,remaining:&limit) { name,info in
            if info.st_mode&S_IFMT==S_IFDIR && MediaFile.safe(name) { names.append(name) }
        }
        return names.sorted()
    }
    public func scan() throws -> StorageTree {
        var result=StorageTree(),budget=50000
        let root=base.deletingLastPathComponent()
        let parent=try Self.directory(root)
        defer { close(parent) }
        func walk(_ fd:Int32,_ path:String,_ visible:Bool,_ depth:Int) throws -> (Int,Int64) {
            var count=0,size:Int64=0
            guard depth<24,budget>0,result.folders.count<4096 else { result.partial=true;return (0,0) }
            var local=min(10000,budget)
            do {
                try Self.entries(fd,remaining:&local) { name,info in
                    guard budget>0 else { result.partial=true; return }
                    budget-=1
                    if visible && !MediaFile.safe(name) { return }
                    let rel=path.isEmpty ? name:path+"/"+name
                    if visible && !permitted(rel) { return }
                    if info.st_mode&S_IFMT==S_IFREG && info.st_nlink==1 {
                        count+=1;size+=info.st_size
                        if visible,info.st_size>0,(result.largest.count<10 || info.st_size>(result.largest.last?.size ?? 0)),
                           let file=try? MediaFile(base.appendingPathComponent(rel,isDirectory:false),path,info) {
                            result.largest.append(file)
                            result.largest.sort { $0.size>$1.size }
                            if result.largest.count>10 { result.largest.removeLast() }
                        }
                    } else if info.st_mode&S_IFMT==S_IFDIR {
                        let child=openat(fd,name,O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC)
                        guard child>=0 else { result.partial=true;return }
                        defer { close(child) }
                        let sub=try walk(child,rel,visible,depth+1)
                        count+=sub.0;size+=sub.1
                    }
                }
            } catch is CancellationError { throw CancellationError() }
              catch { result.partial=true }
            if local==0 { result.partial=true }
            if visible {
                var i=stat()
                if fstat(fd,&i)==0 {
                    result.folders.append(StorageFolder(id:path,files:count,bytes:size,device:i.st_dev,inode:i.st_ino))
                }
            }
            return (count,size)
        }
        for part in [""]+scoped {
            let url=part.isEmpty ? base:base.appendingPathComponent(part)
            guard let fd=try? Self.directory(url) else { continue }
            defer { close(fd) }
            let n=try walk(fd,part,true,0)
            result.files+=n.0;result.bytes+=n.1
        }
        for name in ["data","cache"] {
            let fd=openat(parent,name,O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC)
            guard fd>=0 else { continue }
            defer { close(fd) }
            let size=try walk(fd,name,false,0).1
            if name=="cache" { result.cache=size } else { result.system=size }
        }
        result.folders.sort{$0.id.localizedStandardCompare($1.id) == .orderedAscending}
        return result
    }
    public func location(_ folder:StorageFolder) throws -> URL {
        guard folder.id.isEmpty || permitted(folder.id) else { throw HostError.unavailable }
        let url=folder.id.isEmpty ? base:base.appendingPathComponent(folder.id,isDirectory:true)
        let fd=try verified(folder,url)
        close(fd)
        return url
    }
    private func verified(_ folder:StorageFolder,_ url:URL) throws -> Int32 {
        let fd=try Self.directory(url)
        var info=stat()
        guard fstat(fd,&info)==0,info.st_ino==folder.inode,info.st_dev==folder.device else {
            close(fd);throw HostError.changed
        }
        return fd
    }
    public func list(_ folder:StorageFolder) throws -> [MediaFile] {
        let url=try location(folder)
        let fd=try verified(folder,url)
        defer { close(fd) }
        var limit=10000,items=[MediaFile]()
        try Self.entries(fd,remaining:&limit) { name,info in
            if let item=try? MediaFile(url.appendingPathComponent(name,isDirectory:false),folder.id,info) { items.append(item) }
        }
        return items.sorted{$0.name.localizedStandardCompare($1.name) == .orderedAscending}
    }
    public func add(_ item:MediaFile,to folder:StorageFolder,progress:CopyObserver?=nil) throws {
        guard item.size<=TransferLimits().manual else { throw HostError.limit }
        let fd=try verified(folder,location(folder))
        defer { close(fd) }
        try GuestFiles.copy(item,into:fd,name:item.name,progress:progress)
    }
    private func check(_ item:MediaFile,_ folder:StorageFolder) throws -> URL {
        let dir=try location(folder)
        guard item.url.deletingLastPathComponent().path==dir.path,item.directory==folder.id else { throw HostError.file }
        return dir
    }
    public func export(_ item:MediaFile,from folder:StorageFolder,to target:URL,progress:CopyObserver?=nil) throws {
        _=try check(item,folder)
        guard item.size<=TransferLimits().manual,target.isFileURL else { throw HostError.limit }
        let fd=try Self.directory(target.deletingLastPathComponent())
        defer { close(fd) }
        try GuestFiles.copy(item,into:fd,name:target.lastPathComponent,progress:progress)
    }
    // Stage into a private directory on the same volume. Never hand a mutable
    // guest path to a recursive trash operation or unlink an unverified file.
    public func stageForTrash(_ item:MediaFile,from folder:StorageFolder,in staging:URL) throws -> URL {
        let handle=try item.input()
        let src=try verified(folder,check(item,folder))
        defer { close(src); try? handle.close() }
        let dst=try Self.directory(staging)
        defer { close(dst) }
        let name=item.name
        var original=stat(),moved=stat()
        guard fstat(handle.fileDescriptor,&original)==0,
              renameatx_np(src,name,dst,name,UInt32(RENAME_EXCL))==0 else { throw HostError.file }
        guard fstatat(dst,name,&moved,AT_SYMLINK_NOFOLLOW)==0,moved.st_ino==original.st_ino,
              moved.st_dev==original.st_dev,moved.st_nlink==1 else {
            _=renameatx_np(dst,name,src,name,UInt32(RENAME_EXCL))
            throw HostError.changed
        }
        return staging.appendingPathComponent(name)
    }
}
