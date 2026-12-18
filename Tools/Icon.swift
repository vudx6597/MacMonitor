import AppKit
for n in [16,32,128,256,512] {
    for scale in 1...2 {
        let size = CGFloat(n*scale)
        let image = NSImage(size:NSSize(width:size,height:size))
        image.lockFocus()
        let t = NSAffineTransform()
        t.scale(by:size/1024)
        t.concat()
        let box = NSBezierPath(roundedRect:NSRect(x:88,y:88,width:848,height:848),xRadius:194,yRadius:194)
        NSGradient(starting:NSColor(red:0.03,green:0.12,blue:0.24,alpha:1),ending:NSColor(red:0.02,green:0.42,blue:0.5,alpha:1))!.draw(in:box,angle:65)
        let pulse = NSBezierPath()
        pulse.move(to:NSPoint(x:190,y:500))
        for (x,y) in [(338,500),(420,706),(555,306),(649,554),(704,500),(834,500)] { pulse.line(to:NSPoint(x:x,y:y)) }
        pulse.lineJoinStyle = .round
        pulse.lineCapStyle = .round
        pulse.lineWidth = 66
        NSColor(red:0.42,green:1,blue:0.84,alpha:1).setStroke()
        pulse.stroke()
        image.unlockFocus()
        let data = NSBitmapImageRep(data:image.tiffRepresentation!)!.representation(using:.png,properties:[:])!
        try data.write(to:URL(fileURLWithPath:".build/Monitor.iconset/icon_\(n)x\(n)\(scale == 2 ? "@2x" : "").png"))
    }
}
