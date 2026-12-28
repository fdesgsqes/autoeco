import AppKit
let path = CommandLine.arguments[1]
for size in [16,32,128,256,512] {
 for scale in [1,2] {
    let n = size*scale
    let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:rep)
    let t = NSAffineTransform()
    t.scale(by:CGFloat(n)/1024)
    t.concat()
    let base = NSBezierPath(roundedRect:NSRect(x:100,y:100,width:824,height:824),xRadius:192,yRadius:192)
    NSGradient(starting:NSColor(srgbRed:0.03,green:0.38,blue:0.27,alpha:1),ending:NSColor(srgbRed:0.25,green:0.89,blue:0.49,alpha:1))!.draw(in:base,angle:68)
    NSColor.white.set()
    let battery = NSBezierPath(roundedRect:NSRect(x:226,y:340,width:524,height:344),xRadius:72,yRadius:72)
    battery.lineWidth = 48
    battery.stroke()
    NSBezierPath(roundedRect:NSRect(x:802,y:446,width:40,height:132),xRadius:20,yRadius:20).fill()
    let leaf = NSBezierPath()
    leaf.move(to:NSPoint(x:365,y:397))
    leaf.curve(to:NSPoint(x:633,y:632),controlPoint1:NSPoint(x:323,y:605),controlPoint2:NSPoint(x:513,y:545))
    leaf.curve(to:NSPoint(x:391,y:397),controlPoint1:NSPoint(x:630,y:446),controlPoint2:NSPoint(x:545,y:367))
    leaf.line(to:NSPoint(x:534,y:528))
    leaf.close()
    leaf.fill()
    try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"\(path)/icon_\(size)x\(size)\(scale==2 ? "@2x" : "").png"))
 }
}
func chunk(_ code:String,_ data:Data)->Data {
    var length = UInt32(data.count+8).bigEndian
    return Data(code.utf8)+Data(bytes:&length,count:4)+data
}
var icons = Data()
for (type,name) in zip(["icp4","ic11","icp5","ic12","ic07","ic13","ic08","ic14","ic09","ic10"],["16x16","16x16@2x","32x32","32x32@2x","128x128","128x128@2x","256x256","256x256@2x","512x512","512x512@2x"]) {
    icons.append(chunk(type,try Data(contentsOf:URL(fileURLWithPath:path+"/icon_"+name+".png"))))
}
try chunk("icns",icons).write(to:URL(fileURLWithPath:CommandLine.arguments[2]))
