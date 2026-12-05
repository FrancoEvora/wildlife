import Foundation
import Combine
import UIKit
import Photos
import ImageIO

enum CameraTransferFormat: String, CaseIterable, Identifiable, Codable {
    case original, previewJPEG
    var id: String { rawValue }
    var title: String { self == .original ? "Original (JPEG / RAW)" : "JPEG de visualização" }
}

enum CameraTransferDestination: String, CaseIterable, Identifiable, Codable {
    case files, photos
    var id: String { rawValue }
    var title: String { self == .files ? "Arquivos do Wildlife" : "Fotos do iPhone + cópia local" }
}

struct CameraTransfer: Identifiable, Codable, Sendable {
    var id = UUID()
    var path: String
    var origin: String
    var format: CameraTransferFormat
    var destination: CameraTransferDestination
    var state = "Na fila"
    var detail = ""
    var localName: String?
    var receivedAt = Date()
    var exportedToPhotos = false
    var byteCount: Int64 = 0
    var name: String { (path as NSString).lastPathComponent }
}

@MainActor final class CameraPhotoLibrary: ObservableObject {
    static let shared = CameraPhotoLibrary()
    @Published private(set) var entries: [CameraFile] = []
    @Published private(set) var recent: [CameraFile] = []
    @Published var selection: Set<String> = []
    @Published private(set) var transfers: [CameraTransfer] = []
    @Published private(set) var status = "Consulte o cartão ou inicie uma sessão para ver novas fotos."
    @Published private(set) var folder = ""
    @Published private(set) var page = 1
    @Published private(set) var canLoadMore = false
    @Published private(set) var loading = false
    @Published private(set) var transferring = false
    @Published private(set) var paused = false
    @Published private(set) var previewImage: UIImage?
    @Published private(set) var previewPath: String?
    @Published private(set) var previewIsThumbnail = false
    @Published var automaticTransfer = false {
        didSet { if automaticTransfer { paused = false; startPump() } }
    }
    @Published var transferFormat = CameraTransferFormat.original
    @Published var transferDestination = CameraTransferDestination.files
    @Published var quietSeconds = 3.0
    var onDownloaded: ((URL, String) -> Void)?
    private var client: CameraTransport?
    private var generation = UUID()
    private var browsingGeneration = UUID()
    private var lastCapture = 0.0
    private var seen = Set<String>()
    private var pending: [UUID] = []
    private var pump: Task<Void, Never>?
    private var downloadTask: Task<URL, Error>?
    private var previewTask: Task<URL, Error>?
    private var previewGeneration = UUID()
    private var saveTask: Task<Void, Never>?
    private let historyQueue = DispatchQueue(label: "wildlife.photo-history", qos: .utility)
    private var storageRoots: [String] = []
    private var seenPages = Set<String>()
    private let maximumQueue = 300
    private var storageDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("WildlifePhotos", isDirectory: true)
    }
    private var manifestURL: URL { storageDirectory.appendingPathComponent("Transfers.json") }

    private init() {
        try? FileManager.default.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: manifestURL), let restored = try? JSONDecoder().decode([CameraTransfer].self, from: data) {
            transfers = restored
            for index in transfers.indices where transfers[index].localName == nil {
                transfers[index].state = "Interrompida"
                transfers[index].detail = "O aplicativo foi fechado. Selecione novamente a foto para transferir."
            }
        }
    }
    func configure(base: URL) {
        guard client?.base != base else { return }
        pauseTransfers(); client?.close(); client = CameraTransport(base: base)
        generation = UUID(); browsingGeneration = UUID(); previewGeneration = UUID(); loading = false
        entries = []; recent = []; seen = []; storageRoots = []
        selection = []; folder = ""; previewImage = nil; previewPath = nil; canLoadMore = false
        for id in pending { update(id) { $0.state = "Interrompida"; $0.detail = "O endereço da câmera mudou." } }
        pending = []; paused = false
        status = "Câmera configurada. Consulte o cartão ou aguarde novas fotos."
    }
    func beginSession(base: URL) {
        configure(base: base); seen = []
        noteCaptureActivity(at: ProcessInfo.processInfo.systemUptime)
        paused = false; startPump()
    }
    func noteCaptureActivity(at time: TimeInterval) {
        lastCapture = time
        downloadTask?.cancel()
        previewTask?.cancel()
    }
    var isCapturing: Bool { ProcessInfo.processInfo.systemUptime - lastCapture < max(quietSeconds, 1.0) }
    func receive(paths: [String], baseline: Bool) {
        guard let client else { return }
        var added: [CameraFile] = []
        for raw in paths {
            guard let path = cameraContentPath(raw, base: client.base) else { continue }
            let file = CameraFile(path: path)
            guard file.isPhoto, seen.insert(path).inserted else { continue }
            if !baseline { added.append(file) }
        }
        guard !added.isEmpty else { return }
        var unique = Set<String>()
        recent = Array((Array(added.reversed()) + recent).filter { unique.insert($0.path).inserted }.prefix(1000))
        if automaticTransfer { enqueue(paths: added.map(\.path), automatically: true) }
    }
    func browseRoot() async {
        guard !loading, let client else { return }
        guard !isCapturing else { status = "Aguarde o fim da rajada para consultar o cartão."; return }
        loading = true; let token = generation; let browseID = UUID(); browsingGeneration = browseID
        defer { if browsingGeneration == browseID { loading = false } }
        do {
            let discovery = try await client.json("/ccapi")
            var capabilities = cameraCapabilities(discovery, base: client.base)
            if capabilities.isEmpty, let details = try? await client.json("/ccapi/ver100/topurlfordev") { capabilities = cameraCapabilities(details, base: client.base) }
            guard generation == token, browsingGeneration == browseID else { return }
            var roots: [String] = []
            if let contents = capabilities.first(where: { $0.get && $0.path.hasSuffix("/contents") }) {
                let response = try await client.json(contents.path)
                guard generation == token, browsingGeneration == browseID else { return }
                let paths = response["path"] as? [String] ?? response["url"] as? [String] ?? []
                roots = paths.compactMap { cameraContentPath($0, base: client.base) }
            } else if let storage = capabilities.first(where: { $0.get && $0.path.hasSuffix("/devicestatus/storage") }) {
                let response = try await client.json(storage.path)
                guard generation == token, browsingGeneration == browseID else { return }
                let list = response["storagelist"] as? [[String: Any]] ?? []
                roots = list.compactMap { item in
                    guard let raw = (item["path"] ?? item["url"]) as? String else { return nil }
                    return cameraContentPath(raw, base: client.base)
                }
            } else {
                throw CameraAPIError.unavailable("A câmera não anunciou o acesso aos cartões.")
            }
            storageRoots = Array(Set(roots)).sorted()
            folder = ""; page = 1; canLoadMore = false; selection = []
            entries = storageRoots.map { CameraFile(path: $0) }
            status = entries.isEmpty ? "Nenhum cartão disponível foi informado pela câmera." : "Escolha um cartão e depois uma pasta."
        } catch { if generation == token { status = error.localizedDescription } }
    }
    func browse(path: String, nextPage: Bool = false) async {
        guard !loading, let client, let valid = cameraContentPath(path, base: client.base) else { return }
        guard !isCapturing else { status = "Aguarde o fim da rajada para consultar as fotos."; return }
        loading = true; let token = generation; let browseID = UUID(); browsingGeneration = browseID
        defer { if browsingGeneration == browseID { loading = false } }
        let requestedPage = nextPage ? page + 1 : 1
        do {
            let query = requestedPage > 1 ? [URLQueryItem(name: "page", value: String(requestedPage))] : []
            let response = try await client.json(valid, query: query)
            guard generation == token, browsingGeneration == browseID else { return }
            let found = cameraContentEntries(response, parent: valid, base: client.base)
            let signature = found.map(\.path).joined(separator: "|")
            if nextPage && (found.isEmpty || seenPages.contains(signature)) { canLoadMore = false; status = "Não há outra página disponível nesta pasta."; return }
            if !nextPage { entries = []; seenPages = []; selection = [] }
            seenPages.insert(signature)
            for file in found where !entries.contains(where: { $0.path == file.path }) { entries.append(file) }
            folder = valid; page = requestedPage
            canLoadMore = !found.isEmpty && found.allSatisfy { !$0.isFolder }
            status = "\(entries.count) itens carregados · página \(requestedPage). A lista pode conter outras páginas."
        } catch { if generation == token { status = error.localizedDescription } }
    }
    func browseParent() async {
        guard !folder.isEmpty else { await browseRoot(); return }
        if storageRoots.contains(folder) { await browseRoot() }
        else { await browse(path: (folder as NSString).deletingLastPathComponent) }
    }
    func enqueueSelected() { enqueue(paths: selection.sorted()); selection = [] }
    func enqueueOriginal(paths: [String]) {
        enqueue(paths: paths, automatically: false, preferredFormat: .original)
    }
    func enqueue(paths: [String], automatically: Bool = false,
                 preferredFormat: CameraTransferFormat? = nil) {
        guard let client else { status = CameraAPIError.disconnected.localizedDescription; return }
        let requestedFormat = preferredFormat ?? transferFormat
        var inserted = 0
        var overLimit = 0
        let pendingIDs = Set(pending)
        var queuedPaths = Set(transfers.filter { pendingIDs.contains($0.id) && $0.origin == client.base.absoluteString && $0.format == requestedFormat }.map(\.path))
        for raw in paths {
            guard pending.count < maximumQueue else { overLimit += 1; continue }
            guard let path = cameraContentPath(raw, base: client.base), CameraFile(path: path).isPhoto else { continue }
            guard queuedPaths.insert(path).inserted else { continue }
            let record = CameraTransfer(path: path, origin: client.base.absoluteString, format: requestedFormat, destination: transferDestination)
            transfers.insert(record, at: 0); pending.append(record.id); inserted += 1
        }
        if inserted > 0 { status = "\(inserted) foto(s) na fila. Transferência após \(Int(quietSeconds)) s sem rajadas." }
        if overLimit > 0 { status = "Fila cheia (300 fotos). \(overLimit) foto(s) não entraram; selecione-as no cartão após liberar a fila." }
        if !automatically { paused = false }
        persist(); startPump()
    }
    func pauseTransfers() {
        paused = true; downloadTask?.cancel(); previewTask?.cancel()
        status = "Transferências pausadas. Os originais permanecem no cartão."
    }
    func resumeTransfers() { paused = false; startPump() }
    func cancelQueued() {
        paused = true; downloadTask?.cancel()
        let queued = pending; pending = []
        for id in queued { update(id) { $0.state = "Cancelada"; $0.detail = "Cancelada pelo usuário." } }
        persist(); status = "Fila cancelada. Arquivos já salvos foram mantidos."
    }
    var queuedCount: Int { pending.count }
    var currentOrigin: String? { client?.base.absoluteString }
    func localURL(for record: CameraTransfer) -> URL? {
        guard let name = record.localName, !name.isEmpty, name != ".", name != "..",
              name == (name as NSString).lastPathComponent,
              !name.contains("\\"), !name.unicodeScalars.contains(where: { $0.value < 32 }) else { return nil }
        let url = storageDirectory.appendingPathComponent(name)
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
              values.isRegularFile == true, values.isSymbolicLink != true else { return nil }
        return url
    }

    func localCandidates(for reference: CameraPhotoReference) -> CameraPhotoLocalMatches {
        let available = transfers.filter { localURL(for: $0) != nil }
        let candidates = available.map { CameraPhotoMatchCandidate(id: $0.id, path: $0.path, origin: $0.origin) }
        switch CameraPhotoMatching.resolve(reference, candidates: candidates) {
        case .found(let ids, let origin):
            let allowed = Set(ids)
            let records = available.filter { allowed.contains($0.id) }.sorted { a, b in
                func priority(_ value: CameraTransfer) -> Int {
                    value.format == .original && !CameraFile(path: value.path).isRAW ? 0 : (value.format == .previewJPEG ? 1 : 2)
                }
                let left = priority(a), right = priority(b)
                return left == right ? a.receivedAt > b.receivedAt : left < right
            }
            return CameraPhotoLocalMatches(records: records, origin: origin, ambiguous: false)
        case .ambiguous: return CameraPhotoLocalMatches(records: [], origin: nil, ambiguous: true)
        default: return CameraPhotoLocalMatches(records: [], origin: nil, ambiguous: false)
        }
    }

    func cachedPhoto(for reference: CameraPhotoReference) async throws -> CameraPhotoAsset? {
        try await CameraPhotoPreviewCache.shared.lookup(reference)
    }

    func cancelPhotoPreview() {
        previewGeneration = UUID(); previewTask?.cancel(); previewTask = nil
    }

    /// Only JPEG display/thumbnail requests are used here; an original download is
    /// a separate explicit transfer action, using the user's destination choice.
    func requestPhotoPreview(_ reference: CameraPhotoReference,
                             allowLegacyCurrentCamera: Bool = false) async throws -> CameraPhotoAsset {
        let identity = try previewIdentity(reference, allowLegacyCurrentCamera: allowLegacyCurrentCamera)
        guard let base = URL(string: identity.origin) else { throw CameraAPIError.invalidPath }
        configure(base: base)
        guard let client else { throw CameraAPIError.disconnected }
        guard !isCapturing else { throw CameraAPIError.unavailable("Aguarde o fim da rajada e tente novamente. A prévia cede prioridade ao som do obturador.") }
        guard !transferring else { throw CameraAPIError.unavailable("Há uma transferência em andamento. Aguarde a conclusão ou pause a fila na aba Fotos.") }
        cancelPhotoPreview()
        let token = generation, previewID = UUID(); previewGeneration = previewID
        defer { if previewGeneration == previewID { previewTask = nil } }
        var lastError: Error = CameraAPIError.invalidResponse
        for kind in [CameraPreviewKind.display, .thumbnail] {
            try Task.checkCancellation()
            guard generation == token, previewGeneration == previewID, !isCapturing else { throw CancellationError() }
            do {
                let task = Task { try await client.download(identity.path, query: [URLQueryItem(name: "kind", value: kind.rawValue)]) }
                previewTask = task
                let temporary = try await task.value
                defer { try? FileManager.default.removeItem(at: temporary) }
                guard generation == token, previewGeneration == previewID, !task.isCancelled, !isCapturing,
                      selectedCameraOrigin == identity.origin else { throw CancellationError() }
                let cached = try await CameraPhotoPreviewCache.shared.saveJPEG(temporary, identity: identity, kind: kind)
                guard generation == token, previewGeneration == previewID, !isCapturing,
                      selectedCameraOrigin == identity.origin else { throw CancellationError() }
                var asset = cached
                asset.source = kind == .thumbnail ? .cameraThumbnail : .cameraDisplay
                return asset
            } catch {
                lastError = error
                if error is CancellationError || (error as? URLError)?.code == .cancelled { throw error }
                if (error as? URLError) != nil { break }
            }
        }
        throw lastError
    }

    @discardableResult func enqueue(reference: CameraPhotoReference, allowLegacyCurrentCamera: Bool = false,
                                   original: Bool = false) -> Bool {
        do {
            let identity = try previewIdentity(reference, allowLegacyCurrentCamera: allowLegacyCurrentCamera)
            guard let base = URL(string: identity.origin) else { throw CameraAPIError.invalidPath }
            configure(base: base)
            enqueue(paths: [identity.path], preferredFormat: original ? .original : nil)
            return true
        } catch { status = error.localizedDescription; return false }
    }

    private var selectedCameraOrigin: String? {
        CameraPhotoIdentity.normalizedOrigin(localCameraURL(CameraSession.shared.address)?.absoluteString)
    }
    private func previewIdentity(_ reference: CameraPhotoReference, allowLegacyCurrentCamera: Bool) throws -> CameraPhotoIdentity {
        guard reference.isValid, let path = reference.canonicalPath else { throw CameraAPIError.invalidPath }
        guard let selected = selectedCameraOrigin else { throw CameraAPIError.unavailable("Confira o endereço da câmera na aba Sessão.") }
        if let expected = reference.canonicalOrigin {
            guard selected == expected else {
                throw CameraAPIError.unavailable("Esta foto foi registrada em \(expected). O endereço selecionado na aba Sessão é outro. As cópias locais continuam disponíveis.")
            }
        } else if !allowLegacyCurrentCamera {
            throw CameraAPIError.unavailable("Este registro antigo não informa o endereço da câmera. Confirme a consulta ao endereço atual.")
        }
        guard let identity = CameraPhotoIdentity(path: path, origin: selected) else { throw CameraAPIError.invalidPath }
        return identity
    }
    func loadPreview(path: String) async {
        guard let client, let valid = cameraContentPath(path, base: client.base), CameraFile(path: valid).isPhoto else { return }
        guard !isCapturing else { status = "Aguarde o fim da rajada para abrir a prévia."; return }
        previewTask?.cancel(); previewImage = nil; previewPath = nil
        let token = generation; let previewID = UUID(); previewGeneration = previewID
        var lastError: Error?
        for kind in ["display", "thumbnail"] {
            guard generation == token, previewGeneration == previewID, !isCapturing else { break }
            do {
                let task = Task { try await client.download(valid, query: [URLQueryItem(name: "kind", value: kind)]) }
                previewTask = task
                let temporary = try await task.value
                defer { try? FileManager.default.removeItem(at: temporary) }
                guard generation == token, previewGeneration == previewID, !task.isCancelled else { return }
                let attributes = try FileManager.default.attributesOfItem(atPath: temporary.path)
                guard let size = attributes[.size] as? NSNumber, size.int64Value > 0, size.int64Value < 40_000_000 else { throw CameraAPIError.invalidResponse }
                guard let image = await Task.detached(priority: .utility, operation: { Self.displayImage(at: temporary) }).value else { throw CameraAPIError.invalidResponse }
                guard generation == token, previewGeneration == previewID, !isCapturing else { return }
                previewImage = image; previewPath = valid; previewIsThumbnail = kind == "thumbnail"
                status = kind == "thumbnail" ? "Miniatura recebida. Análises serão limitadas por esta resolução." : "JPEG de visualização recebido da câmera. O original permanece no cartão."
                previewTask = nil; return
            } catch { lastError = error; if error is CancellationError || (error as? URLError)?.code == .cancelled { break } }
        }
        guard previewGeneration == previewID else { return }
        previewTask = nil
        if let lastError { status = "Prévia indisponível: \(lastError.localizedDescription). Você ainda pode transferir o original." }
    }
    func showLocal(_ record: CameraTransfer) async {
        previewGeneration = UUID(); previewTask?.cancel(); previewTask = nil
        let previewID = previewGeneration
        guard let url = localURL(for: record),
              let image = await Task.detached(priority: .utility, operation: { Self.displayImage(at: url) }).value else {
            status = "O iPhone não abriu uma prévia deste original. Compartilhe o arquivo ou obtenha o JPEG de visualização da câmera."; return
        }
        guard previewGeneration == previewID else { return }
        previewImage = image; previewPath = record.path; previewIsThumbnail = false
    }
    private func startPump() {
        guard pump == nil, !paused, !pending.isEmpty else { return }
        pump = Task { [weak self] in
            guard let self else { return }
            await self.runQueue()
            self.pump = nil
            if !self.paused && !self.pending.isEmpty { self.startPump() }
        }
    }
    private func runQueue() async {
        while !paused, !pending.isEmpty, !Task.isCancelled {
            if isCapturing { try? await Task.sleep(nanoseconds: 350_000_000); continue }
            guard let client, let id = pending.first, let record = transfers.first(where: { $0.id == id }) else { pending.removeFirst(); continue }
            guard record.origin == client.base.absoluteString else { pending.removeFirst(); continue }
            let token = generation
            transferring = true; update(id) { $0.state = "Transferindo"; $0.detail = "" }
            do {
                let query = record.format == .previewJPEG ? [URLQueryItem(name: "kind", value: "display")] : []
                let task = Task { try await client.download(record.path, query: query) }
                downloadTask = task
                let temporary = try await task.value
                defer { try? FileManager.default.removeItem(at: temporary) }
                guard generation == token, !paused, !task.isCancelled, pending.contains(id) else { throw CancellationError() }
                let attributes = try FileManager.default.attributesOfItem(atPath: temporary.path)
                guard let size = attributes[.size] as? NSNumber, size.int64Value > 0 else { throw CameraAPIError.invalidResponse }
                let headerFile = try FileHandle(forReadingFrom: temporary)
                let header = try headerFile.read(upToCount: 32) ?? Data(); try headerFile.close()
                guard Self.isImageContainer(header) else { throw CameraAPIError.invalidResponse }
                let fileName: String
                let saved: URL
                let savedByteCount: Int64
                if record.format == .previewJPEG {
                    guard Array(header).starts(with: [0xff, 0xd8, 0xff]) else {
                        throw CameraAPIError.unavailable("A câmera não retornou um JPEG de visualização. Transfira o original.")
                    }
                    fileName = id.uuidString + "-" + ((record.name as NSString).deletingPathExtension) + "-preview.jpg"
                    saved = storageDirectory.appendingPathComponent(fileName); try FileManager.default.moveItem(at: temporary, to: saved)
                    savedByteCount = size.int64Value
                } else {
                    fileName = id.uuidString + "-" + record.name
                    saved = storageDirectory.appendingPathComponent(fileName); try FileManager.default.moveItem(at: temporary, to: saved)
                    savedByteCount = size.int64Value
                }
                update(id) { $0.localName = fileName; $0.byteCount = savedByteCount; $0.state = "Salva no iPhone" }
                onDownloaded?(saved, record.path)
                if record.destination == .photos {
                    do { try await saveToPhotos(saved); update(id) { $0.exportedToPhotos = true; $0.detail = "Adicionada ao Fotos; cópia local preservada." } }
                    catch { update(id) { $0.detail = "Cópia local salva. Fotos não importou: \(error.localizedDescription)" } }
                }
                pending.removeAll { $0 == id }; persist()
                status = "\(record.name) salva no iPhone. \(pending.count) na fila."
            } catch {
                let cancelled = error is CancellationError || (error as? URLError)?.code == .cancelled
                if cancelled && pending.contains(id) {
                    update(id) { $0.state = "Na fila"; $0.detail = "Aguardando uma pausa na captura." }
                } else if pending.contains(id) {
                    update(id) { $0.state = "Falhou"; $0.detail = error.localizedDescription }
                    pending.removeAll { $0 == id }; status = "Falha em \(record.name): \(error.localizedDescription)"; persist()
                }
            }
            downloadTask = nil; transferring = false
        }
    }
    private func saveToPhotos(_ url: URL) async throws {
        var authorization = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if authorization == .notDetermined { authorization = await PHPhotoLibrary.requestAuthorization(for: .addOnly) }
        guard authorization == .authorized || authorization == .limited else { throw CameraAPIError.unavailable("Permissão para adicionar fotos não concedida. A cópia local foi mantida.") }
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            let options = PHAssetResourceCreationOptions(); options.shouldMoveFile = false
            request.addResource(with: .photo, fileURL: url, options: options)
        }
    }
    private func update(_ id: UUID, _ edit: (inout CameraTransfer) -> Void) {
        if let index = transfers.firstIndex(where: { $0.id == id }) { edit(&transfers[index]) }
    }
    private func persist() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 500_000_000) } catch { return }
            guard let self else { return }
            let records = self.transfers; let url = self.manifestURL
            self.historyQueue.async {
                do { let data = try JSONEncoder().encode(records); try data.write(to: url, options: .atomic) }
                catch { Task { @MainActor [weak self] in self?.status = "Não foi possível salvar o histórico: \(error.localizedDescription)" } }
            }
        }
    }

    private nonisolated static func displayImage(at url: URL) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 2048, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }

    private static func isImageContainer(_ data: Data) -> Bool {
        let bytes = Array(data)
        if bytes.starts(with: [0xff, 0xd8, 0xff]) || bytes.starts(with: [0x89, 0x50, 0x4e, 0x47]) { return true }
        if bytes.starts(with: [0x49, 0x49, 0x2a, 0x00]) || bytes.starts(with: [0x4d, 0x4d, 0x00, 0x2a]) { return true }
        return bytes.count >= 8 && Array(bytes[4..<8]) == [0x66, 0x74, 0x79, 0x70]
    }
}
