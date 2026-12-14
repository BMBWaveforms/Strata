import AppKit
let dir = URL(fileURLWithPath:".build/AppIcon.iconset")
try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
for size in [16,32,128,256,512] {
    for scale in [1,2] {
        let px = size * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:px,pixelsHigh:px,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:rep)
        let tr = NSAffineTransform()
        tr.scale(by:CGFloat(px)/1024)
        tr.concat()
        let bg = NSBezierPath(roundedRect:NSRect(x:90,y:90,width:844,height:844),xRadius:195,yRadius:195)
        NSGradient(starting:NSColor(srgbRed:0.46,green:0.55,blue:1,alpha:1),ending:NSColor(srgbRed:0.16,green:0.22,blue:0.79,alpha:1))!.draw(in:bg,angle:-78)
        let rear = NSBezierPath(roundedRect:NSRect(x:233,y:385,width:425,height:367),xRadius:64,yRadius:64)
        NSColor.white.withAlphaComponent(0.7).setStroke()
        rear.lineWidth = 53
        rear.stroke()
        let front = NSBezierPath(roundedRect:NSRect(x:354,y:257,width:462,height:397),xRadius:78,yRadius:78)
        NSColor.white.setFill()
        front.fill()
        NSColor(srgbRed:0.25,green:0.32,blue:0.9,alpha:1).setFill()
        for x in [414,477,540] { NSBezierPath(ovalIn:NSRect(x:x,y:560,width:36,height:36)).fill() }
        NSBezierPath(roundedRect:NSRect(x:407,y:310,width:356,height:200),xRadius:36,yRadius:36).fill()
        let filename = "icon_\(size)x\(size)"+(scale==2 ? "@2x":"")+".png"
        try rep.representation(using:.png,properties:[:])!.write(to:dir.appendingPathComponent(filename))
    }
}
