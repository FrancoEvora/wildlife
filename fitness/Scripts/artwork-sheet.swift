import Foundation
import CoreGraphics
import CoreText
import ImageIO
import UniformTypeIdentifiers
let root = URL(fileURLWithPath:FileManager.default.currentDirectoryPath)
let items = try JSONSerialization.jsonObject(with:Data(contentsOf:root.appendingPathComponent("Scripts/artwork.json"))) as! [[String:Any]]
let width = 1100, height = ((items.count + 4) / 5) * 190
let context = CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
context.setFillColor(CGColor(gray:0.10,alpha:1)); context.fill(CGRect(x:0,y:0,width:width,height:height))
for (i,item) in items.enumerated() {
    let name = item["name"] as! String
    let source = CGImageSourceCreateWithURL(root.appendingPathComponent("Ritmo/Assets.xcassets/\(name).imageset/reference.png") as CFURL,nil)!
    let image = CGImageSourceCreateImageAtIndex(source,0,nil)!
    let x = (i % 5)*220, y = height-((i/5)+1)*190
    let ratio = min(200.0/Double(image.width),155.0/Double(image.height))
    let w = Double(image.width)*ratio, h=Double(image.height)*ratio
    context.draw(image,in:CGRect(x:Double(x)+110-w/2,y:Double(y)+25,width:w,height:h))
    let text = NSAttributedString(string:name,attributes:[NSAttributedString.Key(kCTFontAttributeName as String):CTFontCreateWithName("Helvetica" as CFString,12,nil),NSAttributedString.Key(kCTForegroundColorAttributeName as String):CGColor(gray:1,alpha:1)])
    context.textPosition = CGPoint(x:x+8,y:y+5); CTLineDraw(CTLineCreateWithAttributedString(text),context)
}
let out = CGImageDestinationCreateWithURL(root.appendingPathComponent("build/Ritmo-exercicios.png") as CFURL,UTType.png.identifier as CFString,1,nil)!
CGImageDestinationAddImage(out,context.makeImage()!,nil); precondition(CGImageDestinationFinalize(out))
