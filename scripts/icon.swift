import AppKit

let dir = ".build/PN.iconset"
try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
for px in [16,32,128,256,512] {
    for scale in [1,2] {
        let n = px * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,
                                      samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,
                                      bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:bitmap)
        let ratio = CGFloat(n) / 1024
        NSGraphicsContext.current!.cgContext.scaleBy(x:ratio,y:ratio)
        let base = NSBezierPath(roundedRect:NSRect(x:84,y:84,width:856,height:856),xRadius:194,yRadius:194)
        NSGradient(starting:NSColor(srgbRed:0.23,green:0.19,blue:0.68,alpha:1),
                   ending:NSColor(srgbRed:0.42,green:0.51,blue:1,alpha:1))!.draw(in:base,angle:70)
        let device = NSBezierPath(roundedRect:NSRect(x:306,y:196,width:412,height:632),xRadius:84,yRadius:84)
        NSColor.white.setStroke()
        device.lineWidth = 48
        device.stroke()
        NSColor.white.setFill()
        NSBezierPath(roundedRect:NSRect(x:450,y:260,width:124,height:28),xRadius:14,yRadius:14).fill()
        let play = NSBezierPath()
        play.move(to:NSPoint(x:450,y:408))
        play.line(to:NSPoint(x:640,y:526))
        play.line(to:NSPoint(x:450,y:644))
        play.close()
        NSColor(srgbRed:0.52,green:1,blue:0.91,alpha:1).setFill()
        play.fill()
        NSGraphicsContext.current = nil
        let path = "\(dir)/icon_\(px)x\(px)" + (scale == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:path))
    }
}
