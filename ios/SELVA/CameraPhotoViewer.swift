import SwiftUI
import UIKit
import Combine
import ImageIO
import UniformTypeIdentifiers
import CryptoKit

struct CameraPhotoLocalMatches {
    var records: [CameraTransfer]
    var origin: String?
    var ambiguous: Bool
}

enum CameraPreviewKind: String, Codable, Sendable { case display, thumbnail }

enum CameraPhotoSource: Equatable, Sendable {
    case localOriginal, localJPEG, cachedDisplay, cachedThumbnail, cameraDisplay, cameraThumbnail
    var title: String {
        switch self {
        case .localOriginal: return "Original salvo no iPhone"
        case .localJPEG: return "JPEG de visualização salvo no iPhone"
        case .cachedDisplay: return "Prévia guardada no iPhone"
        case .cachedThumbnail: return "Miniatura guardada no iPhone"
        case .cameraDisplay: return "Prévia recebida da câmera"
        case .cameraThumbnail: return "Miniatura recebida da câmera"
        }
    }
    var isPreview: Bool { self != .localOriginal }
    var isThumbnail: Bool { self == .cachedThumbnail || self == .cameraThumbnail }
}

struct CameraPhotoAsset: @unchecked Sendable {
    let image: UIImage
    let fileURL: URL
    let identity: CameraPhotoIdentity
    var source: CameraPhotoSource
    let sourceWidth: Int
    let sourceHeight: Int
}

enum CameraPhotoImageReader {
    static func read(_ url: URL, identity: CameraPhotoIdentity, source: CameraPhotoSource,
                     maximumBytes: Int = 256 * 1_024 * 1_024) throws -> CameraPhotoAsset {
        try Task.checkCancellation()
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true,
              let size = values.fileSize, size > 0, size <= maximumBytes else {
            throw CameraAPIError.unavailable("O arquivo local está indisponível ou é grande demais para esta visualização.")
        }
        guard let imageSource = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(imageSource) > 0,
              let info = CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [String: Any],
              let width = (info[kCGImagePropertyPixelWidth as String] as? NSNumber)?.intValue,
              let height = (info[kCGImagePropertyPixelHeight as String] as? NSNumber)?.intValue,
              width > 0, height > 0, width <= 32_768, height <= 32_768,
              Double(width) * Double(height) <= 200_000_000 else {
            throw CameraAPIError.unavailable("O iPhone não conseguiu abrir este formato. Para CR3/RAW, obtenha a prévia JPEG da câmera.")
        }
        try Task.checkCancellation()
        guard let image = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 4_096
        ] as CFDictionary) else { throw CameraAPIError.invalidResponse }
        try Task.checkCancellation()
        return CameraPhotoAsset(image: UIImage(cgImage: image), fileURL: url, identity: identity,
                                source: source, sourceWidth: width, sourceHeight: height)
    }
}

private struct CameraPreviewCacheEntry: Codable {
    var id = UUID()
    var identity: CameraPhotoIdentity
    var kind: CameraPreviewKind
    var filename: String
    var byteCount: Int
    var accessedAt: Date
}

