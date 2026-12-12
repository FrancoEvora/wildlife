import Foundation
import ImageIO
import Photos
import SwiftUI
import UniformTypeIdentifiers

enum StudioMode: String, CaseIterable, Identifiable {
    case people = "Pessoas"
    case free = "Livre"
    case landscape = "Paisagens"
    var id: Self { self }
}

enum PhotoModel: String, CaseIterable {
    case realistic = "Realistic Vision 5.1"
    case zTurbo = "Z-Image-Turbo"
}

enum FreeStyle: String, CaseIterable {
    case photograph = "Fotografia"
    case asWritten = "Seguir o texto"
}

enum Recipe: Equatable {
    case people(PeopleBrief, Int)
    case landscape(Landscape, Daylight)
    case diffusion(String, Int, FreeStyle)
}

struct Artwork {
    let recipe: Recipe
    let image: CGImage
    let title: String
    let modelName: String
    let generationPrompt: String?
    let seed: UInt32
    let reviewReason: String?
    let note: String?
    let elapsed: TimeInterval
    var details: String { "\(modelName)  ·  \(image.width) × \(image.height)  ·  Semente \(seed)" }
}

@MainActor
final class Studio: ObservableObject {
    @Published var engine: StudioMode = .people
    @Published var people = PeopleBrief()
    @Published var scene: Landscape = .lake
    @Published var light: Daylight = .evening
    @Published var prompt = ""
    @Published private(set) var photoModel = PhotoModel.realistic
    @Published private(set) var zMemoryLimit: ZPhoto.MemoryLimit?
    @Published var refineFaces = true
    @Published var freeStyle = FreeStyle.photograph
    @Published var steps = 30
    @Published var seedInput = ""
    @Published private(set) var photoURL: URL?
    @Published private(set) var baseURL: URL?

    var wantsPhotograph: Bool {
        switch engine {
        case .people: return people.direction != .illustration
        case .free: return freeStyle == .photograph
        case .landscape: return false
        }
    }
    var usesZ: Bool { wantsPhotograph && photoModel == .zTurbo }
    @Published private(set) var zURL: URL?
    @Published private(set) var visualReady = false
    @Published var checkDescription = true
    private var visualStore: VisualStore?
    private var zPackage: ZPhoto?
    var ready: URL? {
        if usesZ { return zURL }
        return wantsPhotograph ? photoURL : (baseURL ?? photoURL)
    }
    var modelName: String {
        if engine == .landscape { return "Horizonte" }
        if usesZ { return PhotoModel.zTurbo.rawValue }
        return wantsPhotograph || (ready != nil && ready == photoURL) ? "Realistic Vision 5.1" : "Stable Diffusion 1.5"
    }
    var downloadPackage: ModelPackage? { wantsPhotograph ? package?.photoPackage : package }
    var downloaded: Int64 { usesZ ? (zPackage?.downloaded ?? 0) : (downloadPackage?.downloaded ?? 0) }
    @Published private(set) var showingPrevious = false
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

    init(packageOverride: ModelPackage? = nil, availableMemory: @escaping () -> Int64 = ZPhoto.deviceMemory) {
        do {
            let package = try packageOverride ?? ModelPackage.standard()
            self.package = package
            photoURL = package.photoPackage.ready
            baseURL = package.ready
            let z = try ZPhoto(parent: package.directory, availableMemory: availableMemory)
            let visual = try VisualStore(parent: package.directory)
            visualStore = visual
            visualReady = visual.ready
            zPackage = z
            zURL = z.ready ? z.directory : nil
        } catch { message = error.localizedDescription }
    }

    func selectPhotoModel(_ requested: PhotoModel) {
        guard !busy else { return }
        if requested == .zTurbo, let limit = zPackage?.memoryLimit {
            useLighterModel(limit)
        } else {
            zMemoryLimit = nil
            photoModel = requested
        }
    }

    private func useLighterModel(_ limit: ZPhoto.MemoryLimit) {
        photoModel = .realistic
        zMemoryLimit = limit
    }

    func refreshMemory() {
        guard !busy, usesZ, let limit = zPackage?.memoryLimit else { return }
        useLighterModel(limit)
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
        case .free: return .diffusion(prompt.trimmingCharacters(in: .whitespacesAndNewlines), steps, freeStyle)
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
        UIApplication.shared.isIdleTimerDisabled = false
        guard let error, !cancelled else { return }
        if let limit = error as? ZPhoto.MemoryLimit {
            useLighterModel(limit)
        } else {
            message = error.localizedDescription
        }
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

    func installVisual() {
        guard !busy, let store = visualStore else { return }
        let id = start("Instalando a conferência visual")
        operation = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            do {
                try await store.install { label, fraction in
                    Task { @MainActor in self.update(label, fraction, id) }
                }
                await MainActor.run {
                    self.visualReady = store.ready
                    self.finish(id)
                }
            } catch { await self.finish(id, error: error) }
        }
    }

