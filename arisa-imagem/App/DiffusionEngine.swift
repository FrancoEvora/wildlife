import CoreGraphics
import CoreML
import Foundation
import StableDiffusion

enum DiffusionEngine {
    static func makePipeline(resources: URL) throws -> StableDiffusionPipeline {
        let ml = MLModelConfiguration()
        #if targetEnvironment(simulator)
        ml.computeUnits = .cpuOnly
        #else
        ml.computeUnits = .cpuAndNeuralEngine
        #endif
        return try StableDiffusionPipeline(resourcesAt: resources, controlNet: [],
                                           configuration: ml, disableSafety: true, reduceMemory: true)
    }

    static func generate(prompt: String, steps: Int, seed: UInt32, resources: URL, photographic: Bool = false, faceInput: CGImage? = nil,
                         onStep: (Int, Int) -> Void) throws -> CGImage {
        let pipeline = try makePipeline(resources: resources)
        defer { pipeline.unloadResources() }
        try Task.checkCancellation()
        try pipeline.loadResources()
        try Task.checkCancellation()
        var options = PipelineConfiguration(prompt: Composition.instruction(prompt, photographic: photographic))
        var negative: [String] = []
        if Composition.fullLength(prompt) {
            negative.append("close-up, torso crop, cut off head, cut off feet, cropped figure, duplicate limbs, extra arms, extra legs, fused hands, distorted anatomy")
        }
        if photographic {
            negative.append("oil painting, brush strokes, canvas, illustration, drawing, digital art, 3D render, wax skin, deformed face, duplicate body, extra limbs, fused fingers, extra fingers")
        }
        options.negativePrompt = negative.joined(separator: ", ")
        options.stepCount = steps
        options.seed = seed
        options.guidanceScale = 7.5
        options.schedulerType = .dpmSolverMultistepScheduler
        if let faceInput {
            options.startingImage = faceInput
            options.strength = 0.58
            options.guidanceScale = 5.5
            options.negativePrompt = "distorted face, fused lips, crossed eyes, asymmetric pupils, blurry eyes, duplicate features, waxy skin, painted face"
        }
        let output = try pipeline.generateImages(configuration: options) { progress in
            onStep(progress.step + 1, progress.stepCount)
            return !Task.isCancelled
        }
        try Task.checkCancellation()
        guard let frame = output.first, let image = frame else {
            throw StudioError.message("O modelo não devolveu uma imagem. Tente outra descrição ou semente.")
        }
        return image
    }
}
