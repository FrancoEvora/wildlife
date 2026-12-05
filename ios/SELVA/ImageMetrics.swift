import Foundation

/// Measurements of the rendered 8-bit image, not of the sensor's RAW exposure.
struct ImageMetrics: Sendable {
    let width: Int
    let height: Int
    let lumaHistogram: [Int]
    let redHistogram: [Int]
    let greenHistogram: [Int]
    let blueHistogram: [Int]
    let meanLuma: Double
    let shadowClippingPercent: Double
    let highlightClippingPercent: Double
    let laplacianVariance: Double
    let centerLaplacianVariance: Double
    let peripheryLaplacianVariance: Double

    static func measureRGBA(_ pixels: [UInt8], width: Int, height: Int) -> ImageMetrics? {
        guard width >= 3, height >= 3, width <= 4096, height <= 4096,
              pixels.count == width * height * 4 else { return nil }
        let count = width * height
        var red = [Int](repeating: 0, count: 256)
        var green = red
        var blue = red
        var histogram = red
        var luma = [Double](repeating: 0, count: count)
        var sum = 0.0
        var shadows = 0
        var highlights = 0
        for pixel in 0..<count {
            let offset = pixel * 4
            let r = Int(pixels[offset])
            let g = Int(pixels[offset + 1])
            let b = Int(pixels[offset + 2])
            red[r] += 1; green[g] += 1; blue[b] += 1
            let value = 0.2126 * Double(r) + 0.7152 * Double(g) + 0.0722 * Double(b)
            luma[pixel] = value
            sum += value
            histogram[min(255, max(0, Int(value.rounded())))] += 1
            if value <= 2 { shadows += 1 }
            if value >= 253 { highlights += 1 }
        }
        func variance(xRange: Range<Int>, yRange: Range<Int>, excludeCenter: Bool = false) -> Double {
            var n = 0.0
            var mean = 0.0
            var squaredDifference = 0.0
            for y in yRange {
                for x in xRange {
                    if excludeCenter && x >= width / 4 && x < width * 3 / 4 && y >= height / 4 && y < height * 3 / 4 { continue }
                    let index = y * width + x
                    let edge = luma[index - 1] + luma[index + 1]
                        + luma[index - width] + luma[index + width] - 4 * luma[index]
                    n += 1
                    let difference = edge - mean
                    mean += difference / n
                    squaredDifference += difference * (edge - mean)
                }
            }
            return n > 0 ? max(0, squaredDifference / n) : 0
        }
        let centerX = max(1, width / 4)..<min(width - 1, max(width / 4 + 1, width * 3 / 4))
        let centerY = max(1, height / 4)..<min(height - 1, max(height / 4 + 1, height * 3 / 4))
        return ImageMetrics(width: width, height: height, lumaHistogram: histogram,
                            redHistogram: red, greenHistogram: green, blueHistogram: blue,
                            meanLuma: sum / Double(count),
                            shadowClippingPercent: Double(shadows) * 100 / Double(count),
                            highlightClippingPercent: Double(highlights) * 100 / Double(count),
                            laplacianVariance: variance(xRange: 1..<(width - 1), yRange: 1..<(height - 1)),
                            centerLaplacianVariance: variance(xRange: centerX, yRange: centerY),
                            peripheryLaplacianVariance: variance(xRange: 1..<(width - 1), yRange: 1..<(height - 1), excludeCenter: true))
    }
}
