import CoreGraphics
import CoreML
import Foundation
import StableDiffusion

enum DiffusionEngine {
    static func generate(prompt: String, steps: Int, seed: UInt32, resources: URL, faceInput: CGImage? = nil,
                         onStep: (Int, Int) -> Void) throws -> CGImage {
        let ml = MLModelConfiguration()
        #if targetEnvironment(simulator)
        ml.computeUnits = .cpuOnly
        #else
        ml.computeUnits = .cpuAndNeuralEngine
        #endif
        let pipeline = try StableDiffusionPipeline(resourcesAt: resources, controlNet: [],
                                                   configuration: ml, reduceMemory: true)
        defer { pipeline.unloadResources() }
        try Task.checkCancellation()
        try pipeline.loadResources()
        try Task.checkCancellation()
        var options = PipelineConfiguration(prompt: Composition.instruction(prompt))
        if Composition.fullLength(prompt) {
            options.negativePrompt = "close-up, torso crop, cut off head, cut off feet, cropped figure, duplicate limbs, extra arms, extra legs, fused hands, distorted anatomy"
        }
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
        guard let frame = output.first else {
            throw StudioError.message("O modelo não devolveu uma imagem. Tente outra descrição ou semente.")
        }
        guard let image = frame else {
            throw StudioError.message("O verificador local do Stable Diffusion sinalizou esta imagem.")
        }
        return image
    }
}
