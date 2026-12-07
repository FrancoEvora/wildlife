import AppKit
import Foundation
let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let items = try JSONSerialization.jsonObject(with:Data(contentsOf:root.appendingPathComponent("Scripts/artwork.json"))) as! [[String:Any]]
let width = 1100, height = 1900
let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:width,pixelsHigh:height,bitsPerSample:8,samplesPerPixel:3,hasAlpha:false,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:bitmap)
NSColor(calibratedWhite:0.10,alpha:1).setFill(); NSBezierPath(rect:NSRect(x:0,y:0,width:width,height:height)).fill()
for (i,item) in items.enumerated() {
    let name = item["name"] as! String
    let image = NSImage(contentsOf:root.appendingPathComponent("Ritmo/Assets.xcassets/\(name).imageset/reference.png"))!
    let x = (i % 5) * 220, y = height - ((i / 5)+1)*190
    let ratio = min(200/image.size.width,155/image.size.height)
    let w = image.size.width*ratio, h=image.size.height*ratio
    image.draw(in:NSRect(x:Double(x)+110-w/2,y:Double(y)+25,width:w,height:h))
    (name as NSString).draw(at:NSPoint(x:x+8,y:y+5),withAttributes:[.foregroundColor:NSColor.white,.font:NSFont.systemFont(ofSize:12)])
}
NSGraphicsContext.restoreGraphicsState()
try FileManager.default.createDirectory(at:root.appendingPathComponent("build"),withIntermediateDirectories:true)
try bitmap.representation(using:.png,properties:[:])!.write(to:root.appendingPathComponent("build/Ritmo-exercicios.png"))
