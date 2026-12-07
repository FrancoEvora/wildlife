import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(Combine)
import Combine
#endif

enum CameraAPIError: LocalizedError {
    case invalidPath, disconnected, invalidResponse, unavailable(String), rejected(Int, String), readback(String)
    var errorDescription: String? {
        switch self {
        case .invalidPath: return "A câmera retornou um endereço inválido."
        case .disconnected: return "Informe o endereço da câmera e atualize os controles."
        case .invalidResponse: return "A resposta da câmera não pôde ser interpretada."
        case .unavailable(let reason): return reason
        case .rejected(let code, let reason): return "Câmera: HTTP \(code). \(reason)"
        case .readback(let name): return "\(name): o valor aplicado não foi confirmado pela câmera. Atualize antes de tentar novamente."
        }
    }
}

/// Paths come from the camera's own discovery, storage or content responses.
/// The same-origin check also covers the full-URL form used by older CCAPI versions.
func cameraRelativePath(_ raw: String, base: URL) -> String? {
    guard raw.count <= 2048, !raw.contains("\\"),
          !raw.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 }),
          let parsed = URLComponents(string: raw), parsed.user == nil, parsed.password == nil,
          parsed.query == nil, parsed.fragment == nil else { return nil }
    if parsed.scheme != nil || parsed.host != nil {
        guard parsed.scheme?.lowercased() == base.scheme?.lowercased(),
              parsed.host?.lowercased() == base.host?.lowercased(),
              (parsed.port ?? 80) == (base.port ?? 80) else { return nil }
    } else if !raw.hasPrefix("/") || raw.hasPrefix("//") { return nil }
    let path = parsed.path
    guard path == "/ccapi" || path.hasPrefix("/ccapi/"),
          !path.contains("\\"), !path.contains("//"),
          !path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }),
          !path.contains("%"),
          !path.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 }) else { return nil }
    return path
}

func cameraURL(_ path: String, base: URL, query: [URLQueryItem] = []) throws -> URL {
    guard let relative = cameraRelativePath(path, base: base),
          var parts = URLComponents(url: base, resolvingAgainstBaseURL: false) else { throw CameraAPIError.invalidPath }
    parts.path = relative
    parts.queryItems = query.isEmpty ? nil : query
    guard let url = parts.url else { throw CameraAPIError.invalidPath }
    return url
}

struct CCAPICapability: Equatable, Sendable {
    var path: String
    var get: Bool
    var put: Bool
    var post: Bool = false
    var delete: Bool = false
}

struct CameraFile: Identifiable, Hashable {
    var path: String
    var id: String { path }
    var name: String { (path as NSString).lastPathComponent }
    var fileExtension: String { (path as NSString).pathExtension.lowercased() }
    var isFolder: Bool { fileExtension.isEmpty }
    var isPhoto: Bool { ["jpg", "jpeg", "cr3", "cr2", "hif", "heif", "heic", "png"].contains(fileExtension) }
    var isRAW: Bool { ["cr3", "cr2"].contains(fileExtension) }
}

func cameraContentPath(_ raw: String, base: URL) -> String? {
    guard let path = cameraRelativePath(raw, base: base) else { return nil }
    let components = path.split(separator: "/")
    guard components.count >= 4, components[0] == "ccapi", components[1].hasPrefix("ver"),
          !components[1].dropFirst(3).isEmpty, components[1].dropFirst(3).allSatisfy(\.isNumber),
          components[2] == "contents" else { return nil }
    return path
}

func cameraContentEntries(_ response: [String: Any], parent: String, base: URL) -> [CameraFile] {
    guard let parent = cameraContentPath(parent, base: base) else { return [] }
    let paths = response["path"] as? [String] ?? response["url"] as? [String] ?? []
    var seen = Set<String>()
    return paths.compactMap { cameraContentPath($0, base: base) }
        .filter { $0.hasPrefix(parent.hasSuffix("/") ? parent : parent + "/") && seen.insert($0).inserted }
        .map { CameraFile(path: $0) }.filter { $0.isFolder || $0.isPhoto }
}

