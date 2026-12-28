import Foundation
import CryptoKit
import Darwin
import zlib

public enum ArchiveError: Error, LocalizedError {
    case corrupt, unsupported, unsafe, limit, changed
    public var errorDescription: String? {
        switch self {
        case .corrupt: return "Invalid APK / ZIP structure or CRC."
        case .unsupported: return "Unsupported ZIP feature (encryption, ZIP64 or compression)."
        case .unsafe: return "Unsafe or duplicate ZIP entry."
        case .limit: return "Archive or preview exceeds the safety limit."
        case .changed: return "File changed. Refresh and try again."
        }
    }
}

public struct Member: Identifiable, Sendable {
    public let name: String
    public let size: Int
    public var id: String { name }
    fileprivate let packed, offset, method: Int
    fileprivate let crc: UInt32
    public var isResource: Bool { name.hasPrefix("res/") || name.hasPrefix("assets/") || name == "resources.arsc" }
}

private extension Data {
    func u16(_ i:Int) -> Int { Int(self[i]) | (Int(self[i+1]) << 8) }
    func u32(_ i:Int) -> Int { u16(i) | (u16(i+2) << 16) }
}

// Classic APK ZIPs only. Central directory and local names must agree.
// No member is ever extracted to a filesystem path.
struct Archive {
    let url: URL
    let size: Int
    let members: [Member]
    private let file: FileHandle
    private let original: stat
    private let centralOffset: Int

    init(_ url: URL) throws {
        guard url.isFileURL else { throw ArchiveError.unsafe }
        let fd = open(url.path,O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw ArchiveError.unsafe }
        let file = FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        var st = stat()
        guard fstat(fd,&st) == 0, st.st_mode & S_IFMT == S_IFREG, st.st_size >= 22 else { throw ArchiveError.corrupt }
        let size = Int(st.st_size)
        guard size <= 1_073_741_824 else { throw ArchiveError.limit }
        let count = min(size,65557)
        try file.seek(toOffset:UInt64(size-count))
        guard let tail = try file.read(upToCount:count), tail.count == count,
              let e = stride(from:count-22,through:0,by:-1).first(where:{ tail.u32($0) == 0x06054b50 && $0+22+tail.u16($0+20)==count })
        else { throw ArchiveError.corrupt }
        let n = tail.u16(e+10), length = tail.u32(e+12), offset = tail.u32(e+16)
        guard tail.u32(e+4) == 0, tail.u16(e+8)==n, n != 65535 else { throw ArchiveError.unsupported }
        guard n <= 50000, length <= 16*1024*1024 else { throw ArchiveError.limit }
        guard n > 0, offset+length == size-count+e else { throw ArchiveError.corrupt }
        try file.seek(toOffset:UInt64(offset))
        guard let table = try file.read(upToCount:length), table.count == length else { throw ArchiveError.corrupt }
        var entries:[Member] = [], seen = Set<String>(), total = 0, i = 0
        for _ in 0..<n {
            try Task.checkCancellation()
            guard i+46 <= length, table.u32(i)==0x02014b50 else { throw ArchiveError.corrupt }
            let flags = table.u16(i+8), method = table.u16(i+10)
            let packed = table.u32(i+20), bytes = table.u32(i+24), width = table.u16(i+28)
            let next = i+46+width+table.u16(i+30)+table.u16(i+32)
            let local = table.u32(i+42)
            guard flags & 0x41 == 0, [0,8].contains(method), table.u16(i+34) == 0 else { throw ArchiveError.unsupported }
            guard width>0, width<=1024, next<=length, local+30+width+packed<=offset,
                  method != 0 || bytes == packed else { throw ArchiveError.corrupt }
            let raw = table.subdata(in:i+46..<i+46+width)
            guard let name = String(data:raw,encoding:.utf8), Self.safe(name),
                  seen.insert(name).inserted, (table.u16(i+40) & 0xf000) != 0xa000 else { throw ArchiveError.unsafe }
            total += bytes
            guard total <= 3_221_225_472, bytes <= 536870912,
                  bytes <= max(1_048_576,packed*250),
                  name != "AndroidManifest.xml" || bytes<=4_194_304,
                  name != "resources.arsc" || bytes<=67_108_864 else { throw ArchiveError.limit }
            entries.append(Member(name:name,size:bytes,packed:packed,offset:local,method:method,crc:UInt32(table.u32(i+16))))
            i = next
        }
        guard i==length,seen.contains("AndroidManifest.xml") else { throw ArchiveError.corrupt }
        var end = 0
        for entry in entries.sorted(by:{$0.offset < $1.offset}) {
            guard entry.offset >= end else { throw ArchiveError.corrupt }
            end = entry.offset + 30 + entry.name.utf8.count + entry.packed
        }
        self.centralOffset = offset
        self.url=url; self.size=size; self.file=file; self.members=entries; self.original=st
    }

