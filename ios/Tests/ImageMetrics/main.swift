import Foundation

func solid(_ value: UInt8, width: Int = 16, height: Int = 16) -> [UInt8] {
    (0..<(width * height)).flatMap { _ in [value, value, value, 255] }
}
func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else { fatalError(message) }
}
let gray = ImageMetrics.measureRGBA(solid(128), width: 16, height: 16)!
check(gray.laplacianVariance < 0.000001, "Flat gray should contain no edges")
check(gray.centerLaplacianVariance < 0.000001, "Flat center should contain no edges")
check(abs(gray.meanLuma - 128) < 0.000001, "Neutral gray luminance")
check(gray.lumaHistogram.reduce(0, +) == 256, "Histogram should count every pixel")
check(gray.redHistogram[128] == 256, "Neutral red histogram")
check(gray.shadowClippingPercent == 0 && gray.highlightClippingPercent == 0, "Gray should not clip")
let black = ImageMetrics.measureRGBA(solid(0), width: 16, height: 16)!
let white = ImageMetrics.measureRGBA(solid(255), width: 16, height: 16)!
check(black.shadowClippingPercent == 100, "Black should clip shadows")
check(white.highlightClippingPercent == 100, "White should clip highlights")
var checker: [UInt8] = []
for y in 0..<16 {
    for x in 0..<16 {
        let v: UInt8 = (x + y) % 2 == 0 ? 0 : 255
        checker += [v, v, v, 255]
    }
}
let textured = ImageMetrics.measureRGBA(checker, width: 16, height: 16)!
check(textured.laplacianVariance > gray.laplacianVariance, "High frequency contrast should increase edge variance")
check(textured.shadowClippingPercent == 50 && textured.highlightClippingPercent == 50, "Checker clipping proportions")
check(ImageMetrics.measureRGBA([], width: 16, height: 16) == nil, "Truncated buffers should be rejected")
check(ImageMetrics.measureRGBA([0, 0, 0, 255], width: 1, height: 1) == nil, "Small buffers should be rejected")
print("Image metrics: 12 checks passed")

// A textured border and a flat center must be measured independently.
var bordered = [UInt8](repeating: 255, count: 64 * 64 * 4)
for y in 0..<64 {
    for x in 0..<64 {
        let inside = (16..<48).contains(x) && (16..<48).contains(y)
        let value: UInt8 = inside ? 128 : ((x + y).isMultiple(of: 2) ? 255 : 0)
        for channel in 0..<3 { bordered[(y * 64 + x) * 4 + channel] = value }
    }
}
let regional = ImageMetrics.measureRGBA(bordered, width: 64, height: 64)!
precondition(regional.peripheryLaplacianVariance > regional.centerLaplacianVariance * 10)
print("Regional image detail: independent periphery measurement passed")
