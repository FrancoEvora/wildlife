import AppKit
import Foundation
let size = 1024
let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:size,pixelsHigh:size,bitsPerSample:8,samplesPerPixel:3,hasAlpha:false,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:bitmap)
NSColor(calibratedRed:0.055,green:0.072,blue:0.075,alpha:1).setFill()
NSBezierPath(rect:NSRect(x:0,y:0,width:size,height:size)).fill()
NSColor(calibratedRed:0.72,green:0.95,blue:0.32,alpha:1).setStroke()
let wave = NSBezierPath()
wave.lineWidth = 65
wave.lineCapStyle = .round
wave.lineJoinStyle = .round
wave.move(to:NSPoint(x:175,y:440))
wave.line(to:NSPoint(x:330,y:440))
wave.line(to:NSPoint(x:430,y:700))
wave.line(to:NSPoint(x:580,y:310))
wave.line(to:NSPoint(x:680,y:570))
wave.line(to:NSPoint(x:850,y:570))
wave.stroke()
NSGraphicsContext.restoreGraphicsState()
let folder = URL(fileURLWithPath:"Ritmo/Assets.xcassets/AppIcon.appiconset")
try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
try bitmap.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent("AppIcon.png"))
let contents = """
{"images":[{"filename":"AppIcon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}
"""
try contents.write(to:folder.appendingPathComponent("Contents.json"),atomically:true,encoding:.utf8)

let watchFolder = URL(fileURLWithPath:"RitmoWatch/Assets.xcassets/AppIcon.appiconset")
try FileManager.default.createDirectory(at:watchFolder,withIntermediateDirectories:true)
try bitmap.representation(using:.png,properties:[:])!.write(to:watchFolder.appendingPathComponent("AppIcon.png"))
let watchContents = """
{"images":[{"filename":"AppIcon.png","idiom":"universal","platform":"watchos","size":"1024x1024"}],"info":{"author":"xcode","version":1}}
"""
try watchContents.write(to:watchFolder.appendingPathComponent("Contents.json"),atomically:true,encoding:.utf8)
