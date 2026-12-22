import AppKit
let output = URL(fileURLWithPath:CommandLine.arguments[1])
try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
func rounded(_ box:NSRect,_ radius:CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect:box,xRadius:radius,yRadius:radius)
}
for points in [16,32,128,256,512] {
    for scale in 1...2 {
        let dim=points*scale
        let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:dim,pixelsHigh:dim,
                    bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,
                    colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:rep)!
        NSGraphicsContext.current!.cgContext.scaleBy(x:CGFloat(dim)/1024,y:CGFloat(dim)/1024)
        let paper=rounded(NSRect(x:100,y:100,width:824,height:824),188)
        NSGradient(starting:NSColor(white:0.14,alpha:1),ending:NSColor(white:0.27,alpha:1))!.draw(in:paper,angle:90)
        NSColor(white:0.98,alpha:1).set()
        let frame=rounded(NSRect(x:265,y:409,width:494,height:335),58)
        frame.lineWidth=48
        frame.stroke()
        rounded(NSRect(x:362,y:258,width:300,height:53),26).fill()
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(points)x\(points)" + (scale == 2 ? "@2x" : "") + ".png"
        try rep.representation(using:.png,properties:[:])!.write(to:output.appendingPathComponent(name))
    }
}