    func install(from file: URL? = nil) {
        guard !busy, let package = downloadPackage else { return }
        // If the budget changed after the tap, let the user see the new download size first.
        if usesZ {
            refreshMemory()
            guard usesZ else { return }
        }
        let z = usesZ ? zPackage : nil
        if usesZ && (z == nil || file != nil) { message = "O pacote do Z-Image está indisponível."; return }
        let id = start("Preparando o modelo")
        operation = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            let progress: (String, Double?) -> Void = { label, amount in
                Task { @MainActor in self.update(label, amount, id) }
            }
            do {
                if let z {
                    try await z.install(progress: progress)
                    try Task.checkCancellation()
                    await MainActor.run {
                        self.zURL = z.directory
                        self.finish(id)
                    }
                    return
                }
                let url: URL
                if let file { url = try await package.importFile(file, progress: progress) }
                else { url = try await package.download(progress: progress) }
                await MainActor.run {
                    if package.photographic { self.photoURL = url } else { self.baseURL = url }
                    self.finish(id)
                }
            } catch { await self.finish(id, error: error) }
        }
    }

    func generate(newVariation: Bool = false) {
        refreshMemory()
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
        showingPrevious = artwork != nil
        let selected = recipe
        let fields: [String]
        switch selected {
        case .landscape: fields = []
        case .diffusion(let text, _, _): fields = [text]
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
        let photographic = wantsPhotograph
        let usedModel = modelName
        let advanced = usesZ ? zPackage : nil
        let visual = photographic && checkDescription && visualReady ? visualStore : nil
        let refine = refineFaces && photographic && advanced == nil
        let id = start(engine == .landscape ? "Gerando a paisagem" : "Preparando o modelo")
        operation = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            do {
                let began = Date()
                let image: CGImage
                let title: String
                var usedSeed = seed
                var reviewReason: String?
                var note: String?
                var generationPrompt: String?
                func english(_ s: String) -> String { values[s] ?? PromptLanguage.readyEnglish(s) ?? s }
                func renderDiffusion(_ prompt: String, steps: Int, singlePerson: Bool) async throws -> CGImage {
                    generationPrompt = advanced == nil ? Composition.instruction(prompt, photographic: photographic) : ZPhoto.instruction(prompt)
                    guard let folder = modelFolder else { throw StudioError.message("Instale o modelo de geração.") }
                    let full = Composition.fullLength(prompt)
                    let standing = full && Composition.standing(prompt)
                    let checkAnatomy = photographic && singlePerson
                    let matcher = try visual.map { try VisualMatch(store: $0, prompt: prompt) }
                    let tries = full || checkAnatomy || matcher != nil ? 2 : 1
                    var best: (image: CGImage, issues: Int, rank: Double, seed: UInt32, note: String?)?
                    for attempt in 0..<tries {
                        try Task.checkCancellation()
                        let candidateSeed = seed &+ UInt32(attempt)
                        let onStep: @Sendable (Int, Int) -> Void = { step, total in
                            Task { @MainActor in
                                self.update("Composição \(attempt + 1) de \(tries) · passo \(step) de \(total)", Double(step) / Double(max(1, total)), id)
                            }
                        }
                        let candidate: CGImage
                        if let advanced {
                            candidate = try await advanced.render(prompt: prompt, seed: candidateSeed, progress: onStep)
                        } else {
                            // Release temporary Core ML buffers before comparing or rendering the next candidate.
                            candidate = try autoreleasepool {
                                try DiffusionEngine.generate(prompt: prompt, steps: steps, seed: candidateSeed,
                                    resources: folder, photographic: photographic, onStep: onStep)
                            }
                        }
                        try Task.checkCancellation()
                        if tries == 1 { return candidate }
                        await self.update("Conferindo a imagem", nil, id)
                        let frame = full ? FramingCheck.inspect(candidate) : nil
                        let extra = checkAnatomy ? FramingCheck.extraFeatures(in: candidate) : 0
                        let match = try autoreleasepool { try matcher?.compare(candidate) }
                        var issues = [String]()
                        if frame?.passed == false { issues.append("corpo inteiro") }
                        if standing && frame?.standing != true { issues.append("posição em pé") }
                        if extra > 0 { issues.append("anatomia de uma única pessoa") }
                        if let label = match?.mismatch { issues.append(label) }
                        let warning = issues.isEmpty ? nil : issues.joined(separator: ", ")
                        let rank = Double(frame?.score ?? 3) * 0.05 + (match?.score ?? 0)
                        if best == nil || issues.count < best!.issues || (issues.count == best!.issues && rank > best!.rank) {
                            best = (candidate, issues.count, rank, candidateSeed, warning)
                        }
                        if issues.isEmpty && matcher == nil { break }
                    }
                    guard let best else { throw StudioError.message("Falha na composição.") }
                    usedSeed = best.seed
                    reviewReason = best.note
                    return best.image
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
                    let solo = [.woman, .man, .person].contains(brief.cast) && brief.setting == .studio && !brief.usesCustomText
                    image = try await renderDiffusion(brief.prompt, steps: steps, singlePerson: solo)
                case .diffusion(let prompt, let steps, _):
                    let text = english(prompt)
                    image = try await renderDiffusion(text, steps: steps, singlePerson: Composition.simpleSolo(text))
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
                let result = Artwork(recipe: selectedRecipe, image: finalImage, title: title, modelName: usedModel, generationPrompt: generationPrompt, seed: usedSeed, reviewReason: reviewReason, note: note, elapsed: Date().timeIntervalSince(began))
                await MainActor.run {
                    guard self.ticket == id, self.operation?.isCancelled == false else {
                        self.finish(id)
                        return
                    }
                    self.artwork = result
                    self.showingPrevious = false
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
