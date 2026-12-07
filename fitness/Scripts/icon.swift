import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
let size = 1024
let context = CGContext(data:nil,width:size,height:size,bitsPerComponent:8,bytesPerRow:size*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
context.setFillColor(CGColor(red:0.055,green:0.072,blue:0.075,alpha:1))
context.fill(CGRect(x:0,y:0,width:size,height:size))
context.setStrokeColor(CGColor(red:0.72,green:0.95,blue:0.32,alpha:1))
context.setLineWidth(65); context.setLineCap(.round); context.setLineJoin(.round)
context.move(to:CGPoint(x:175,y:440)); context.addLines(between:[CGPoint(x:330,y:440),CGPoint(x:430,y:700),CGPoint(x:580,y:310),CGPoint(x:680,y:570),CGPoint(x:850,y:570)])
context.strokePath()
let image = context.makeImage()!
func writePNG(_ url:URL) {
    let out = CGImageDestinationCreateWithURL(url as CFURL,UTType.png.identifier as CFString,1,nil)!
    CGImageDestinationAddImage(out,image,nil)
    precondition(CGImageDestinationFinalize(out))
}
for (folderName,platform) in [("Ritmo","ios"),("RitmoWatch","watchos")] {
    let folder = URL(fileURLWithPath:"\(folderName)/Assets.xcassets/AppIcon.appiconset")
    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
    writePNG(folder.appendingPathComponent("AppIcon.png"))
    let contents = """
    {"images":[{"filename":"AppIcon.png","idiom":"universal","platform":"\(platform)","size":"1024x1024"}],"info":{"author":"xcode","version":1}}
    """
    try contents.write(to:folder.appendingPathComponent("Contents.json"),atomically:true,encoding:.utf8)
}
try FileManager.default.createDirectory(at:URL(fileURLWithPath:"build"),withIntermediateDirectories:true)
writePNG(URL(fileURLWithPath:"build/Ritmo-icon.png"))
