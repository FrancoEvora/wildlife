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
    let note: String?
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
    @Published var refineFaces = true
    @Published var steps = 20
    @Published var seedInput = ""
    @Published private(set) var photoInstalled = false
    @Published private(set) var ready: URL?
    @Published private(set) var downloaded: Int64 = 0
    @Published private(set) var artwork: Artwork?
    @Published private(set) var busy = false
    @Published private(set) var saving = false
    @Published private(set) var phase = ""
    @Published private(set) var fraction: Double?
    @Published var message: String?
    @Published private(set) var translationJob: TranslationJob?
    private var pending: (Recipe, UInt32)?
    private var operation: Task<Void, Never>?
    private var ticket: UUID?
    private var package: ModelPackage?

    init(packageOverride: ModelPackage? = nil) {
        do {
            let package = try packageOverride ?? ModelPackage.standard()
            self.package = package
            photoInstalled = package.photoPackage.ready != nil
            ready = package.photoPackage.ready ?? package.ready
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
        if let job = translationJob {
            translationJob = nil
            pending = nil
            finish(job.id)
            return
        }
        phase = "Interrompendo…"
        fraction = nil
        operation?.cancel()
    }

    func install(from file: URL? = nil, photographic: Bool = false) {
        guard !busy, let base = package else { return }
        let package = photographic ? base.photoPackage : base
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
                    self.photoInstalled = photographic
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
        if newVariation, !input.isEmpty { seedInput = String(seed) }
        let selected = recipe
        let fields: [String]
        switch selected {
        case .landscape: fields = []
        case .diffusion(let text, _): fields = [text]
        case .people(let brief, _):
            fields = [brief.appearance, brief.action, brief.setting == .custom ? brief.customSetting : ""]
        }
        var values = [String: String]()
        var missing = [String]()
        for field in fields {
            if let english = PromptLanguage.readyEnglish(field) { values[field] = english }
            else if !missing.contains(field) { missing.append(field) }
        }
        if !missing.isEmpty {
            guard #available(iOS 18, *) else {
                message = "Para esta descrição em português, use a tradução do iOS 18 ou escreva em inglês."
                return
            }
            let id = start("Traduzindo a descrição no iPhone")
            pending = (selected, seed)
            translationJob = .init(id: id, texts: missing)
            return
        }
        render(selected, seed: seed, values: values)
    }

    func completeTranslation(_ id: UUID, values: [String: String]) {
        guard ticket == id, let (original, seed) = pending else { return }
        pending = nil
        translationJob = nil
        render(original, seed: seed, values: values)
    }

    func translationFailed(_ id: UUID) {
        guard ticket == id else { return }
        pending = nil
        translationJob = nil
        finish(id)
        message = "A tradução local não foi concluída. Instale português e inglês no app Traduzir ou escreva a descrição em inglês."
    }

    private func render(_ selectedRecipe: Recipe, seed: UInt32, values: [String: String]) {
        let modelFolder = ready
        let refine = refineFaces && engine != .landscape
        let id = start(engine == .landscape ? "Gerando a paisagem" : "Preparando o modelo")
        operation = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            do {
                let began = Date()
                let image: CGImage
                let title: String
                var usedSeed = seed
                var note: String?
                func english(_ s: String) -> String { values[s] ?? PromptLanguage.readyEnglish(s) ?? s }
                func renderDiffusion(_ prompt: String, steps: Int) throws -> CGImage {
                    guard let folder = modelFolder else { throw StudioError.message("Instale o modelo de geração de imagens.") }
                    let tries = Composition.fullLength(prompt) ? 2 : 1
                    var best: (CGImage, Int, UInt32)?
                    for attempt in 0..<tries {
                        try Task.checkCancellation()
                        let candidateSeed = seed &+ UInt32(attempt)
                        let image = try DiffusionEngine.generate(prompt: prompt, steps: steps, seed: candidateSeed, resources: folder) { step, total in
                            Task { @MainActor in
                                self.update("Composição \(attempt + 1) · passo \(step) de \(total)", Double(step) / Double(total), id)
                            }
                        }
                        if tries == 1 { return image }
                        let framing = FramingCheck.inspect(image)
                        if framing.passed { usedSeed = candidateSeed; return image }
                        if best == nil || framing.score > best!.1 { best = (image, framing.score, candidateSeed) }
                    }
                    guard let best else { throw StudioError.message("Falha na composição.") }
                    usedSeed = best.2
                    note = "O detector não confirmou o corpo inteiro nas duas composições."
                    return best.0
                }
                switch selectedRecipe {
                case .landscape(let scene, let light):
                    image = try LandscapeEngine.generate(scene: scene, light: light, seed: seed)
                    title = scene.title + " · " + light.title
                case .people(var brief, let steps):
                    title = brief.label
                    brief.appearance = english(brief.appearance)
                    brief.action = english(brief.action)
                    if brief.setting == .custom { brief.customSetting = english(brief.customSetting) }
                    image = try renderDiffusion(brief.prompt, steps: steps)
                case .diffusion(let prompt, let steps):
                    image = try renderDiffusion(english(prompt), steps: steps)
                    title = prompt
                }
                try Task.checkCancellation()
                var finalImage = image
                if refine, let folder = modelFolder {
                    var detailNote: String?
                    do {
                        let detail = try FaceDetail.apply(to: image, resources: folder, seed: usedSeed) { label, fraction in
                            Task { @MainActor in self.update(label, fraction, id) }
                        }
                        finalImage = detail.image
                        if detail.count > 0 {
                            detailNote = detail.count == 1 ? "1 rosto refinado." : "\(detail.count) rostos refinados."
                        } else if detail.detected > 0 {
                            detailNote = "O recorte facial não pôde ser alinhado. A imagem original foi preservada."
                        }
                    } catch {
                        try Task.checkCancellation()
                        detailNote = "O refino facial falhou. A imagem original foi preservada."
                    }
                    note = [note, detailNote].compactMap { $0 }.joined(separator: " ")
                    if note?.isEmpty == true { note = nil }
                }
                let result = Artwork(recipe: selectedRecipe, image: finalImage, title: title, seed: usedSeed, note: note, elapsed: Date().timeIntervalSince(began))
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
