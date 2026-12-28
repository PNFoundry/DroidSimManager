import AppKit
let folder=URL(fileURLWithPath:CommandLine.arguments[1])
for scale in [1,2] {
    let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:820*scale,pixelsHigh:604*scale,
        bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    let context=NSGraphicsContext(bitmapImageRep:bitmap)!
    NSGraphicsContext.current=context
    context.cgContext.scaleBy(x:CGFloat(scale),y:CGFloat(scale))
    NSGradient(starting:NSColor(srgbRed:0.965,green:0.974,blue:0.989,alpha:1),
               ending:NSColor(srgbRed:0.855,green:0.902,blue:0.962,alpha:1))!
        .draw(in:NSRect(x:0,y:0,width:820,height:604),angle:-36)
    // Keep the 510 pt design aligned to Finder's top-left icon grid.
    // With tabs, path and status bars hidden, the extra area stays painted.
    context.cgContext.translateBy(x:0,y:604-510)
    NSColor.white.withAlphaComponent(0.19).setFill()
    NSBezierPath(ovalIn:NSRect(x:-270,y:195,width:615,height:570)).fill()
    NSBezierPath(ovalIn:NSRect(x:480,y:-380,width:675,height:620)).fill()
    let arrow=NSBezierPath()
    arrow.move(to:NSPoint(x:376,y:375));arrow.line(to:NSPoint(x:444,y:375))
    arrow.move(to:NSPoint(x:421,y:398));arrow.line(to:NSPoint(x:444,y:375));arrow.line(to:NSPoint(x:421,y:352))
    arrow.lineWidth=7;arrow.lineCapStyle = .round;arrow.lineJoinStyle = .round
    NSColor(srgbRed:0.36,green:0.45,blue:0.61,alpha:0.85).setStroke()
    arrow.stroke()
    NSColor.black.withAlphaComponent(0.14).setFill()
    NSRect(x:54,y:218,width:712,height:1).fill()
    func line(_ value:String,_ y:CGFloat,_ size:CGFloat,_ muted:Bool=false) {
        let color=NSColor(srgbRed:0.09,green:0.15,blue:0.25,alpha:muted ? 0.78:1)
        (value as NSString).draw(at:NSPoint(x:330,y:y),withAttributes:[.font:NSFont.systemFont(ofSize:size,weight:muted ? .regular:.medium),.foregroundColor:color])
    }
    ("[BETA]" as NSString).draw(at:NSPoint(x:330,y:178),withAttributes:[
        .font:NSFont.systemFont(ofSize:16,weight:.bold),
        .foregroundColor:NSColor(srgbRed:0.76,green:0.06,blue:0.12,alpha:1)])
    line("1.  Drag the app to Applications",138,21)
    line("2.  Read README before first launch",100,21)
    line("Gatekeeper & SDK setup   ·   EN / RU",66,16,true)
    NSGraphicsContext.current=nil
    try bitmap.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent(scale==1 ? "install.png":"install@2x.png"))
}