/// Only rendered previews live here. Pruning never visits transferred originals,
/// field journals or their attachments.
actor CameraPhotoPreviewCache {
    static let shared = CameraPhotoPreviewCache()
    private let maximumCount = 200
    private let maximumBytes = 150 * 1_024 * 1_024
    private var loaded = false
    private var entries: [CameraPreviewCacheEntry] = []
    private var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Wildlife/CameraPreviewCache", isDirectory: true)
    }
    private var manifest: URL { directory.appendingPathComponent("Index.json") }
    private func filename(_ identity: CameraPhotoIdentity) -> String {
        SHA256.hash(data: Data(identity.cacheKey.utf8)).map { String(format: "%02x", $0) }.joined() + ".jpg"
    }
    private func ensureLoaded() throws {
        guard !loaded else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: manifest), data.count <= 2_000_000,
           let decoded = try? JSONDecoder().decode([CameraPreviewCacheEntry].self, from: data) {
            var keys = Set<String>()
            entries = decoded.compactMap { item in
                guard CameraPhotoIdentity(path: item.identity.path, origin: item.identity.origin) == item.identity,
                      item.filename == filename(item.identity), item.byteCount > 0, item.byteCount <= 40_000_000,
                      keys.insert(item.filename).inserted,
                      let values = try? directory.appendingPathComponent(item.filename).resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey]),
                      values.isRegularFile == true, values.isSymbolicLink != true,
                      let size = values.fileSize, size > 0, size <= 40_000_000 else { return nil }
                var verified = item; verified.byteCount = size
                return verified
            }
        }
        loaded = true
        try pruneAndSave()
    }
    private func pruneAndSave() throws {
        entries.sort { $0.accessedAt > $1.accessedAt }
        var count = 0, bytes = 0
        var retained: [CameraPreviewCacheEntry] = []
        for item in entries {
            if count < maximumCount, bytes + item.byteCount <= maximumBytes {
                retained.append(item); count += 1; bytes += item.byteCount
            } else { try? FileManager.default.removeItem(at: directory.appendingPathComponent(item.filename)) }
        }
        entries = retained
        let known = Set(entries.map(\.filename))
        // Recover space from interrupted cache writes, limited to our SHA256 JPEG names.
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files {
            let name = file.lastPathComponent
            if name.hasSuffix(".pending"), UUID(uuidString: String(name.dropLast(8))) != nil {
                try? FileManager.default.removeItem(at: file)
                continue
            }
            if name.hasSuffix(".jpg"), name.count == 68,
               name.dropLast(4).allSatisfy({ "0123456789abcdef".contains($0) }), !known.contains(name) {
                try? FileManager.default.removeItem(at: file)
            }
        }
        try JSONEncoder().encode(entries).write(to: manifest, options: .atomic)
    }
    func identityCandidates() throws -> [CameraPhotoMatchCandidate] {
        try ensureLoaded()
        return entries.map { CameraPhotoMatchCandidate(id: $0.id, path: $0.identity.path, origin: $0.identity.origin) }
    }
    func lookup(_ reference: CameraPhotoReference) throws -> CameraPhotoAsset? {
        try ensureLoaded()
        let candidates = entries.map { CameraPhotoMatchCandidate(id: $0.id, path: $0.identity.path, origin: $0.identity.origin) }
        switch CameraPhotoMatching.resolve(reference, candidates: candidates) {
        case .ambiguous:
            throw CameraAPIError.unavailable("Há prévias deste caminho associadas a mais de um endereço de câmera. O registro antigo não permite escolher uma delas com segurança.")
        case .invalid: throw CameraAPIError.invalidPath
        case .none: return nil
        case .found(let ids, _):
            guard let index = entries.firstIndex(where: { ids.contains($0.id) }) else { return nil }
            let item = entries[index]
            do {
                let asset = try CameraPhotoImageReader.read(directory.appendingPathComponent(item.filename), identity: item.identity,
                    source: item.kind == .thumbnail ? .cachedThumbnail : .cachedDisplay, maximumBytes: 40_000_000)
                entries[index].accessedAt = Date()
                try? pruneAndSave()
                return asset
            } catch {
                if error is CancellationError { throw error }
                entries.remove(at: index)
                try? FileManager.default.removeItem(at: directory.appendingPathComponent(item.filename))
                try? pruneAndSave()
                return nil
            }
        }
    }
    func saveJPEG(_ temporary: URL, identity: CameraPhotoIdentity, kind: CameraPreviewKind) throws -> CameraPhotoAsset {
        try ensureLoaded()
        let handle = try FileHandle(forReadingFrom: temporary)
        let header = try handle.read(upToCount: 3) ?? Data(); try handle.close()
        guard Array(header) == [0xff, 0xd8, 0xff] else { throw CameraAPIError.invalidResponse }
        let asset = try CameraPhotoImageReader.read(temporary, identity: identity,
            source: kind == .thumbnail ? .cachedThumbnail : .cachedDisplay, maximumBytes: 40_000_000)
        let name = filename(identity)
        let destinationURL = directory.appendingPathComponent(name)
        let staging = directory.appendingPathComponent(UUID().uuidString + ".pending")
        defer { try? FileManager.default.removeItem(at: staging) }
        guard let cgImage = asset.image.cgImage,
              let destination = CGImageDestinationCreateWithURL(staging as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw CameraAPIError.invalidResponse
        }
        CGImageDestinationAddImage(destination, cgImage, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw CameraAPIError.invalidResponse }
        let size = try staging.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size > 0, size <= 40_000_000 else { throw CameraAPIError.invalidResponse }
        if FileManager.default.fileExists(atPath: destinationURL.path) {
            _ = try FileManager.default.replaceItemAt(destinationURL, withItemAt: staging)
        } else { try FileManager.default.moveItem(at: staging, to: destinationURL) }
        entries.removeAll { $0.identity == identity }
        entries.append(CameraPreviewCacheEntry(identity: identity, kind: kind, filename: name, byteCount: size, accessedAt: Date()))
        try pruneAndSave()
        return CameraPhotoAsset(image: asset.image, fileURL: destinationURL, identity: identity,
            source: asset.source, sourceWidth: Int(asset.image.size.width), sourceHeight: Int(asset.image.size.height))
    }
}

