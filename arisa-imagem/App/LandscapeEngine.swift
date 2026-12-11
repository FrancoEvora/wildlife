import CoreML
import UIKit

enum Landscape: Int, CaseIterable, Identifiable {
    case hills, lake, dunes
    var id: Int { rawValue }
    var title: String { ["Serra", "Represa", "Dunas"][rawValue] }
}

enum Daylight: Int, CaseIterable, Identifiable {
    case morning, evening, night
    var id: Int { rawValue }
    var title: String { ["Amanhecer", "Entardecer", "Noite"][rawValue] }
}

// SplitMix64 and the Box–Muller transform make the latent reproducible across launches.
struct StudioRandom {
    private var state: UInt64
    init(seed: UInt32) { state = UInt64(seed) }
    mutating func unit() -> Double {
        state &+= 0x9E3779B97F4A7C15
        var bits = state
        bits = (bits ^ (bits >> 30)) &* 0xBF58476D1CE4E5B9
        bits = (bits ^ (bits >> 27)) &* 0x94D049BB133111EB
        bits ^= bits >> 31
        return (Double(bits >> 11) + 0.5) / 9_007_199_254_740_992
    }
    mutating func gaussian() -> Double {
        let radius = sqrt(-2 * log(unit()))
        return radius * cos(2 * .pi * unit())
    }
}

enum StudioError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self { case .message(let detail): return detail }
    }
}

enum LandscapeEngine {
    static let columns = 40
    static let latentRank = 16

    static func generate(scene: Landscape, light: Daylight, seed: UInt32,
                         bundle: Bundle = .main) throws -> CGImage {
        guard let url = bundle.url(forResource: "Horizonte", withExtension: "mlmodelc") else {
            throw StudioError.message("O modelo Horizonte não foi encontrado na instalação.")
        }
        let config = MLModelConfiguration()
        config.computeUnits = .cpuOnly
        let model = try MLModel(contentsOf: url, configuration: config)
        var random = StudioRandom(seed: seed)
        let features = try MLMultiArray(shape: [NSNumber(value: 3 * (latentRank + 1))], dataType: .float32)
        for i in 0..<features.count { features[i] = 0 }
        let offset = scene.rawValue * (latentRank + 1)
        features[offset] = 1
        for i in 1...latentRank { features[offset + i] = NSNumber(value: random.gaussian()) }
        let input = try MLDictionaryFeatureProvider(dictionary: ["latent": features])
        let prediction = try model.prediction(from: input)
        guard let composition = prediction.featureValue(for: "composition")?.multiArrayValue,
              composition.count == 4 * columns + 3 else {
            throw StudioError.message("O modelo devolveu uma composição inválida.")
        }
        let values = (0..<composition.count).map { CGFloat(composition[$0].doubleValue) }
        return try draw(values: values, scene: scene, light: light, random: &random)
    }

    private struct Palette {
        let sky: [CGColor]
        let disc: CGColor
        let layers: [CGColor]
        let water: CGColor
        init(_ hex: [UInt32]) {
            let colors = hex.map { value in
                UIColor(red: CGFloat((value >> 16) & 255) / 255,
                        green: CGFloat((value >> 8) & 255) / 255,
                        blue: CGFloat(value & 255) / 255, alpha: 1).cgColor
            }
            sky = Array(colors[0...1]); disc = colors[2]
            layers = Array(colors[3...6]); water = colors[7]
        }
    }

    private static func palette(_ light: Daylight, _ scene: Landscape) -> Palette {
        switch (light, scene) {
        case (.night, _):
            return Palette([0x102338, 0x646c80, 0xf3e4be, 0x62677a, 0x49566a, 0x34495a, 0x213a45, 0x314c60])
        case (.morning, .dunes):
            return Palette([0x78afb0, 0xffe7bf, 0xffedc4, 0xe0b492, 0xcd987a, 0xb37c63, 0x986453, 0x87aaa3])
        case (.morning, _):
            return Palette([0x79a9b1, 0xfce3b4, 0xffefc5, 0xa4b3a0, 0x7c9e90, 0x4d8078, 0x325d5c, 0x82a9a4])
        case (.evening, .dunes):
            return Palette([0xa9717b, 0xffc99b, 0xffdec1, 0xdcaa88, 0xcc896f, 0xb66b58, 0x924e48, 0xad7d75])
        case (.evening, _):
            return Palette([0xaf828b, 0xffcf9a, 0xffe3b4, 0xc69e8e, 0xad827c, 0x826c70, 0x565a64, 0x9c9290])
        }
    }

