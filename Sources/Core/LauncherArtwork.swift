import Foundation
import CoreGraphics
import ImageIO

// Small, static subset of Android drawables. Only aapt2's text is parsed.
// Unsupported artwork falls back to the catalog placeholder.
struct LauncherArtwork {
    let archive:Archive
    let tool:String

    static func xmlName(_ metadata:String) -> String? {
        candidates(metadata,members:[]).first
    }

    static func candidates(_ metadata:String,members:some Sequence<String>) -> [String] {
        var paths:[String]=[]
        for line in metadata.split(separator:"\n").reversed() {
            let path:Substring
            if line.hasPrefix("application-icon-"), let idx=line.firstIndex(of:"'") {
                path=line[line.index(after:idx)...]
            } else if line.hasPrefix("launchable-activity:") || line.hasPrefix("application:"),
                      let start=line.range(of:" icon='") { path=line[start.upperBound...] }
            else { continue }
            let name=String(path.prefix { $0 != "'" })
            if name.hasPrefix("res/"),name.hasSuffix(".xml"),Archive.safe(name),!paths.contains(name) {
                paths.append(name)
                if paths.count==3 { return paths }
            }
        }
        let names=["ic_launcher.xml","ic_launcher_round.xml","app_icon.xml","ic_app_icon.xml","launcher_icon.xml"]
        var fallback:[(Int,String)]=[]
        for path in members where path.hasSuffix(".xml") {
            let parts=path.split(separator:"/")
            guard parts.count==3,parts[0]=="res",parts[1].hasPrefix("mipmap") || parts[1].hasPrefix("drawable"),
                  let index=names.firstIndex(of:String(parts[2])),Archive.safe(path),!paths.contains(path) else { continue }
            fallback.append((index*2+(parts[1].contains("anydpi") ? 0 : 1),path))
            if fallback.count==24 { break }
        }
        paths+=fallback.sorted { $0.0<$1.0 }.map { $0.1 }
        return Array(paths.prefix(3))
    }

    private func dump(_ args:[String],limit:Int) async throws -> String {
        try Task.checkCancellation()
        let bytes = try await Runner().bytes(Command(tool,["dump"]+args),timeout:4,limit:limit)
        return String(decoding:bytes,as:UTF8.self)
    }

    private struct Element {
        let type:String
        let indent:Int
        var fields:[String:String] = [:]
    }
    private func tree(_ name:String) async throws -> [Element] {
        guard name.hasPrefix("res/"),name.hasSuffix(".xml"),
              try archive.read(name,limit:131072).starts(with:[3,0]) else { throw ArchiveError.unsupported }
        let text=try await dump(["xmltree",archive.url.path,"--file",name],limit:196608)
        var elements:[Element]=[]
        for raw in text.split(separator:"\n") {
            let line=raw.drop(while:{ $0==" " })
            if line.hasPrefix("E: "),let type=line.dropFirst(3).split(separator:" ").first {
                guard elements.count<96 else { throw ArchiveError.limit }
                elements.append(Element(type:String(type),indent:raw.utf8.count-line.utf8.count))
            } else if line.hasPrefix("A: "),!elements.isEmpty,let pos=line.firstIndex(of:"="),
                      let key=line[..<pos].split(separator:":").last?.prefix(while:{ $0 != "(" }) {
                let value=line[line.index(after:pos)...]
                elements[elements.count-1].fields[String(key)]=value.first == "\"" ?
                    String(value.dropFirst().prefix { $0 != "\"" }) : String(value.prefix { $0 != " " })
            }
        }
        return elements
    }

    // Only keep color and drawable resources, never arbitrary strings from the APK.
    private func resources() async throws -> [String:String] {
        let output=try await dump(["resources",archive.url.path],limit:8388608)
        var values:[String:String]=[:], key:String?
        for line in output.split(separator:"\n") {
            let row=line.drop(while:{ $0==" " })
            if row.hasPrefix("resource ") {
                let fields=row.split(separator:" ",maxSplits:3)
                key=nil
                if fields.count>=3, ["drawable/","mipmap/","color/"].contains(where:{ fields[2].hasPrefix($0) }) {
                    key="@"+fields[1]
                }
            } else if let key, values[key]==nil, row.first=="(", let end=row.firstIndex(of:")") {
                let data=row[row.index(after:end)...].drop(while:{ $0==" " })
                if data.hasPrefix("(file) res/"),let path=data.dropFirst(7).split(separator:" ").first {
                    values[key]=String(path)
                } else if data.first=="#" || data.hasPrefix("@0x") {
                    values[key]=String(data.prefix(while:{ $0 != " " }))
                }
            }
        }
        return values
    }

    private static func resolve(_ input:String,_ map:[String:String]) -> String {
        var value=input
        for _ in 0..<4 {
            guard let next=map[value] else { break }
            value=next
        }
        return value
    }