@MainActor private final class CameraPhotoViewerModel: ObservableObject {
    @Published private(set) var asset: CameraPhotoAsset?
    @Published private(set) var loading = false
    @Published private(set) var status = "Procurando a foto salva no iPhone…"
    @Published private(set) var resolvedOrigin: String?
    @Published private(set) var localOriginalURL: URL?
    private var worker: Task<Void, Never>?
    private var generation = UUID()

    func loadAvailable(_ reference: CameraPhotoReference) {
        cancel()
        asset = nil; localOriginalURL = nil; resolvedOrigin = reference.canonicalOrigin
        guard reference.isValid else { status = "Este registro não contém um caminho de fotografia válido."; return }
        loading = true; status = "Procurando a foto salva no iPhone…"
        let token = generation
        worker = Task { [weak self] in
            guard let self else { return }
            let library = CameraPhotoLibrary.shared
            if reference.origin == nil {
                do {
                    let cacheIdentities = try await CameraPhotoPreviewCache.shared.identityCandidates()
                    guard self.generation == token, !Task.isCancelled else { return }
                    let localIdentities = library.transfers.filter { library.localURL(for: $0) != nil }
                        .map { CameraPhotoMatchCandidate(id: $0.id, path: $0.path, origin: $0.origin) }
                    switch CameraPhotoMatching.resolve(reference, candidates: localIdentities + cacheIdentities) {
                    case .ambiguous:
                        self.status = "Há arquivos ou prévias deste caminho em mais de um endereço de câmera. Este registro antigo não permite escolher automaticamente a foto correta."
                        self.loading = false; return
                    case .found(_, let origin): self.resolvedOrigin = origin
                    default: break
                    }
                } catch {
                    guard self.generation == token else { return }
                    self.status = "Não foi possível conferir as origens das cópias locais: \(error.localizedDescription)"
                    self.loading = false; return
                }
            }
            let resolvedReference = CameraPhotoReference(path: reference.path, origin: self.resolvedOrigin ?? reference.origin, recordedAt: reference.recordedAt)
            let local = library.localCandidates(for: resolvedReference)
            guard !local.ambiguous else {
                self.status = "Há cópias deste caminho em mais de um endereço de câmera. Este registro antigo não informa qual usar. Nenhuma foto foi escolhida automaticamente."
                self.loading = false; return
            }
            self.resolvedOrigin = local.origin ?? self.resolvedOrigin ?? reference.canonicalOrigin
            self.localOriginalURL = local.records.first(where: { $0.format == .original }).flatMap { library.localURL(for: $0) }
            for record in local.records {
                guard let url = library.localURL(for: record), let identity = CameraPhotoIdentity(path: record.path, origin: record.origin) else { continue }
                let decoded = try? await Task.detached(priority: .utility) {
                    try CameraPhotoImageReader.read(url, identity: identity,
                        source: record.format == .original ? .localOriginal : .localJPEG)
                }.value
                guard self.generation == token, !Task.isCancelled else { return }
                if let decoded { self.asset = decoded; self.status = "Abra o zoom com dois dedos ou dois toques."; self.loading = false; return }
            }
            let lookup = CameraPhotoReference(path: reference.path, origin: self.resolvedOrigin, recordedAt: reference.recordedAt)
            do {
                let cached = try await library.cachedPhoto(for: lookup)
                guard self.generation == token, !Task.isCancelled else { return }
                if let cached {
                    self.asset = cached; self.resolvedOrigin = cached.identity.origin
                    self.status = "Prévia disponível sem conexão com a câmera."
                } else {
                    self.status = local.records.isEmpty
                        ? "Esta foto ainda não tem uma cópia ou prévia disponível no iPhone. Conecte-se à câmera e toque em Carregar prévia da câmera."
                        : "O arquivo local foi encontrado, mas o iPhone não abriu este formato. Conecte-se à câmera para obter uma prévia JPEG."
                }
            } catch { if self.generation == token { self.status = error.localizedDescription } }
            if self.generation == token { self.loading = false }
        }
    }
    func fetchFromCamera(_ reference: CameraPhotoReference, allowLegacy: Bool) {
        cancel(); loading = true; status = "Recebendo JPEG de visualização…"
        let token = generation
        let requested = CameraPhotoReference(path: reference.path,
            origin: resolvedOrigin ?? reference.origin, recordedAt: reference.recordedAt)
        worker = Task { [weak self] in
            do {
                let photo = try await CameraPhotoLibrary.shared.requestPhotoPreview(requested, allowLegacyCurrentCamera: allowLegacy)
                guard let self, self.generation == token, !Task.isCancelled else { return }
                self.asset = photo; self.resolvedOrigin = photo.identity.origin
                self.status = photo.source.isThumbnail ? "A câmera forneceu uma miniatura. O detalhe disponível é limitado." : "Prévia guardada no iPhone para consultar depois."
                self.loading = false
            } catch {
                guard let self, self.generation == token else { return }
                self.loading = false
                if error is CancellationError || (error as? URLError)?.code == .cancelled {
                    self.status = "Prévia interrompida por captura, pausa ou mudança de endereço. Aguarde e tente novamente."
                } else { self.status = error.localizedDescription }
            }
        }
    }
    func referenceForTransfer(_ original: CameraPhotoReference) -> CameraPhotoReference {
        CameraPhotoReference(path: original.path, origin: resolvedOrigin ?? original.origin, recordedAt: original.recordedAt)
    }
    func addressChanged() {
        if loading { cancel(); status = "O endereço selecionado mudou. Confira a origem e tente novamente." }
    }
    func cancel() {
        generation = UUID(); worker?.cancel(); worker = nil
        CameraPhotoLibrary.shared.cancelPhotoPreview(); loading = false
    }
}