func cameraCapabilities(_ value: Any, base: URL) -> [CCAPICapability] {
    var found: [String: CCAPICapability] = [:]
    var visited = 0
    func walk(_ node: Any, depth: Int) {
        guard depth < 12, visited < 12000 else { return }
        visited += 1
        if let dictionary = node as? [String: Any] {
            if let raw = (dictionary["path"] ?? dictionary["url"]) as? String,
               let path = cameraRelativePath(raw, base: base), path != "/ccapi" {
                let canGet = dictionary["get"] as? Bool ?? false
                let canPut = dictionary["put"] as? Bool ?? false
                let canPost = dictionary["post"] as? Bool ?? false
                let canDelete = dictionary["delete"] as? Bool ?? false
                let old = found[path]
                found[path] = CCAPICapability(path: path, get: canGet || old?.get == true,
                    put: canPut || old?.put == true, post: canPost || old?.post == true,
                    delete: canDelete || old?.delete == true)
            }
            for nested in dictionary.values where nested is [String: Any] || nested is [Any] { walk(nested, depth: depth + 1) }
        } else if let array = node as? [Any] {
            for nested in array { walk(nested, depth: depth + 1) }
        }
    }
    walk(value, depth: 0)
    return found.values.sorted { $0.path.localizedStandardCompare($1.path) == .orderedDescending }
}

struct CameraSetting: Identifiable, Equatable {
    var id: String
    var title: String
    var path: String
    var value: String
    var choices: [String]
    var writable: Bool
    var note: String
}

func cameraSetting(_ response: [String: Any], id: String, title: String, capability: CCAPICapability) -> CameraSetting? {
    guard let value = response["value"] as? String, value.count <= 100 else { return nil }
    let choices = (response["ability"] as? [String] ?? []).filter { !$0.isEmpty && $0.count <= 100 }
    let validChoices = choices.count <= 512 && Set(choices).count == choices.count ? choices : []
    let writable = capability.get && capability.put && !validChoices.isEmpty
    return CameraSetting(id: id, title: title, path: capability.path, value: value, choices: validChoices,
                         writable: writable, note: writable ? "" : "Indisponível para alteração no modo atual da câmera")
}

// Profiles are editable starting points. They do not register Canon C1/C2/C3
// modes, infer the scene, or select values outside the camera's own ability list.
let cameraProfileNames = ["Aves em voo", "Aves pousadas", "Macro", "Paisagem", "Noturna", "Lentes manuais"]

func cameraProfileCandidates(_ name: String) -> [String: String] {
    switch name {
    case "Aves em voo": return ["tv": "1/2000", "iso": "auto", "afoperation": "servo"]
    case "Aves pousadas": return ["tv": "1/800", "iso": "auto"]
    case "Macro": return ["tv": "1/250", "av": "8.0", "iso": "auto"]
    case "Paisagem": return ["av": "8.0", "iso": "100"]
    case "Noturna": return ["shootingmodedial": "m", "tv": "1", "av": "8.0", "iso": "100"]
    case "Lentes manuais": return ["tv": "1/800", "iso": "auto"]
    default: return [:]
    }
}

func cameraProfileSummary(_ name: String) -> String {
    switch name {
    case "Aves em voo": return "1/2000 s · ISO automático · Servo AF"
    case "Aves pousadas": return "1/800 s · ISO automático"
    case "Macro": return "1/250 s · f/8 · ISO automático"
    case "Paisagem": return "f/8 · ISO 100"
    case "Noturna": return "Cena estática com tripé · M · 1 s · f/8 · ISO 100"
    case "Lentes manuais": return "1/800 s · ISO automático · foco e abertura na lente"
    default: return "Escolha os ajustes disponíveis na câmera."
    }
}

