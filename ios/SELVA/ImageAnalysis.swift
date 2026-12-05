import Foundation
import Combine
import UIKit
import Vision
import ImageIO
import CoreImage

struct SubjectCandidate: Identifiable, Sendable {
    let label: String
    let confidence: Double
    var id: String { label }
    var displayName: String {
        let translations = ["bird": "Ave", "birds": "Aves", "animal": "Animal", "wildlife": "Vida selvagem",
                            "flower": "Flor", "flowers": "Flores", "plant": "Planta", "tree": "Árvore",
                            "insect": "Inseto", "butterfly": "Borboleta", "dog": "Cão", "cat": "Gato",
                            "landscape": "Paisagem", "water": "Água", "forest": "Floresta", "person": "Pessoa",
                            "sky": "Céu", "nature": "Natureza", "mammal": "Mamífero", "reptile": "Réptil"]
        return translations[label.lowercased()] ?? label.replacingOccurrences(of: "_", with: " ")
    }
}

struct ImageAnalysisResult: Sendable {
    let id: UUID
    let metadata: PhotoEXIF
    let sourceName: String
    let sourceWidth: Int
    let sourceHeight: Int
    let isPreview: Bool
    let measuredAt: Date
    let metrics: ImageMetrics
    let subjects: [SubjectCandidate]
    let aestheticsScore: Double?
    let isUtilityImage: Bool?
    let notices: [String]
    let exposureMetadata: [String]
}

// UIImage and CGImage are treated as immutable inputs; no worker mutates a shared image.
enum AnalysisInput: @unchecked Sendable {
    case image(UIImage)
    case data(Data)
    case file(URL)
}
struct AnalysisOutput: @unchecked Sendable {
    let preview: UIImage
    let result: ImageAnalysisResult
}

@MainActor final class ImageAnalysisStore: ObservableObject {
    static let shared = ImageAnalysisStore()
    @Published private(set) var sourceName = ""
    @Published private(set) var preview: UIImage?
    @Published private(set) var result: ImageAnalysisResult?
    @Published private(set) var isAnalyzing = false
    @Published private(set) var status = "Escolha uma foto para analisar no iPhone."
    private var worker: Task<AnalysisOutput, Error>?
    private var requestID = UUID()
    private init() {}

    func analyze(image: UIImage, sourceName: String, isPreview: Bool = false) {
        start(.image(image), name: sourceName, isPreview: isPreview)
    }
    func analyze(data: Data, sourceName: String, isPreview: Bool = false) {
        guard data.count <= 100 * 1024 * 1024 else {
            cancel()
            self.sourceName = sourceName
            result = nil
            preview = nil
            status = "Imagem maior que 100 MB. Use a prévia JPEG para análise."
            return
        }
        start(.data(data), name: sourceName, isPreview: isPreview)
    }
    func analyze(fileURL: URL, sourceName: String, isPreview: Bool = false) {
        start(.file(fileURL), name: sourceName, isPreview: isPreview)
    }
    func cancel() {
        requestID = UUID()
        worker?.cancel()
        worker = nil
        isAnalyzing = false
        status = "Análise cancelada."
    }
    private func start(_ input: AnalysisInput, name: String, isPreview: Bool) {
        worker?.cancel()
        let id = UUID()
        requestID = id
        sourceName = name
        result = nil
        preview = nil
        isAnalyzing = true
        status = "Analisando no iPhone…"
        let job = Task.detached(priority: .utility) {
            try ImageAnalysisWorker.run(input, name: name, isPreview: isPreview)
        }
        worker = job
        Task { [weak self] in
            do {
                let output = try await job.value
                guard let self, self.requestID == id else { return }
                self.preview = output.preview
                self.result = output.result
                self.isAnalyzing = false
                self.worker = nil
                self.status = "Análise local concluída"
            } catch {
                guard let self, self.requestID == id else { return }
                self.isAnalyzing = false
                self.worker = nil
                self.status = error is CancellationError ? "Análise cancelada." : error.localizedDescription
            }
        }
    }
}

