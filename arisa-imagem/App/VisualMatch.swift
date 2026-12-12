import Vision
import CoreML
import StableDiffusion
import Foundation
import CoreGraphics

struct VisualStore {
    let weights: WeightFiles
    var directory: URL { weights.directory }
    init(parent: URL) throws {
        weights = try WeightFiles(parent: parent, resource: "VisualWeights",
                                  repository: "ddtfzco/decluttr-clip-vit-b32-coreml", prefix: "CLIP")
    }
    func compiled(_ name: String) -> URL { directory.appendingPathComponent(name + ".mlmodelc") }
    var ready: Bool {
        ["CLIPImage", "CLIPText"].allSatisfy { FileManager.default.fileExists(atPath: compiled($0).appendingPathComponent("coremldata.bin").path) }
            && ["merges.txt", "vocab.json"].allSatisfy { FileManager.default.fileExists(atPath: directory.appendingPathComponent("clip_tokenizer/" + $0).path) }
    }
    func install(progress: (String, Double?) -> Void) async throws {
        if ready { return }
        try await weights.install(progress: progress)
        for name in ["CLIPImage", "CLIPText"] {
            try Task.checkCancellation()
            progress("Preparando a conferência visual", nil)
            let destination = compiled(name)
            let built = try await MLModel.compileModel(at: directory.appendingPathComponent(name + ".mlpackage"))
            defer { try? FileManager.default.removeItem(at: built) }
            if FileManager.default.fileExists(atPath: destination.path) { _ = try FileManager.default.replaceItemAt(destination, withItemAt: built) }
            else { try FileManager.default.moveItem(at: built, to: destination) }
        }
    }
}

struct VisualMatch {
    struct Result {
        let score: Double
        let mismatch: String?
        let hasAlternatives: Bool
    }
    let store: VisualStore
    let vectors: [[Double]]
    let hasWardrobe: Bool

    // Keep model instances short-lived. The generator and the visual encoders share the same memory budget.
    private static func model(_ url: URL) throws -> MLModel {
        let config = MLModelConfiguration()
        #if targetEnvironment(simulator)
        config.computeUnits = .cpuOnly
        #else
        config.computeUnits = .all
        #endif
        return try MLModel(contentsOf: url, configuration: config)
    }

    private static func embedding(_ model: MLModel, key: String, value: MLFeatureValue) throws -> [Double] {
        let inputs = try MLDictionaryFeatureProvider(dictionary: [key: value])
        let result = try model.prediction(from: inputs)
        guard let output = result.featureValue(for: "embedding")?.multiArrayValue, output.count == 512 else {
            throw StudioError.message("Resposta inesperada do modelo de conferência.")
        }
        let vector = (0..<output.count).map { output[$0].doubleValue }
        let norm = sqrt(vector.reduce(0) { $0 + $1 * $1 })
        guard norm.isFinite && norm > 0 else { throw StudioError.message("Não foi possível comparar esta composição.") }
        return vector.map { $0 / norm }
    }

    init(store: VisualStore, prompt: String) throws {
        self.store = store
        let folder = store.directory.appendingPathComponent("clip_tokenizer")
        let tokenizer = try BPETokenizer(mergesAt: folder.appendingPathComponent("merges.txt"), vocabularyAt: folder.appendingPathComponent("vocab.json"))
        let model = try Self.model(store.compiled("CLIPText"))
        var captions = [prompt]
        // Relative comparisons isolate the requested garment and its color from the rest of the scene.
        let colors = #"black|white|red|green|blue|yellow|gray|grey|beige|pink|purple|brown"#
        let clothes = #"dress|shirt|blouse|coat|suit|jacket|swimsuit|bodysuit"#
        let expression = try NSRegularExpression(pattern: "\\b(" + colors + ") (" + clothes + ")\\b", options: .caseInsensitive)
        let matches = expression.matches(in: prompt, range: NSRange(prompt.startIndex..., in: prompt))
        if matches.count == 1, let match = matches.first,
           let c = Range(match.range(at: 1), in: prompt), let g = Range(match.range(at: 2), in: prompt) {
            let color = prompt[c].lowercased(), garment = prompt[g].lowercased()
            let different = color == "white" ? "black" : "white"
            let items = [color + " " + garment, different + " " + garment, color + (garment == "swimsuit" ? " dress" : " swimsuit"), (garment == "bodysuit" ? "blue dress" : "beige bodysuit")]
            captions += items.map { "a photograph of a person wearing a " + $0 }
        }
        hasWardrobe = captions.count > 1
        vectors = try captions.map { caption in
            let separated = caption.replacingOccurrences(of: #"([^\p{L}\p{N}\s])"#, with: " $1 ", options: .regularExpression)
            let ids = tokenizer.tokenize(input: separated).tokenIDs
            let packed = Array(ids.dropLast().prefix(76)) + [49407]
            let input = try MLMultiArray(shape: [1, 77], dataType: .int32)
            for i in 0..<77 { input[i] = NSNumber(value: i < packed.count ? packed[i] : 0) }
            return try Self.embedding(model, key: "input_ids", value: MLFeatureValue(multiArray: input))
        }
    }

    func compare(_ image: CGImage) throws -> Result {
        let model = try Self.model(store.compiled("CLIPImage"))
        let value = try MLFeatureValue(cgImage: image, pixelsWide: 224, pixelsHigh: 224,
                                       pixelFormatType: kCVPixelFormatType_32BGRA, options: [.cropAndScale: VNImageCropAndScaleOption.scaleFit.rawValue])
        let encoded = try Self.embedding(model, key: "image", value: value)
        let scores = vectors.map { vector in zip(vector, encoded).reduce(0.0) { $0 + $1.0 * $1.1 } }
        guard hasWardrobe, let rival = scores.dropFirst(2).max() else {
            return Result(score: scores[0], mismatch: nil, hasAlternatives: false)
        }
        let margin = scores[1] - rival
        return Result(score: scores[0] + margin, mismatch: margin < 0.005 ? "peça ou cor da roupa" : nil, hasAlternatives: true)
    }
}