func cameraProfileGuidance(_ name: String) -> String {
    switch name {
    case "Aves em voo": return "Sugestão inicial para movimento. Revise a velocidade conforme a ave, a luz e a distância focal; área AF e avanço continuam sob seu controle."
    case "Aves pousadas": return "Sugestão inicial para aves pousadas. Ajuste a velocidade ao movimento, à distância focal e à estabilidade da câmera."
    case "Macro": return "Sugestão inicial para fotografia de perto. Revise abertura, profundidade de campo e velocidade conforme a ampliação e a iluminação."
    case "Paisagem": return "Sugestão inicial para uma cena estática. A velocidade depende da luz e do modo de exposição; avalie a necessidade de tripé."
    case "Noturna": return "Para uma cena estática com tripé, não para animais em movimento ou astrofotografia. O modo M só é preparado se estiver disponível. Se a troca de modo liberar novos ajustes, prepare o perfil novamente depois de aplicar o modo."
    case "Lentes manuais": return "Ponto de partida para uma lente com foco e abertura manuais. O perfil não envia comandos de autofoco ou abertura. Ajuste a velocidade à focal equivalente, ao movimento e à luz."
    default: return "Revise os valores antes de aplicar."
    }
}

struct CameraProfileChange: Identifiable, Equatable {
    var id: String
    var title: String
    var from: String
    var to: String
}

struct CameraLensPreset: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var lens: String
    var created = Date()
    var values: [String: String]
}

/// A saved lens preset never writes directly to the camera. All values are
/// re-resolved against current CCAPI ability tokens before user review.
func stageCameraLensPreset(_ preset: CameraLensPreset, settings: [CameraSetting]) -> CameraProfileStageReport {
    var selected = Dictionary(uniqueKeysWithValues: settings.map { ($0.id, $0.value) })
    var changes: [CameraProfileChange] = []
    var skipped: [String] = []
    for (id, requested) in preset.values.sorted(by: { $0.key < $1.key }) {
        if let setting = settings.first(where: { $0.id == id }),
           let allowed = resolveProfileValue(requested, for: setting) {
            selected[id] = allowed
            if !cameraSettingValuesEquivalent(setting.value, allowed, id: id) {
                changes.append(CameraProfileChange(id: id, title: setting.title,
                                                   from: setting.value, to: allowed))
            }
        } else {
            skipped.append(id + ": o valor gravado não está disponível no modo atual.")
        }
    }
    return CameraProfileStageReport(profile: preset.name, selectedValues: selected,
                                    selected: cameraOrderedChanges(changes), skipped: skipped)
}

struct CameraProfileStageReport: Equatable {
    var profile: String
    var selectedValues: [String: String]
    var selected: [CameraProfileChange]
    var skipped: [String]
}

private let cameraControlDefinitions: [(String, String)] = [
    ("tv", "Velocidade"), ("av", "Abertura"), ("iso", "ISO"), ("exposure", "Compensação de exposição"),
    ("wb", "Balanço de branco"), ("drive", "Modo de avanço"), ("afoperation", "Operação AF"),
    ("afmethod", "Área AF"), ("shootingmodedial", "Modo de exposição"),
    ("colortemperature", "Temperatura de cor"), ("metering", "Fotometria"),
    ("aeb", "Bracketing de exposição"), ("stillimageaspectratio", "Proporção da foto"),
    ("moviequality", "Qualidade de vídeo"), ("picturestyle", "Picture Style"),
    ("colorspace", "Espaço de cor"), ("lvzoom", "Ampliação de Live View"),
    ("soundrecording", "Áudio de vídeo"), ("soundrecording/windfilter", "Redução de vento"),
    ("soundrecording/attenuator", "Atenuador de áudio")
]

private func cameraNumericSetting(_ raw: String, id: String) -> Double? {
    var value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if id == "av", value.hasPrefix("f/") { value.removeFirst(2) }
    if id == "tv" {
        if value.hasSuffix("s") { value.removeLast(); value = value.trimmingCharacters(in: .whitespaces) }
        if value.hasSuffix("\"") || value.hasSuffix("″") { value.removeLast() }
        let fraction = value.split(separator: "/", omittingEmptySubsequences: false)
        if fraction.count == 2, let numerator = Double(fraction[0]), let denominator = Double(fraction[1]),
           numerator.isFinite, denominator.isFinite, numerator > 0, denominator > 0 {
            let seconds = numerator / denominator
            return seconds.isFinite && seconds > 0 ? seconds : nil
        }
    }
    guard let numeric = Double(value), numeric.isFinite, numeric > 0 else { return nil }
    return numeric
}

