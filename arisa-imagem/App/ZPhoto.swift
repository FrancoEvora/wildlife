import CoreGraphics
import Foundation
import Mirage
import os

struct ZPhoto {
    let weights: WeightFiles
    var directory: URL { weights.directory }
    var ready: Bool { weights.ready }
    var downloaded: Int64 { weights.downloaded }
    init(parent: URL) throws {
        weights = try WeightFiles(parent: parent, resource: "ZWeights", repository: "jc-builds/Z-Image-Turbo-iOS", prefix: "ZImage")
    }
    func install(progress: (String, Double?) -> Void) async throws {
        try checkMemory()
        try await weights.install(progress: progress)
    }

    func checkMemory() throws {
        #if !targetEnvironment(simulator)
        guard let model = weights.manifest.files.first else { throw StudioError.message("Catálogo incompleto.") }
        let needed = model.size + 1_073_741_824
        let available = Int64(os_proc_available_memory())
        if available > 0 && available < needed {
            throw StudioError.message(String(format: "O iOS disponibilizou %.1f GB para este app. O Z-Image precisa de cerca de %.1f GB para iniciar. Feche outros apps ou selecione Realistic Vision.", Double(available)/1e9, Double(needed)/1e9))
        }
        #endif
    }

    static func instruction(_ prompt: String) -> String {
        let fullLength = Composition.fullLength(prompt)
        return "A realistic photograph. " + prompt +
            (fullLength ? ". Frame the entire figure, with space above the head and below both feet." : "")
    }

    func render(prompt: String, seed: UInt32, progress: @escaping @Sendable (Int, Int) -> Void) async throws -> CGImage {
        try checkMemory()
        try Task.checkCancellation()
        let files = ModelFiles(diffusionModel: directory.appendingPathComponent("z-image-turbo-Q3_K_M.gguf"),
                               vae: directory.appendingPathComponent("ae.safetensors"),
                               textEncoder: directory.appendingPathComponent("Qwen3-4B-Instruct-2507-Q4_K_M.gguf"))
        Mirage.setProgressCallback { step, total, _ in progress(step, total) }
        defer { Mirage.setProgressCallback(nil) }
        let engine = try Engine(models: files)
        try Task.checkCancellation()
        let fullLength = Composition.fullLength(prompt)
        let image = try await engine.generate(GenerationRequest(prompt: Self.instruction(prompt), width: 512, height: fullLength ? 768 : 512, steps: 9, cfgScale: 1, seed: Int64(seed)))
        try Task.checkCancellation()
        return image
    }
}
