import CoreGraphics
import Foundation
import Mirage
import os

struct ZPhoto {
    struct MemoryLimit: LocalizedError, Equatable {
        let available: Int64
        let required: Int64

        var description: String {
            let locale = Locale(identifier: "pt_BR")
            return String(format: "Z-Image requer %.1f GB de memória. O iOS disponibilizou %.1f GB para o app.",
                          locale: locale, Double(required) / 1e9, Double(available) / 1e9)
        }
        var errorDescription: String? { description }
    }

    static func deviceMemory() -> Int64 {
        #if targetEnvironment(simulator)
        // The simulator shares the host's resources. Tests supply a device budget explicitly.
        return .max
        #else
        return Int64(os_proc_available_memory())
        #endif
    }

    private let availableMemory: () -> Int64
    let requiredMemory: Int64
    let weights: WeightFiles
    var directory: URL { weights.directory }
    var ready: Bool { weights.ready }
    var downloaded: Int64 { weights.downloaded }
    init(parent: URL, availableMemory: @escaping () -> Int64 = ZPhoto.deviceMemory) throws {
        self.availableMemory = availableMemory
        weights = try WeightFiles(parent: parent, resource: "ZWeights", repository: "jc-builds/Z-Image-Turbo-iOS", prefix: "ZImage")
        guard let model = weights.manifest.files.first(where: { $0.name == "z-image-turbo-Q3_K_M.gguf" }) else {
            throw StudioError.message("Catálogo do Z-Image incompleto.")
        }
        // Leave 1 GiB for activations and the decoder in addition to the diffusion weights.
        requiredMemory = model.size + 1_073_741_824
    }

    var memoryLimit: MemoryLimit? {
        let available = availableMemory()
        guard available < requiredMemory else { return nil }
        return MemoryLimit(available: available, required: requiredMemory)
    }

    func install(progress: (String, Double?) -> Void) async throws {
        if let memoryLimit { throw memoryLimit }
        try await weights.install(progress: progress)
    }

    static func instruction(_ prompt: String) -> String {
        let fullLength = Composition.fullLength(prompt)
        return "A realistic photograph. " + prompt +
            (fullLength ? ". Frame the entire figure, with space above the head and below both feet." : "")
    }

    func render(prompt: String, seed: UInt32, progress: @escaping @Sendable (Int, Int) -> Void) async throws -> CGImage {
        if let memoryLimit { throw memoryLimit }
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