/// Equivalent spellings only: no nearest-value choice, fuzzy AF matching, or
/// unsupported token is manufactured. The resolver returns the advertised token.
func cameraSettingValuesEquivalent(_ left: String, _ right: String, id: String) -> Bool {
    if left == right { return true }
    let normalizedLeft = left.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let normalizedRight = right.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if ["tv", "av", "iso", "afoperation", "shootingmodedial"].contains(id), normalizedLeft == normalizedRight { return true }
    if ["tv", "av", "iso"].contains(id),
       let a = cameraNumericSetting(left, id: id), let b = cameraNumericSetting(right, id: id) {
        return abs(a - b) <= max(abs(a), abs(b)) * 0.000000001
    }
    return false
}

func resolveProfileValue(_ requested: String, for setting: CameraSetting) -> String? {
    guard setting.writable else { return nil }
    if setting.choices.contains(requested) { return requested }
    return setting.choices.first { cameraSettingValuesEquivalent($0, requested, id: setting.id) }
}

func cameraOrderedChanges(_ changes: [CameraProfileChange]) -> [CameraProfileChange] {
    changes.filter { $0.id == "shootingmodedial" } + changes.filter { $0.id != "shootingmodedial" }
}

func cameraPendingChanges(settings: [CameraSetting], selectedValues: [String: String]) -> [CameraProfileChange] {
    cameraOrderedChanges(settings.compactMap { setting in
        guard setting.writable, let desired = selectedValues[setting.id],
              !cameraSettingValuesEquivalent(setting.value, desired, id: setting.id) else { return nil }
        return CameraProfileChange(id: setting.id, title: setting.title, from: setting.value, to: desired)
    })
}

/// Always starts with actual read values. Unapplied selections from an earlier
/// profile are intentionally absent; already-applied camera values are preserved.
func stageCameraProfile(name: String, settings: [CameraSetting]) -> CameraProfileStageReport {
    var values = Dictionary(uniqueKeysWithValues: settings.map { ($0.id, $0.value) })
    let candidates = cameraProfileCandidates(name)
    var selected: [CameraProfileChange] = []
    var skipped: [String] = []
    for (id, title) in cameraControlDefinitions where candidates[id] != nil {
        guard let requested = candidates[id] else { continue }
        if let setting = settings.first(where: { $0.id == id }), let value = resolveProfileValue(requested, for: setting) {
            values[id] = value
            selected.append(CameraProfileChange(id: id, title: setting.title, from: setting.value, to: value))
        } else {
            skipped.append("\(title): \(requested) não está disponível no modo atual da câmera.")
        }
    }
    if candidates.isEmpty { skipped.append("Este perfil não tem ajustes programados.") }
    return CameraProfileStageReport(profile: name, selectedValues: values, selected: cameraOrderedChanges(selected), skipped: skipped)
}