    private static func color(_ value:String) -> CGColor? {
        guard value.first=="#", [7,9].contains(value.count),let n=UInt32(value.dropFirst(),radix:16) else { return nil }
        return CGColor(red:CGFloat((n>>16)&255)/255,green:CGFloat((n>>8)&255)/255,
                       blue:CGFloat(n&255)/255,alpha:value.count==7 ? 1 : CGFloat(n>>24)/255)
    }

    func render(_ name:String) async throws -> Data {
        guard let ctx=CGContext(data:nil,width:104,height:104,bitsPerComponent:8,bytesPerRow:0,
              space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw ArchiveError.limit }
        let root=try await tree(name)
        let adaptive=root.first?.type=="adaptive-icon"
        let needsTable=adaptive || root.contains { $0.fields["fillColor"]?.hasPrefix("@") == true }
        let map=needsTable ? try await resources() : [:]
        let box=CGRect(x:0,y:0,width:104,height:104)
        if adaptive {
            ctx.addPath(CGPath(roundedRect:box,cornerWidth:22,cornerHeight:22,transform:nil))
            ctx.clip()
        }
        for kind in (adaptive ? ["background","foreground"] : ["vector"]) {
            let elements:[Element]
            if adaptive {
                guard let ref=root.first(where:{ $0.type==kind })?.fields["drawable"] else { throw ArchiveError.unsupported }
                let resource=Self.resolve(ref,map)
                if let color=Self.color(resource) {
                    ctx.setFillColor(color)
                    ctx.fill(box)
                    continue
                }
                guard resource.hasPrefix("res/"),Archive.safe(resource) else { throw ArchiveError.unsupported }
                if !resource.hasSuffix(".xml") {
                    guard let image=thumbnail(try archive.read(resource,limit:524288),156) else { throw ArchiveError.unsupported }
                    ctx.draw(image,in:box.insetBy(dx:-26,dy:-26))
                    continue
                }
                elements=try await tree(resource)
            } else { elements=root }
            guard let vector=elements.first,vector.type=="vector",elements.count>1,
                  let w=Double(vector.fields["viewportWidth"] ?? ""),let h=Double(vector.fields["viewportHeight"] ?? ""),
                  (1...8192).contains(w),(1...8192).contains(h) else { throw ArchiveError.unsupported }
            ctx.saveGState()
            let size:CGFloat=adaptive ? 156 : 104
            ctx.translateBy(x:(104-size)/2,y:(104+size)/2)
            ctx.scaleBy(x:size/w,y:-size/h)
            // aapt2 prints siblings at the same indentation. Keep transforms scoped to their subtree.
            var groups:[(indent:Int,matrix:CGAffineTransform)]=[]
            for element in elements.dropFirst() {
                while let last=groups.last, last.indent>=element.indent { groups.removeLast() }
                let parent=groups.last?.matrix ?? .identity
                func scalar(_ key:String,_ fallback:Double) throws -> CGFloat {
                    guard let string=element.fields[key] else { return fallback }
                    guard let n=Double(string),abs(n)<=16384 else { throw ArchiveError.corrupt }
                    return n
                }
                if element.type=="group" {
                    guard groups.count<12 else { throw ArchiveError.limit }
                    let px=try scalar("pivotX",0),py=try scalar("pivotY",0)
                    let matrix = try parent.translatedBy(x:px+scalar("translateX",0),y:py+scalar("translateY",0))
                        .rotated(by:scalar("rotation",0)*(.pi/180))
                        .scaledBy(x:scalar("scaleX",1),y:scalar("scaleY",1))
                        .translatedBy(x:-px,y:-py)
                    guard [matrix.a,matrix.b,matrix.c,matrix.d].allSatisfy({ abs($0)<=128 }),
                          abs(matrix.tx)<=32768,abs(matrix.ty)<=32768 else { throw ArchiveError.limit }
                    groups.append((element.indent,matrix))
                    continue
                }
                guard element.type=="path", let d=element.fields["pathData"],
                      let fill=Self.color(Self.resolve(element.fields["fillColor"] ?? "",map)) else { throw ArchiveError.unsupported }
                let alpha=try scalar("fillAlpha",1)
                guard (0...1).contains(alpha) else { throw ArchiveError.corrupt }
                let shape=try Self.path(d)
                ctx.saveGState()
                ctx.concatenate(parent)
                ctx.setAlpha(alpha)
                ctx.setFillColor(fill)
                ctx.addPath(shape)
                ctx.fillPath(using:element.fields["fillType"]=="1" ? .evenOdd : .winding)
                ctx.restoreGState()
            }
            ctx.restoreGState()
        }
        try archive.unchanged()
        let png=NSMutableData()
        guard let image=ctx.makeImage(),let dest=CGImageDestinationCreateWithData(png,"public.png" as CFString,1,nil) else {
            throw ArchiveError.corrupt
        }
        CGImageDestinationAddImage(dest,image,nil)
        guard CGImageDestinationFinalize(dest) else { throw ArchiveError.corrupt }
        return png as Data
    }