private enum ImageAnalysisError: LocalizedError {
    case decode, small, pixels, tooLarge
    var errorDescription: String? {
        switch self {
        case .decode: return "Não foi possível abrir a imagem. Para RAW/CR3, utilize a prévia JPEG da câmera ou um JPEG exportado."
        case .small: return "A imagem é pequena demais para analisar detalhes."
        case .pixels: return "Não foi possível medir os pixels desta imagem."
        case .tooLarge: return "Imagem maior que 100 MB. Use a prévia JPEG para análise."
        }
    }
}

enum ImageAnalysisWorker {
    static func run(_ input: AnalysisInput, name: String, isPreview: Bool, classify: Bool = true) throws -> AnalysisOutput {
        try Task.checkCancellation()
        let cgImage: CGImage
        let sourceWidth: Int
        let sourceHeight: Int
        var exposure: [String] = []
        var photoMetadata = PhotoEXIF()
        switch input {
        case .file(let url):
            return try run(.data(readFile(url)), name: name, isPreview: isPreview, classify: classify)
        case .data(let data):
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 2048,
                    kCGImageSourceShouldCacheImmediately: true
                  ] as CFDictionary) else { throw ImageAnalysisError.decode }
            cgImage = image
            let metadata = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any] ?? [:]
            sourceWidth = (metadata[kCGImagePropertyPixelWidth as String] as? NSNumber)?.intValue ?? image.width
            sourceHeight = (metadata[kCGImagePropertyPixelHeight as String] as? NSNumber)?.intValue ?? image.height
            let exif = metadata[kCGImagePropertyExifDictionary as String] as? [String: Any] ?? [:]
            let tiff = metadata[kCGImagePropertyTIFFDictionary as String] as? [String: Any] ?? [:]
            let aux = metadata[kCGImagePropertyExifAuxDictionary as String] as? [String: Any] ?? [:]
            photoMetadata.camera = (tiff[kCGImagePropertyTIFFModel as String] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            photoMetadata.lens = ((exif[kCGImagePropertyExifLensModel as String] ?? aux[kCGImagePropertyExifAuxLensModel as String]) as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            photoMetadata.focalMM = PhotoEXIF.positive((exif[kCGImagePropertyExifFocalLength as String] as? NSNumber)?.doubleValue)
            photoMetadata.aperture = PhotoEXIF.positive((exif[kCGImagePropertyExifFNumber as String] as? NSNumber)?.doubleValue)
            photoMetadata.shutterSeconds = PhotoEXIF.positive((exif[kCGImagePropertyExifExposureTime as String] as? NSNumber)?.doubleValue)
            photoMetadata.iso = PhotoEXIF.positive((exif[kCGImagePropertyExifISOSpeedRatings as String] as? [NSNumber])?.first?.doubleValue)
            let offset = exif["OffsetTimeOriginal"] as? String
            photoMetadata.capturedAt = PhotoEXIF.captureDate(date: exif[kCGImagePropertyExifDateTimeOriginal as String] as? String,
                subsecond: exif[kCGImagePropertyExifSubsecTimeOriginal as String] as? String, offset: offset)
            photoMetadata.captureDateHasOffset = offset != nil
            if let seconds = (exif[kCGImagePropertyExifExposureTime as String] as? NSNumber)?.doubleValue, seconds > 0 {
                exposure.append(exposureTimeText(seconds))
            }
            if let aperture = (exif[kCGImagePropertyExifFNumber as String] as? NSNumber)?.doubleValue {
                exposure.append(String(format: "f/%.1f", aperture))
            }
            if let values = exif[kCGImagePropertyExifISOSpeedRatings as String] as? [NSNumber], let iso = values.first {
                exposure.append("ISO \(iso.intValue)")
            }
        case .image(let image):
            guard let original = image.cgImage ?? image.ciImage.flatMap({ CIContext().createCGImage($0, from: $0.extent) }) else {
                throw ImageAnalysisError.decode
            }
            sourceWidth = original.width
            sourceHeight = original.height
            let oriented = CIImage(cgImage: original).oriented(image.imageOrientation.cgOrientation)
            let scale = min(1, 2048 / max(oriented.extent.width, oriented.extent.height))
            let resized = oriented.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            guard let output = CIContext().createCGImage(resized, from: resized.extent.integral) else { throw ImageAnalysisError.decode }
            cgImage = output
        }
        guard cgImage.width >= 16, cgImage.height >= 16 else { throw ImageAnalysisError.small }
        try Task.checkCancellation()
        let scale = min(1.0, 1024.0 / Double(max(cgImage.width, cgImage.height)))
        let width = max(3, Int((Double(cgImage.width) * scale).rounded()))
        let height = max(3, Int((Double(cgImage.height) * scale).rounded()))
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let rendered = pixels.withUnsafeMutableBytes { memory -> Bool in
            guard let base = memory.baseAddress,
                  let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: base, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
            context.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
            context.interpolationQuality = .high
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
            return true
        }
        guard rendered, let metrics = ImageMetrics.measureRGBA(pixels, width: width, height: height) else { throw ImageAnalysisError.pixels }
        try Task.checkCancellation()
        var subjects: [SubjectCandidate] = []
        var notices: [String] = []
        var aesthetics: Double?
        var utility: Bool?
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
        if classify { do {
            let request = VNClassifyImageRequest()
            request.preferBackgroundProcessing = true
            try handler.perform([request])
            subjects = (request.results ?? []).sorted { $0.confidence > $1.confidence }
                .filter { $0.confidence >= 0.05 }.prefix(5)
                .map { SubjectCandidate(label: $0.identifier, confidence: Double($0.confidence)) }
        } catch { notices.append("Classificação de assunto indisponível: \(error.localizedDescription)") } }
        try Task.checkCancellation()
        if classify { do {
            let request = VNCalculateImageAestheticsScoresRequest()
            request.preferBackgroundProcessing = true
            try handler.perform([request])
            if let score = request.results?.first, score.overallScore.isFinite {
                aesthetics = Double(score.overallScore)
                utility = score.isUtility
            }
        } catch { notices.append("Avaliação visual indisponível neste processamento.") } }
        try Task.checkCancellation()
        if isPreview { notices.append("Medições feitas sobre a prévia da câmera, não sobre os dados RAW do sensor.") }
        if metrics.highlightClippingPercent > 1 { notices.append("Há áreas próximas do branco máximo. Verifique se são reflexos ou detalhes que deseja preservar.") }
        if metrics.shadowClippingPercent > 1 { notices.append("Há áreas próximas do preto mínimo. Sombras profundas podem ser uma escolha da fotografia.") }
        if classify && subjects.isEmpty { notices.append("O classificador não trouxe sugestões com score suficiente nesta imagem.") }
        let result = ImageAnalysisResult(id: UUID(), metadata: photoMetadata, sourceName: name, sourceWidth: sourceWidth, sourceHeight: sourceHeight,
                                         isPreview: isPreview, measuredAt: Date(), metrics: metrics,
                                         subjects: subjects, aestheticsScore: aesthetics,
                                         isUtilityImage: utility, notices: notices, exposureMetadata: exposure)
        return AnalysisOutput(preview: UIImage(cgImage: cgImage), result: result)
    }

    /// Local files are read on the existing detached worker. Bounded chunks allow
    /// cancellation and enforce the limit even when a provider omits the size.
    private static func readFile(_ url: URL) throws -> Data {
        guard url.isFileURL else { throw ImageAnalysisError.decode }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let limit = 100 * 1024 * 1024
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize
        if let size, size > limit { throw ImageAnalysisError.tooLarge }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var data = Data()
        while true {
            try Task.checkCancellation()
            guard let chunk = try handle.read(upToCount: min(1024 * 1024, limit - data.count + 1)), !chunk.isEmpty else { break }
            guard data.count + chunk.count <= limit else { throw ImageAnalysisError.tooLarge }
            data.append(chunk)
        }
        return data
    }
}

private extension UIImage.Orientation {
    var cgOrientation: CGImagePropertyOrientation {
        switch self {
        case .up: return .up
        case .upMirrored: return .upMirrored
        case .down: return .down
        case .downMirrored: return .downMirrored
        case .left: return .left
        case .leftMirrored: return .leftMirrored
        case .right: return .right
        case .rightMirrored: return .rightMirrored
        @unknown default: return .up
        }
    }
}