    private static func draw(values: [CGFloat], scene: Landscape, light: Daylight,
                             random: inout StudioRandom) throws -> CGImage {
        let side: CGFloat = 1024
        let extent = CGRect(x: 0, y: 0, width: side, height: side)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw StudioError.message("Memória insuficiente para desenhar a paisagem.")
        }
        context.translateBy(x: 0, y: side)
        context.scaleBy(x: side, y: -side)
        let colors = palette(light, scene)
        let grad = CGGradient(colorsSpace: space, colors: colors.sky as CFArray, locations: [0, 1])!
        context.drawLinearGradient(grad, start: .zero, end: CGPoint(x: 0, y: 0.78),
                                   options: [.drawsAfterEndLocation])
        if light == .night {
            context.setFillColor(UIColor(white: 1, alpha: 0.66).cgColor)
            for _ in 0..<65 {
                let x = random.unit(), y = random.unit() * 0.52, size = random.unit() * 0.0014 + 0.0008
                context.fillEllipse(in: CGRect(x: x, y: y, width: size, height: size))
            }
        }
        let xSun = min(0.88, max(0.12, values[4 * columns]))
        let ySun = min(0.47, max(0.095, values[4 * columns + 1]))
        let radius = min(0.092, max(0.029, values[4 * columns + 2]))
        context.setFillColor(colors.disc)
        context.fillEllipse(in: CGRect(x: xSun - radius, y: ySun - radius, width: radius*2, height: radius*2))

        var previous = [CGFloat](repeating: 0.1, count: columns)
        for layer in 0..<4 {
            let points = (0..<columns).map { i -> CGPoint in
                let y = min(0.96, max(previous[i] + 0.012, values[layer * columns + i]))
                previous[i] = y
                return CGPoint(x: CGFloat(i) / CGFloat(columns - 1), y: y)
            }
            let path = CGMutablePath()
            path.move(to: points[0])
            for i in 1..<columns {
                let p = points[i-1], q = points[i]
                let before = points[max(0, i-2)], after = points[min(columns-1, i+1)]
                path.addCurve(to: q,
                              control1: CGPoint(x: p.x + (q.x-before.x)/6, y: p.y + (q.y-before.y)/6),
                              control2: CGPoint(x: q.x - (after.x-p.x)/6, y: q.y - (after.y-p.y)/6))
            }
            path.addLine(to: CGPoint(x: 1, y: 1)); path.addLine(to: CGPoint(x: 0, y: 1)); path.closeSubpath()
            context.setFillColor(scene == .lake && layer == 3 ? colors.water : colors.layers[layer])
            context.addPath(path); context.fillPath()
            if scene == .lake && layer == 3 {
                context.saveGState(); context.addPath(path); context.clip()
                for _ in 0..<500 {
                    let y = CGFloat(random.unit()) * 0.5 + 0.5
                    let x = CGFloat(random.unit())
                    let nearSun = abs(x - xSun) < (y - 0.38) * 0.23
                    context.setStrokeColor(nearSun ? colors.disc : colors.layers[1])
                    context.setAlpha(nearSun ? 0.42 : 0.28)
                    context.setLineWidth(0.0008)
                    context.move(to: CGPoint(x: x, y: y))
                    context.addLine(to: CGPoint(x: x + CGFloat(random.unit()) * 0.044 + 0.003, y: y))
                    context.strokePath()
                }
                context.restoreGState()
            }
        }
        context.setFillColor(UIColor(white: 1, alpha: 0.12).cgColor)
        for _ in 0..<5000 {
            let x = random.unit(), y = random.unit()
            context.fill(CGRect(x: x, y: y, width: 1 / extent.width, height: 1 / extent.height))
        }
        guard let image = context.makeImage() else { throw StudioError.message("Falha ao finalizar a imagem.") }
        return image
    }
}
