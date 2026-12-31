import AppKit
let path = ".build/Drift.iconset"
try FileManager.default.createDirectory(atPath:path,withIntermediateDirectories:true)
for size in [16,32,128,256,512] {
    for scale in [1,2] {
        let n = size*scale
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:rep)
        let s = CGFloat(n)/100
        NSGraphicsContext.current!.cgContext.scaleBy(x:s,y:s)
        let shape = NSBezierPath(roundedRect:NSRect(x:9,y:9,width:82,height:82),xRadius:19,yRadius:19)
        NSGradient(starting:NSColor(srgbRed:0.06,green:0.1,blue:0.18,alpha:1),ending:NSColor(srgbRed:0.15,green:0.36,blue:0.38,alpha:1))!.draw(in:shape,angle:70)
        for y:CGFloat in [37,50,63] {
            let p = NSBezierPath()
            p.move(to:NSPoint(x:24,y:y-2))
            p.curve(to:NSPoint(x:76,y:y+2),controlPoint1:NSPoint(x:47,y:y+17),controlPoint2:NSPoint(x:53,y:y-17))
            p.lineCapStyle = .round
            p.lineWidth = 6
            NSColor(srgbRed:0.49,green:0.99,blue:0.85,alpha:y/65).setStroke()
            p.stroke()
        }
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:path+"/"+name))
    }
}
let dir = URL(fileURLWithPath:path)
func chunk(_ name: String, _ bytes: Data) -> Data {
    var size = UInt32(bytes.count+8).bigEndian
    return Data(name.utf8) + withUnsafeBytes(of: &size) { Data($0) } + bytes
}
var contents = Data()
for (kind,file) in [("icp4","16x16"),("icp5","32x32"),("icp6","32x32@2x"),("ic07","128x128"),("ic08","256x256"),("ic09","512x512"),("ic10","512x512@2x")] {
    contents += chunk(kind,try Data(contentsOf: dir.appendingPathComponent("icon_\(file).png")))
}
try chunk("icns",contents).write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