/// A separate connection for user actions; never consumes the event queue.
final class CameraTransport: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    let base: URL
    private lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 180
        configuration.httpMaximumConnectionsPerHost = 1
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        return URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }()
    init(base: URL) { self.base = base; super.init() }
    func close() { session.invalidateAndCancel() }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
    func json(_ path: String, method: String = "GET", body: [String: Any]? = nil, query: [URLQueryItem] = []) async throws -> [String: Any] {
        var request = URLRequest(url: try cameraURL(path, base: base, query: query))
        request.httpMethod = method
        request.timeoutInterval = 8
        if let body { request.httpBody = try JSONSerialization.data(withJSONObject: body); request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let (data, response) = try await session.data(for: request)
        try Self.validate(response, data: data)
        guard data.count <= 2_000_000 else { throw CameraAPIError.invalidResponse }
        if data.isEmpty { return [:] }
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw CameraAPIError.invalidResponse }
        return object
    }
    func download(_ path: String, query: [URLQueryItem] = []) async throws -> URL {
        let (temporary, response) = try await session.download(from: cameraURL(path, base: base, query: query))
        do { try Self.validate(response, data: nil); return temporary }
        catch { try? FileManager.default.removeItem(at: temporary); throw error }
    }
    /// Reads only an advertised JPEG Live View frame; excludes arbitrary camera URLs.
    /// A temporary file bounds the decoded payload before it is loaded into memory.
    func jpeg(_ path: String) async throws -> Data {
        let (temporary, response) = try await session.download(from: cameraURL(path, base: base))
        defer { try? FileManager.default.removeItem(at: temporary) }
        try Self.validate(response, data: nil)
        let attributes = try FileManager.default.attributesOfItem(atPath: temporary.path)
        guard let bytes = attributes[.size] as? NSNumber, bytes.intValue > 4,
              bytes.intValue <= 8 * 1024 * 1024 else { throw CameraAPIError.invalidResponse }
        let data = try Data(contentsOf: temporary, options: .mappedIfSafe)
        guard data.starts(with: [0xff, 0xd8, 0xff]), data.suffix(2).elementsEqual([0xff, 0xd9]) else {
            throw CameraAPIError.invalidResponse
        }
        return data
    }
    private static func validate(_ response: URLResponse, data: Data?) throws {
        guard let http = response as? HTTPURLResponse else { throw CameraAPIError.invalidResponse }
        guard (200...299).contains(http.statusCode) else {
            var detail = ""
            if let data, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                detail = String(((json["message"] ?? json["error"]) as? String ?? "").prefix(200))
            }
            if http.statusCode == 401 { detail = "A CCAPI exige autenticação. Esta conexão usa a configuração local já usada pelo monitor." }
            if http.statusCode == 503 && detail.isEmpty { detail = "A câmera está ocupada ou o modo atual não permite esta operação." }
            throw CameraAPIError.rejected(http.statusCode, detail)
        }
    }
}

