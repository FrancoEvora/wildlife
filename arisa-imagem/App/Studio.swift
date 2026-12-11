import Foundation
import ImageIO
import Photos
import SwiftUI
import UniformTypeIdentifiers

enum Engine: String, CaseIterable, Identifiable {
    case people = "Pessoas"
    case free = "Livre"
    case landscape = "Paisagens"
    var id: Self { self }
}

enum Recipe: Equatable {
    case people(PeopleBrief, Int)
    case landscape(Landscape, Daylight)
    case diffusion(String, Int)
}

struct Artwork {
    let recipe: Recipe
    let image: CGImage
    let title: String
    let seed: UInt32
    let elapsed: TimeInterval
    var details: String { "\(image.width) × \(image.height)  ·  Semente \(seed)" }
}

@MainActor
final class Studio: ObservableObject {
    @Published var engine: Engine = .people
    @Published var people = PeopleBrief()
    @Published var scene: Landscape = .lake
    @Published var light: Daylight = .evening
    @Published var prompt = ""
    @Published var steps = 20
    @Published var seedInput = ""
    @Published private(set) var ready: URL?
    @Published private(set) var downloaded: Int64 = 0
    @Published private(set) var artwork: Artwork?
    @Published private(set) var busy = false
    @Published private(set) var saving = false
    @Published private(set) var phase = ""
    @Published private(set) var fraction: Double?
    @Published var message: String?
    private var operation: Task<Void, Never>?
    private var ticket: UUID?
    private var package: ModelPackage?

    init() {
        do {
            let package = try ModelPackage.standard()
            self.package = package
            ready = package.ready
            downloaded = package.downloaded
        } catch { message = error.localizedDescription }
    }

    var canGenerate: Bool {
        guard !busy else { return false }
        switch engine {
        case .people: return ready != nil && people.complete
        case .free: return ready != nil && !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .landscape: return true
        }
    }

    var recipe: Recipe {
        switch engine {
        case .people: return .people(people, steps)
        case .landscape: return .landscape(scene, light)
        case .free: return .diffusion(prompt.trimmingCharacters(in: .whitespacesAndNewlines), steps)
        }
    }

    private func start(_ label: String) -> UUID {
        let id = UUID()
        ticket = id
        busy = true
        phase = label
        fraction = nil
        UIApplication.shared.isIdleTimerDisabled = true
        return id
    }

    private func update(_ label: String, _ amount: Double?, _ id: UUID) {
        guard ticket == id, operation?.isCancelled == false else { return }
        phase = label
        fraction = amount
    }

    private func finish(_ id: UUID, error: Error? = nil) {
        guard ticket == id else { return }
        let cancelled = operation?.isCancelled == true || error is CancellationError
        ticket = nil
        operation = nil
        busy = false
        phase = ""
        fraction = nil
        downloaded = package?.downloaded ?? 0
        UIApplication.shared.isIdleTimerDisabled = false
        if let error, !cancelled { message = error.localizedDescription }
    }

    func cancel() {
        guard busy else { return }
        phase = "Interrompendo…"
        fraction = nil
        operation?.cancel()
    }

    func install(from file: URL? = nil) {
        guard !busy, let package else { return }
        let id = start("Preparando o modelo")
        operation = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            let progress: (String, Double?) -> Void = { label, amount in
                Task { @MainActor in self.update(label, amount, id) }
            }
            do {
                let url: URL
                if let file { url = try await package.importFile(file, progress: progress) }
                else { url = try await package.download(progress: progress) }
                await MainActor.run {
                    self.ready = url
                    self.finish(id)
                }
            } catch { await self.finish(id, error: error) }
        }
    }

    func generate(newVariation: Bool = false) {
        guard canGenerate else { return }
        let input = seedInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let seed: UInt32
        if newVariation || input.isEmpty { seed = .random(in: .min ... .max) }
        else if let parsed = UInt32(input) { seed = parsed }
        else {
            message = "Use uma semente entre 0 e 4294967295, ou deixe o campo vazio."
            return
        }
        let selectedRecipe = recipe, modelFolder = ready
        if newVariation, !input.isEmpty { seedInput = String(seed) }
        let id = start(engine == .landscape ? "Gerando a paisagem" : "Carregando os pesos no iPhone")
        operation = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            do {
                let began = Date()
                let image: CGImage
                let title: String
                func renderDiffusion(_ prompt: String, steps: Int) throws -> CGImage {
                    guard let folder = modelFolder else { throw StudioError.message("Instale o modelo de geração de imagens.") }
                    return try DiffusionEngine.generate(prompt: prompt, steps: steps, seed: seed, resources: folder) { step, total in
                        Task { @MainActor in
                            self.update("Gerando · passo \(step) de \(total)", Double(step) / Double(total), id)
                        }
                    }
                }
                switch selectedRecipe {
                case .landscape(let scene, let light):
                    image = try LandscapeEngine.generate(scene: scene, light: light, seed: seed)
                    title = scene.title + " · " + light.title
                case .people(let brief, let steps):
                    image = try renderDiffusion(brief.prompt, steps: steps)
                    title = brief.label
                case .diffusion(let prompt, let steps):
                    image = try renderDiffusion(prompt, steps: steps)
                    title = prompt
                }
                try Task.checkCancellation()
                let result = Artwork(recipe: selectedRecipe, image: image, title: title, seed: seed, elapsed: Date().timeIntervalSince(began))
                await MainActor.run {
                    guard self.ticket == id, self.operation?.isCancelled == false else {
                        self.finish(id)
                        return
                    }
                    self.artwork = result
                    self.finish(id)
                }
            } catch { await self.finish(id, error: error) }
        }
    }

    func savePhoto() async {
        guard !saving, let work = artwork else { return }
        saving = true
        defer { saving = false }
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            message = "Para salvar, permita adicionar fotos em Ajustes > Apps > Arisa Imagem > Fotos."
            return
        }
        do {
            let data = NSMutableData()
            guard let target = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
                throw StudioError.message("Falha ao preparar o PNG.")
            }
            CGImageDestinationAddImage(target, work.image, nil)
            guard CGImageDestinationFinalize(target) else { throw StudioError.message("Falha ao gravar o PNG.") }
            let imageData = data as Data
            try await PHPhotoLibrary.shared().performChanges {
                let options = PHAssetResourceCreationOptions()
                options.originalFilename = "Arisa-\(work.seed).png"
                PHAssetCreationRequest.forAsset().addResource(with: .photo, data: imageData, options: options)
            }
            message = "Imagem salva em Fotos."
        } catch { message = error.localizedDescription }
    }
}