struct CameraPhotoViewer: View {
    let reference: CameraPhotoReference
    @StateObject private var model = CameraPhotoViewerModel()
    @ObservedObject private var library = CameraPhotoLibrary.shared
    @Environment(\.dismiss) private var dismiss
    @State private var showAnalysis = false
    @State private var confirmLegacy = false
    @State private var legacyActionIsTransfer = false
    @State private var actionStatus = ""
    @State private var showSpecies = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let asset = model.asset {
                    CameraPhotoZoomView(image: asset.image).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(spacing: 16) {
                        Image(systemName: "photo").font(.system(size: 48)).foregroundStyle(.secondary)
                        Text(model.loading ? "Abrindo fotografia…" : "Foto ainda não disponível no iPhone")
                            .font(.headline).multilineTextAlignment(.center)
                        Text(model.status).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(reference.name).font(.subheadline.monospaced()).textSelection(.enabled)
                        if let time = reference.recordedAt {
                            Text("Registro: " + time.formatted(date: .abbreviated, time: .standard)).font(.caption).foregroundStyle(.secondary)
                        }
                        if let asset = model.asset {
                            Label(asset.source.title, systemImage: "photo.on.rectangle").font(.caption.bold())
                            Text("Imagem: \(asset.sourceWidth) × \(asset.sourceHeight) px · visualização até 4.096 px. Use dois dedos ou dois toques para ampliar.")
                                .font(.caption2).foregroundStyle(.secondary)
                            Text(model.status).font(.caption).foregroundStyle(.secondary)
                            HStack {
                                ShareLink(item: asset.fileURL) { Label(asset.source == .localOriginal ? "Compartilhar original" : "Compartilhar imagem", systemImage: "square.and.arrow.up") }
                                Spacer()
                                Button {
                                    ImageAnalysisStore.shared.analyze(fileURL: asset.fileURL, sourceName: reference.name, isPreview: asset.source.isPreview)
                                    showAnalysis = true
                                } label: { Label("Analisar", systemImage: "chart.bar.xaxis") }
                            }.font(.caption)
                        }
                        if model.loading { ProgressView().frame(maxWidth: .infinity) }
                        if let original = model.localOriginalURL, model.asset?.source != .localOriginal {
                            ShareLink(item: original) { Label("Compartilhar original salvo", systemImage: "square.and.arrow.up") }
                                .font(.caption)
                        }
                        HStack {
                            Button {
                                if model.resolvedOrigin == nil && reference.origin == nil { legacyActionIsTransfer = false; confirmLegacy = true }
                                else { model.fetchFromCamera(reference, allowLegacy: false) }
                            } label: { Label(model.asset == nil ? "Carregar prévia da câmera" : "Atualizar prévia", systemImage: "wifi") }
                                .buttonStyle(.borderedProminent).disabled(model.loading || !reference.isValid)
                            if model.asset == nil {
                                Button("Procurar no iPhone") { model.loadAvailable(reference) }.font(.caption).disabled(model.loading)
                            }
                        }
                        if model.localOriginalURL == nil {
                            Button {
                                if model.resolvedOrigin == nil && reference.origin == nil { legacyActionIsTransfer = true; confirmLegacy = true }
                                else { transfer(allowLegacy: false) }
                            } label: {
                                Label("Baixar ORIGINAL para o iPhone", systemImage: "square.and.arrow.down.fill")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent).disabled(!reference.isValid || model.loading)
                        } else {
                            Label("Original já salvo no iPhone", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        }
                        Text("Mantém RAW/JPEG original e salva uma cópia em Arquivos. Destino atual: " + library.transferDestination.title + ".")
                            .font(.caption2).foregroundStyle(.secondary)
                        Button { showSpecies = true } label: {
                            Label("Registrar espécie desta foto", systemImage: "leaf")
                        }.buttonStyle(.bordered)
                        if !actionStatus.isEmpty { Text(actionStatus).font(.caption).foregroundStyle(.secondary) }
                        if let origin = model.resolvedOrigin ?? reference.canonicalOrigin {
                            Text("Endereço CCAPI: " + origin).font(.caption2.monospaced()).foregroundStyle(.secondary)
                        } else {
                            Text("Registro antigo sem endereço de câmera. A consulta remota exige sua confirmação.")
                                .font(.caption2).foregroundStyle(.orange)
                        }
                        Text("O endereço identifica a conexão, não o número de série da câmera. Confirme a foto se o cartão foi trocado ou a numeração foi reutilizada.")
                            .font(.caption2).foregroundStyle(.secondary)
                    }.padding(16)
                }.frame(maxHeight: 300).background(Color(white: 0.08))
            }
            .background(Color.black).navigationTitle("Fotografia").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Fechar") { dismiss() } } }
            .sheet(isPresented: $showAnalysis) {
                NavigationStack { AnalysisView().toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Fechar") { showAnalysis = false } } } }
            }
            .sheet(isPresented: $showSpecies) {
                NavigationStack { SpeciesEntryForm(photoPath: reference.path, photoOrigin: reference.canonicalOrigin) }
            }
            .confirmationDialog("Consultar a câmera atual?", isPresented: $confirmLegacy, titleVisibility: .visible) {
                Button(legacyActionIsTransfer ? "Transferir do endereço atual" : "Carregar do endereço atual") {
                    if legacyActionIsTransfer { transfer(allowLegacy: true) }
                    else { model.fetchFromCamera(reference, allowLegacy: true) }
                }
                Button("Cancelar", role: .cancel) { }
            } message: {
                Text("Este registro não guardou o endereço CCAPI. O Wildlife consultará o caminho completo no endereço configurado na aba Sessão. Confirme que é a câmera e o cartão corretos.")
            }
            .task(id: reference.id) { model.loadAvailable(reference) }
            .onReceive(CameraSession.shared.$address.removeDuplicates().dropFirst()) { _ in model.addressChanged() }
            .onDisappear { model.cancel() }
        }.preferredColorScheme(.dark).tint(Color(red: 0.85, green: 0.06, blue: 0.08))
    }
    private func transfer(allowLegacy: Bool) {
        _ = library.enqueue(reference: model.referenceForTransfer(reference), allowLegacyCurrentCamera: allowLegacy, original: true)
        actionStatus = library.status
    }
}