    static func safe(_ name:String) -> Bool {
        guard !name.isEmpty, !name.hasPrefix("/"), !name.contains("\\"), !name.contains(":"),
              !name.contains("//"), name.rangeOfCharacter(from:.controlCharacters) == nil else { return false }
        return !name.split(separator:"/").contains { $0 == ".." || $0 == "." }
    }

    func unchanged() throws {
        var current = stat()
        guard lstat(url.path,&current)==0, current.st_dev == original.st_dev, current.st_ino == original.st_ino,
              current.st_size == original.st_size, current.st_mtimespec.tv_sec == original.st_mtimespec.tv_sec,
              current.st_mtimespec.tv_nsec == original.st_mtimespec.tv_nsec else { throw ArchiveError.changed }
    }

    // Copy from the descriptor we checked, without following a replacement at the source path.
    func copyBytes(to destination:URL) throws {
        let fd=open(destination.path,O_WRONLY | O_CLOEXEC | O_NOFOLLOW | O_EXCL | O_CREAT,0o600)
        guard fd>=0 else { throw ArchiveError.unsafe }
        let out=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        defer { try? out.close() }
        try file.seek(toOffset:0)
        var left=size
        while left>0 {
            try Task.checkCancellation()
            guard let chunk=try file.read(upToCount:min(left,1048576)),!chunk.isEmpty else { throw ArchiveError.changed }
            try out.write(contentsOf:chunk)
            left-=chunk.count
        }
        try unchanged()
    }

    func sha256() throws -> String {
        var hash = SHA256()
        try file.seek(toOffset:0)
        var left = size
        while left > 0 {
            try Task.checkCancellation()
            guard let chunk = try file.read(upToCount:min(left,1048576)), !chunk.isEmpty else { throw ArchiveError.changed }
            hash.update(data:chunk)
            left -= chunk.count
        }
        try unchanged()
        return hash.finalize().map { String(format:"%02x",$0) }.joined()
    }

    func read(_ name:String, limit:Int) throws -> Data {
        guard let m = members.first(where:{$0.name==name}) else { throw ArchiveError.corrupt }
        guard m.size <= limit, m.packed <= limit+65536 else { throw ArchiveError.limit }
        try file.seek(toOffset:UInt64(m.offset))
        guard let h = try file.read(upToCount:30),h.count==30,h.u32(0)==0x04034b50,
              h.u16(6)&0x41==0,h.u16(8)==m.method,h.u16(26)==name.utf8.count,
              let local = try file.read(upToCount:h.u16(26)),local==Data(name.utf8) else { throw ArchiveError.corrupt }
        let start = m.offset+30+h.u16(26)+h.u16(28)
        let next = members.lazy.map(\.offset).filter { $0>m.offset }.min() ?? centralOffset
        guard start+m.packed <= next else { throw ArchiveError.corrupt }
        try file.seek(toOffset:UInt64(start))
        let data = try file.read(upToCount:m.packed) ?? Data()
        guard data.count == m.packed else { throw ArchiveError.corrupt }
        var result = data
        if m.method == 8 {
            var stream = z_stream()
            guard inflateInit2_(&stream,-MAX_WBITS,ZLIB_VERSION,Int32(MemoryLayout<z_stream>.size)) == Z_OK
            else { throw ArchiveError.corrupt }
            defer { inflateEnd(&stream) }
            result = Data(count:m.size+1)
            let status = data.withUnsafeBytes { src in
                result.withUnsafeMutableBytes { dst in
                    stream.next_in = UnsafeMutablePointer(mutating:src.bindMemory(to:Bytef.self).baseAddress)
                    stream.avail_in = uInt(src.count)
                    stream.next_out = dst.bindMemory(to:Bytef.self).baseAddress
                    stream.avail_out = uInt(dst.count)
                    return inflate(&stream,Z_FINISH)
                }
            }
            guard status == Z_STREAM_END,stream.total_out == m.size,stream.total_in == m.packed else { throw ArchiveError.corrupt }
            result.removeLast()
        }
        let crc = result.withUnsafeBytes { crc32(0,$0.bindMemory(to:Bytef.self).baseAddress,uInt($0.count)) }
        guard crc == m.crc else { throw ArchiveError.corrupt }
        return result
    }
}