#if canImport(Combine) && !WILDLIFE_CORE_TESTS
@MainActor final class CameraControl: ObservableObject {
    static let shared = CameraControl()
    @Published private(set) var settings: [CameraSetting] = []
    @Published var selectedValues: [String: String] = [:]
    @Published private(set) var busy = false
    @Published private(set) var status = "Atualize para consultar os controles disponíveis na câmera."
    @Published private(set) var results: [String] = []
    @Published private(set) var capabilities: [CCAPICapability] = []
    private var client: CameraTransport?
    private var generation = UUID()
    private let definitions = cameraControlDefinitions
    private struct ControlsSnapshot {
        var capabilities: [CCAPICapability]
        var settings: [CameraSetting]
        var failures: [String]
    }
    func configure(base: URL) {
        guard client?.base != base else { return }
        client?.close(); client = CameraTransport(base: base); generation = UUID()
        settings = []; selectedValues = [:]; capabilities = []; results = []; busy = false
        status = "Atualize para consultar a câmera."
    }
    private func requireCurrent(_ token: UUID) throws {
        guard generation == token, !Task.isCancelled, !CameraSession.shared.active else { throw CancellationError() }
    }
    private func readControls(using client: CameraTransport, token: UUID) async throws -> ControlsSnapshot {
        try requireCurrent(token)
        let discovery = try await client.json("/ccapi")
        try requireCurrent(token)
        var discovered = cameraCapabilities(discovery, base: client.base)
        if discovered.isEmpty, let developerList = try? await client.json("/ccapi/ver100/topurlfordev") {
            discovered = cameraCapabilities(developerList, base: client.base)
        }
        try requireCurrent(token)
        var loaded: [CameraSetting] = []; var failures: [String] = []
        for (id, title) in definitions {
            try requireCurrent(token)
            let unavailable = CameraSetting(id: id, title: title, path: "", value: "", choices: [], writable: false,
                                            note: "Este controle não foi disponibilizado pela câmera.")
            guard let capability = discovered.first(where: { $0.get && $0.path.hasSuffix("/shooting/settings/" + id) }) else {
                loaded.append(unavailable); continue
            }
            do {
                let response = try await client.json(capability.path)
                try requireCurrent(token)
                loaded.append(cameraSetting(response, id: id, title: title, capability: capability)
                    ?? CameraSetting(id: id, title: title, path: capability.path, value: "Estruturado ou não disponível",
                        choices: [], writable: false,
                        note: "Este controle usa dados estruturados que exigem um editor específico."))
            } catch {
                try requireCurrent(token)
                loaded.append(unavailable); failures.append("\(title): \(error.localizedDescription)")
            }
        }
        try requireCurrent(token)
        return ControlsSnapshot(capabilities: discovered, settings: loaded, failures: failures)
    }
    func refresh() async {
        guard !busy else { return }
        guard let client else { status = CameraAPIError.disconnected.localizedDescription; return }
        guard !CameraSession.shared.active else { status = "Pause o monitoramento antes de consultar ou alterar os controles."; return }
        busy = true; let token = generation
        defer { if generation == token { busy = false } }
        do {
            let snapshot = try await readControls(using: client, token: token)
            try requireCurrent(token)
            capabilities = snapshot.capabilities; settings = snapshot.settings
            selectedValues = Dictionary(uniqueKeysWithValues: settings.map { ($0.id, $0.value) }); results = snapshot.failures
            status = settings.allSatisfy { $0.path.isEmpty } ? "A câmera não anunciou controles utilizáveis. Confira a conexão e o modo de fotografia." : "\(settings.filter { $0.writable }.count) controles editáveis consultados na câmera."
        } catch { if generation == token { status = error.localizedDescription } }
    }
    var pendingChanges: [CameraProfileChange] { cameraPendingChanges(settings: settings, selectedValues: selectedValues) }
    var pendingCount: Int { pendingChanges.count }
    @discardableResult func stageProfile(name: String) -> CameraProfileStageReport {
        guard !busy, !CameraSession.shared.active else {
            let message = "Pause a sessão e aguarde a consulta antes de preparar um perfil."
            status = message
            return CameraProfileStageReport(profile: name, selectedValues: selectedValues, selected: [], skipped: [message])
        }
        let report = stageCameraProfile(name: name, settings: settings)
        selectedValues = report.selectedValues
        results = report.selected.map {
            "\($0.title): \($0.to)" + (cameraSettingValuesEquivalent($0.from, $0.to, id: $0.id) ? " · já está na câmera" : " · preparado")
        } + report.skipped
        if report.selected.isEmpty { status = "Nenhum valor do perfil está disponível. Consulte a câmera e revise o modo de exposição." }
        else if pendingCount == 0 { status = "Os valores disponíveis do perfil já estão na câmera. Revise os itens indisponíveis, se houver." }
        else { status = "Perfil preparado. Revise as \(pendingCount) alterações antes de aplicar na câmera." }
        return report
    }
    @discardableResult func stageLensPreset(_ preset: CameraLensPreset) -> CameraProfileStageReport {
        guard !busy, !CameraSession.shared.active, !settings.isEmpty else {
            let message = "Consulte os controles da câmera antes de carregar um preset de lente."
            status = message
            return CameraProfileStageReport(profile: preset.name, selectedValues: selectedValues,
                                            selected: [], skipped: [message])
        }
        let draft = stageCameraLensPreset(preset, settings: settings)
        selectedValues = draft.selectedValues
        results = draft.skipped
        status = draft.selected.isEmpty ? "Nenhum ajuste pendente para este preset." :
            "\(draft.selected.count) ajustes preparados para conferência. Nada foi enviado à Canon."
        return draft
    }

