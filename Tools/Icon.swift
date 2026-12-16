import AppKit
let dir = URL(fileURLWithPath: "build/Cadence.iconset")
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
for base in [16,32,128,256,512] {
    for scale in [1,2] {
        let n = base*scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil,pixelsWide: n,pixelsHigh: n,bitsPerSample: 8,samplesPerPixel: 4,hasAlpha: true,isPlanar: false,colorSpaceName: .deviceRGB,bytesPerRow: 0,bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let transform = NSAffineTransform()
        transform.scale(by: CGFloat(n)/1024)
        transform.concat()
        let square = NSBezierPath(roundedRect: NSRect(x: 98,y: 98,width: 828,height: 828),xRadius: 192,yRadius: 192)
        NSGradient(starting: .black,ending: NSColor(calibratedWhite: 0.21,alpha: 1))!.draw(in: square,angle: 78)
        NSColor.white.withAlphaComponent(0.22).setStroke()
        square.lineWidth = 4
        square.stroke()
        let bars = NSBezierPath()
        for (i,h) in [140,300,492,228,380,188].enumerated() {
            bars.appendRoundedRect(NSRect(x: 222 + i*102,y: 512-h/2,width: 70,height: h),xRadius: 35,yRadius: 35)
        }
        NSGradient(colors: [.systemTeal,.white,.systemIndigo])!.draw(in: bars,angle: -32)
        NSGraphicsContext.restoreGraphicsState()
        let file = "icon_\(base)x\(base)" + (scale == 2 ? "@2x" : "") + ".png"
        try rep.representation(using: .png,properties: [:])!.write(to: dir.appendingPathComponent(file))
    }
}
func chunk(_ name: String, _ bytes: Data) -> Data {
    var size = UInt32(bytes.count+8).bigEndian
    return Data(name.utf8) + withUnsafeBytes(of: &size) { Data($0) } + bytes
}
var contents = Data()
for (kind,file) in [("icp4","16x16"),("icp5","32x32"),("icp6","32x32@2x"),("ic07","128x128"),("ic08","256x256"),("ic09","512x512"),("ic10","512x512@2x")] {
    contents += chunk(kind,try Data(contentsOf: dir.appendingPathComponent("icon_\(file).png")))
}
try chunk("icns",contents).write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