    // Convert Android's endpoint arc to a transformed unit circle. Bound scaled radii
    // and reject non-finite intermediates before passing anything to CoreGraphics.
    private static func arc(_ path:CGMutablePath,to end:CGPoint,rx:CGFloat,ry:CGFloat,
                            rotation:CGFloat,large:Bool,sweep:Bool) throws {
        let start=path.currentPoint
        if start==end { return }
        guard rx>0,ry>0 else { path.addLine(to:end); return }
        let angle=rotation * (.pi/180), c=cos(angle), s=sin(angle)
        let dx=(start.x-end.x)/2, dy=(start.y-end.y)/2
        let x=(c*dx+s*dy)/rx, y=(c*dy-s*dx)/ry
        let length=hypot(x,y)
        let scale=max(1,length)
        guard length.isFinite,length>0,scale*rx<=65536,scale*ry<=65536 else { throw ArchiveError.limit }
        let distance=sqrt(max(0,1-min(1,length*length))) * (large==sweep ? -1 : 1)
        let u=y/length*distance, v = -x/length*distance
        let cx=(start.x+end.x)/2 + c*rx*u - s*ry*v
        let cy=(start.y+end.y)/2 + s*rx*u + c*ry*v
        let from=atan2(y/scale-v,x/scale-u)
        let to=atan2(-y/scale-v,-x/scale-u)
        let matrix=CGAffineTransform(translationX:cx,y:cy).rotated(by:angle).scaledBy(x:rx*scale,y:ry*scale)
        path.addArc(center:.zero,radius:1,startAngle:from,endAngle:to,clockwise:!sweep,transform:matrix)
    }

    static func path(_ data:String) throws -> CGPath {
        let scan=Foundation.Scanner(string:data)
        scan.locale=Locale(identifier:"en_US_POSIX")
        scan.charactersToBeSkipped=CharacterSet(charactersIn:" ,\t\r\n")
        let path=CGMutablePath()
        var command:Character="?", steps=0
        var lastCubic:CGPoint?, lastQuad:CGPoint?
        func reflect(_ control:CGPoint?) -> CGPoint {
            let at=path.currentPoint
            guard let control else { return at }
            return CGPoint(x:2*at.x-control.x,y:2*at.y-control.y)
        }
        func number() throws -> CGFloat {
            guard let n=scan.scanDouble(),abs(n)<=16384 else { throw ArchiveError.corrupt }
            return n
        }
        while !scan.isAtEnd {
            steps+=1
            guard steps<=4096 else { throw ArchiveError.limit }
            let cursor=scan.currentIndex
            if let op=scan.scanCharacter() {
                if op.isLetter { command=op }
                else { scan.currentIndex=cursor }
            }
            if steps==1 && command.uppercased() != "M" { throw ArchiveError.corrupt }
            let base=command.isLowercase && !path.isEmpty ? path.currentPoint : .zero
            func point() throws -> CGPoint { try CGPoint(x:base.x+number(),y:base.y+number()) }
            let op=command.uppercased()
            if op != "C" && op != "S" { lastCubic=nil }
            if op != "Q" && op != "T" { lastQuad=nil }
            switch op {
            case "M": path.move(to:try point()); command=command.isLowercase ? "l":"L"
            case "L": path.addLine(to:try point())
            case "H": path.addLine(to:CGPoint(x:base.x+(try number()),y:path.currentPoint.y))
            case "V": path.addLine(to:CGPoint(x:path.currentPoint.x,y:base.y+(try number())))
            case "C","S":
                let a=op=="S" ? reflect(lastCubic) : try point()
                let b=try point()
                path.addCurve(to:try point(),control1:a,control2:b)
                lastCubic=b
            case "Q","T":
                let a=op=="T" ? reflect(lastQuad) : try point()
                path.addQuadCurve(to:try point(),control:a)
                lastQuad=a
            case "A":
                let rx=try number(), ry=try number(), rotation=try number()
                let large=try number(), sweep=try number()
                guard [0,1].contains(large), [0,1].contains(sweep) else { throw ArchiveError.corrupt }
                try arc(path,to:point(),rx:abs(rx),ry:abs(ry),rotation:rotation,large:large==1,sweep:sweep==1)
            case "Z": path.closeSubpath(); command="?"
            default: throw ArchiveError.unsupported
            }
        }
        guard !path.isEmpty else { throw ArchiveError.corrupt }
        return path
    }
}