    /// Selects only exact/semantically equivalent tokens announced by CCAPI.
    /// Leaves applying all changes to the existing reviewed, read-back-verified flow.
    func stageMeterExposure(_ proposal: MeterExposureSuggestion) {
        guard !busy, !CameraSession.shared.active, !settings.isEmpty else {
            status = "Pause a sessão e toque em Consultar câmera antes de preparar a exposição."
            return
        }
        let requests = [("tv", proposal.shutterToken), ("av", proposal.apertureToken), ("iso", proposal.isoToken)]
        selectedValues = Dictionary(uniqueKeysWithValues: settings.map { ($0.id, $0.value) })
        var messages: [String] = []
        for (id, requested) in requests {
            if let item = settings.first(where: { $0.id == id }), let accepted = resolveProfileValue(requested, for: item) {
                selectedValues[id] = accepted
                messages.append("\(item.title): \(accepted) disponível")
            } else { messages.append("\(id): \(requested) indisponível no modo da câmera") }
        }
        results = messages
        status = pendingCount == 0 ? "Nenhum ajuste pendente. Revise os valores e os itens indisponíveis." :
            "\(pendingCount) valores preparados. Confira a lista e toque em Aplicar na câmera para confirmar."
    }
    func applySelection(reviewed: [CameraProfileChange]? = nil) async {
        guard !busy, let client else { return }
        guard !CameraSession.shared.active else { status = "Pause o monitoramento antes de aplicar os ajustes."; return }
        // Freeze the reviewed values. Changing exposure mode must not add any new
        // unreviewed adjustment, even if that mode unlocks additional controls.
        let changes = pendingChanges
        if let reviewed, reviewed != changes {
            status = "Os ajustes mudaram desde a revisão. Revise a lista e confirme novamente."
            return
        }
        guard !changes.isEmpty else { status = "Nenhuma alteração selecionada."; return }
        busy = true; results = []; let token = generation
        defer { if generation == token { busy = false } }
        var confirmed = 0
        for (position, change) in changes.enumerated() {
            guard generation == token, !CameraSession.shared.active else { break }
            do {
                try requireCurrent(token)
                guard let old = settings.first(where: { $0.id == change.id }), !old.path.isEmpty else {
                    throw CameraAPIError.unavailable("\(change.title): o controle não está disponível. Consulte a câmera novamente.")
                }
                let latest = try await client.json(old.path)
                try requireCurrent(token)
                guard let capability = capabilities.first(where: { $0.path == old.path && $0.get && $0.put }),
                      let fresh = cameraSetting(latest, id: old.id, title: old.title, capability: capability),
                      let desired = resolveProfileValue(change.to, for: fresh) else {
                    throw CameraAPIError.unavailable("\(old.title): o valor deixou de estar disponível. Atualize os controles.")
                }
                _ = try await client.json(old.path, method: "PUT", body: ["value": desired])
                try requireCurrent(token)
                let response = try await client.json(old.path)
                try requireCurrent(token)
                guard let verified = cameraSetting(response, id: old.id, title: old.title, capability: capability) else { throw CameraAPIError.invalidResponse }
                if let index = settings.firstIndex(where: { $0.id == old.id }) { settings[index] = verified }
                selectedValues[old.id] = verified.value
                guard cameraSettingValuesEquivalent(verified.value, desired, id: old.id) else { throw CameraAPIError.readback(old.title) }
                confirmed += 1; results.append("✓ \(old.title): \(verified.value) confirmado")
                if change.id == "shootingmodedial" {
                    status = "Modo de exposição confirmado. Consultando os controles liberados pela câmera…"
                    let snapshot = try await readControls(using: client, token: token)
                    try requireCurrent(token)
                    capabilities = snapshot.capabilities; settings = snapshot.settings
                    selectedValues = Dictionary(uniqueKeysWithValues: settings.map { ($0.id, $0.value) })
                    // Only the changes reviewed before Apply can continue.
                    for pending in changes.dropFirst(position + 1) {
                        if let setting = settings.first(where: { $0.id == pending.id }),
                           let value = resolveProfileValue(pending.to, for: setting) { selectedValues[pending.id] = value }
                    }
                    results += snapshot.failures
                }
            } catch {
                guard generation == token else { return }
                results.append("\(change.title): \(error.localizedDescription)")
                results.append("Operação interrompida. Os ajustes já confirmados continuam aplicados; consulte a câmera antes de repetir.")
                break
            }
        }
        guard generation == token else { return }
        status = "\(confirmed) de \(changes.count) alterações confirmadas na câmera."
    }
}
#endif