private struct CameraPhotoZoomView: UIViewRepresentable {
    let image: UIImage
    func makeUIView(context: Context) -> CameraPhotoZoomScrollView {
        let scroll = CameraPhotoZoomScrollView()
        scroll.delegate = context.coordinator
        return scroll
    }
    func updateUIView(_ uiView: CameraPhotoZoomScrollView, context: Context) { uiView.display(image) }
    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator: NSObject, UIScrollViewDelegate {
        func viewForZooming(in scrollView: UIScrollView) -> UIView? { (scrollView as? CameraPhotoZoomScrollView)?.imageView }
        func scrollViewDidZoom(_ scrollView: UIScrollView) { (scrollView as? CameraPhotoZoomScrollView)?.centerImage() }
    }
}

private final class CameraPhotoZoomScrollView: UIScrollView {
    let imageView = UIImageView()
    private var representedImage: ObjectIdentifier?
    private var previousBounds = CGSize.zero
    private var fitting = false
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black; showsVerticalScrollIndicator = false; showsHorizontalScrollIndicator = false
        bouncesZoom = true; contentInsetAdjustmentBehavior = .never
        imageView.contentMode = .scaleAspectFit
        imageView.accessibilityLabel = "Fotografia. Amplie com dois dedos ou dois toques."
        addSubview(imageView)
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(toggleZoom(_:)))
        doubleTap.numberOfTapsRequired = 2; addGestureRecognizer(doubleTap)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    func display(_ image: UIImage) {
        guard representedImage != ObjectIdentifier(image) else { return }
        representedImage = ObjectIdentifier(image)
        minimumZoomScale = 1; maximumZoomScale = 1; zoomScale = 1
        imageView.image = image; imageView.frame = CGRect(origin: .zero, size: image.size)
        contentSize = image.size; previousBounds = .zero; setNeedsLayout()
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        guard !fitting, bounds.width > 0, bounds.height > 0, let image = imageView.image else { return }
        if previousBounds != bounds.size {
            fitting = true
            let relative = previousBounds == .zero ? 1 : zoomScale / max(minimumZoomScale, 0.001)
            let fit = min(bounds.width / image.size.width, bounds.height / image.size.height)
            minimumZoomScale = fit; maximumZoomScale = fit * 8
            zoomScale = min(maximumZoomScale, max(fit, fit * relative))
            previousBounds = bounds.size; fitting = false
        }
        centerImage()
    }
    func centerImage() {
        contentInset = UIEdgeInsets(top: max(0, (bounds.height - contentSize.height) / 2), left: max(0, (bounds.width - contentSize.width) / 2), bottom: 0, right: 0)
    }
    @objc private func toggleZoom(_ recognizer: UITapGestureRecognizer) {
        if zoomScale > minimumZoomScale * 1.2 { setZoomScale(minimumZoomScale, animated: true); return }
        let scale = min(maximumZoomScale, minimumZoomScale * 3)
        let point = recognizer.location(in: imageView)
        let size = CGSize(width: bounds.width / scale, height: bounds.height / scale)
        zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height), animated: true)
    }
}
