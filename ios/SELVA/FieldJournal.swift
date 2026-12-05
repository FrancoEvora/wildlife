import Foundation
import Combine
import CoreLocation
import UIKit

private struct FieldJournalIndex: Codable, Sendable {
    var version = 1
    var currentID: UUID?
    var sessions: [FieldSessionSummary] = []
    var deletedIDs: [UUID]? = nil
}

// All JSON encoding and disk I/O run on this actor, away from audio/UI scheduling.
private actor FieldJournalStore {
    private let directory: URL
    private var index = FieldJournalIndex()
    init(directory: URL) { self.directory = directory }

    private func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }
    private func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
    private func file(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString).appendingPathExtension("json") }
    private func prepareDirectory() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
    }
    func restore() throws -> (FieldSession?, [FieldSessionSummary], Set<String>) {
        try prepareDirectory()
        let url = directory.appendingPathComponent("index.json")
        if FileManager.default.fileExists(atPath: url.path) {
            index = try decoder().decode(FieldJournalIndex.self, from: Data(contentsOf: url))
        }
        // Tombstones win even if an older index is recovered with a stale reference.
        let deleted = Set(index.deletedIDs ?? [])
        if !deleted.isEmpty {
            var cleaned = index
            cleaned.sessions.removeAll { deleted.contains($0.id) }
            if let id = cleaned.currentID, deleted.contains(id) { cleaned.currentID = nil }
            if cleaned.sessions.count != index.sessions.count || cleaned.currentID != index.currentID { try writeIndex(cleaned) }
        }
        var current: FieldSession?
        if let id = index.currentID { current = try read(id) }
        let keys = Set(current?.events.compactMap { event in
            event.photoPath.map { FieldMath.photoRecordIdentity(path: $0, origin: event.photoOrigin) }
        } ?? [])
        return (current, index.sessions.sorted { $0.updatedAt > $1.updatedAt }, keys)
    }
    func read(_ id: UUID) throws -> FieldSession {
        guard !(index.deletedIDs ?? []).contains(id) else { throw TrailFileError.invalid("Esta trilha foi excluída.") }
        return try decoder().decode(FieldSession.self, from: Data(contentsOf: file(id)))
    }
    func snapshot() -> (sessions: [FieldSession], failures: Int) {
        var sessions: [FieldSession] = []
        var failures = 0
        // No suspension point: all files belong to one actor-index snapshot. A concurrent
        // deletion/import cannot change the index midway through this report read.
        for item in index.sessions {
            do { sessions.append(try read(item.id)) } catch { failures += 1 }
        }
        return (sessions, failures)
    }
    func save(_ session: FieldSession, currentID: UUID?) throws -> [FieldSessionSummary] {
        try prepareDirectory()
        guard !(index.deletedIDs ?? []).contains(session.id) else {
            throw TrailFileError.invalid("Esta trilha já foi excluída.")
        }
        let data = try encoder().encode(session)
        try data.write(to: file(session.id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var next = index
        next.currentID = currentID
        if let i = next.sessions.firstIndex(where: { $0.id == session.id }) {
            next.sessions[i] = session.summary
        } else { next.sessions.append(session.summary) }
        next.sessions.sort { $0.updatedAt > $1.updatedAt }
        try writeIndex(next)
        return index.sessions
    }
    private func writeIndex(_ next: FieldJournalIndex) throws {
        try encoder().encode(next).write(to: directory.appendingPathComponent("index.json"),
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        index = next
    }
    func delete(_ id: UUID) throws -> [FieldSessionSummary] {
        var next = index
        next.sessions.removeAll { $0.id == id }
        if next.currentID == id { next.currentID = nil }
        var deleted = Set(next.deletedIDs ?? []); deleted.insert(id); next.deletedIDs = Array(deleted)
        // Commit a tombstone before unlinking: a late queued save can never resurrect this journal.
        try writeIndex(next)
        try? FileManager.default.removeItem(at: file(id))
        return index.sessions
    }
    func exportTrail(_ session: FieldSession, format: TrailArchiveFormat) throws -> URL {
        let folder = directory.appendingPathComponent("Exports", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("Wildlife-" + String(session.id.uuidString.prefix(8))).appendingPathExtension(format.rawValue)
        let data: Data
        switch format {
        case .gpx: data = Data(FieldMath.gpx(session).utf8)
        case .kml: data = Data(TrailManagement.kml(session).utf8)
        case .kmz: data = TrailKMZ.pack(kml: TrailManagement.kml(session))
        }
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return url
    }
    func export(_ session: FieldSession, gpx: Bool) throws -> URL {
        let folder = directory.appendingPathComponent("Exports", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let fileName = "Wildlife-\(Int(session.startedAt.timeIntervalSince1970))-\(session.id.uuidString.prefix(8))"
        let url = folder.appendingPathComponent(fileName).appendingPathExtension(gpx ? "gpx" : "json")
        let data: Data
        if gpx { data = Data(FieldMath.gpx(session).utf8) }
        else { data = try encoder().encode(session) }
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return url
    }
}

@MainActor final class FieldJournal: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = FieldJournal()
    @Published private(set) var current: FieldSession?
    @Published private(set) var selectedArchive: FieldSession?
    @Published private(set) var history: [FieldSessionSummary] = []
    @Published private(set) var isRecording = false
    @Published private(set) var isReady = false
    @Published private(set) var isChangingJournal = false
    @Published private(set) var lastLocation: FieldCoordinate?
    @Published private(set) var locationStatus = "GPS desligado"
    @Published private(set) var storageStatus = "Abrindo diário…"
    @Published private(set) var hasReducedAccuracy = false

    private let location = CLLocationManager()
    private let store: FieldJournalStore
    private var segmentID = UUID()
    private var distanceAnchor: FieldCoordinate?
    private var awaitingTrailPermission = false
    private var isOpening = false
    private var awaitingPositionPermission = false
    private var requestedTrailName = ""
    private var eventBuffer: [FieldEvent] = []
    private var photoKeys = Set<String>()
    private var pendingPhotos: [(path: String, time: Date, origin: String?)] = []
    private var eventFlushTask: Task<Void, Never>?
    private var saveTimer: Task<Void, Never>?
    private var lastSaveTask: Task<Bool, Never>?
    private var lastSaveDate = Date.distantPast
    private var backgroundObserver: NSObjectProtocol?
    private var foregroundObserver: NSObjectProtocol?
    private let maxPoints = 25_000
    private let maxEvents = 50_000

    var displayedSession: FieldSession? { selectedArchive ?? current }
    var isViewingCurrent: Bool { selectedArchive == nil }
    private var latestPhoto: FieldEvent? {
        eventBuffer.last(where: { $0.kind == .photo }) ??
        current?.events.last(where: { $0.kind == .photo })
    }
    var latestPhotoPath: String? { latestPhoto?.photoPath }
    var latestPhotoOrigin: String? { latestPhoto?.photoOrigin }
    var hasFreshPosition: Bool { lastLocation?.isFresh(at: Date()) == true }

    private override init() {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        store = FieldJournalStore(directory: documents.appendingPathComponent("Wildlife/FieldJournal", isDirectory: true))
        super.init()
        location.delegate = self
        location.activityType = .fitness
        location.desiredAccuracy = kCLLocationAccuracyBest
        location.distanceFilter = 5
        location.pausesLocationUpdatesAutomatically = false
        backgroundObserver = NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification,
            object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.flushEventBuffer()
                    self?.persistCurrent()
                }
            }
        foregroundObserver = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification,
            object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.awaitingTrailPermission else { return }
                    let authorization = self.location.authorizationStatus
                    if authorization == .authorizedWhenInUse || authorization == .authorizedAlways {
                        self.awaitingTrailPermission = false
                        self.beginTracking()
                    }
                }
            }
        Task { await restore() }
    }

    private func restore() async {
        guard !isReady, !isOpening else { return }
        isOpening = true
        defer { isOpening = false }
        do {
            let result = try await store.restore()
            current = result.0
            history = result.1
            if current?.wasRecording == true {
                current?.wasRecording = false
                current?.interruptionRecovered = true
                current?.updatedAt = Date()
                storageStatus = "Percurso recuperado. Toque em Iniciar trilha para continuar em um novo trecho."
            } else { storageStatus = "Diário salvo neste iPhone" }
            photoKeys = result.2
            isReady = true
            if current?.interruptionRecovered == true { persistCurrent() }
            let queued = pendingPhotos
            pendingPhotos.removeAll(keepingCapacity: false)
            for photo in queued { recordPhoto(path: photo.path, receivedAt: photo.time, origin: photo.origin) }
        } catch {
            storageStatus = "Não foi possível abrir o diário: \(error.localizedDescription). Os arquivos existentes foram preservados."
        }
    }

    func retryOpening() {
        guard !isReady else { return }
        Task { await restore() }
    }

    private func defaultName(_ now: Date) -> String {
        "Saída de campo · " + now.formatted(date: .abbreviated, time: .shortened)
    }
    private func ensureCurrent() {
        if current == nil {
            let now = Date()
            current = FieldSession(name: defaultName(now), startedAt: now, updatedAt: now)
            photoKeys.removeAll(keepingCapacity: true)
        }
    }

    @discardableResult func newJournal(name: String = "") async -> Bool {
        guard isReady, !isRecording, !isChangingJournal else { return false }
        isChangingJournal = true
        defer {
            isChangingJournal = false
            let queued = pendingPhotos
            pendingPhotos.removeAll(keepingCapacity: false)
            for photo in queued { recordPhoto(path: photo.path, receivedAt: photo.time, origin: photo.origin) }
        }
        flushEventBuffer()
        saveTimer?.cancel(); saveTimer = nil
        if var old = current {
            old.endedAt = Date(); old.updatedAt = Date(); old.wasRecording = false
            // Keep the previous journal current until both durable writes succeed.
            guard await enqueueSave(old, currentID: old.id).value else { return false }
        }
        let now = Date()
        let clean = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
        let next = FieldSession(name: clean.isEmpty ? defaultName(now) : clean, startedAt: now, updatedAt: now)
        guard await enqueueSave(next, currentID: next.id).value else { return false }
        current = next
        selectedArchive = nil
        photoKeys.removeAll(keepingCapacity: true)
        segmentID = UUID()
        distanceAnchor = nil
        lastSaveDate = Date()
        storageStatus = "Nova saída salva no iPhone"
        return true
    }

    func startTrail(name: String = "") {
        guard isReady, !isRecording, !isChangingJournal else { return }
        guard UIApplication.shared.applicationState == .active else {
            locationStatus = "Abra o Wildlife para iniciar o GPS da trilha."
            return
        }
        requestedTrailName = name
        switch location.authorizationStatus {
        case .notDetermined:
            awaitingTrailPermission = true
            locationStatus = "Autorize a localização para registrar o percurso."
            location.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways: beginTracking()
        case .denied, .restricted:
            locationStatus = "Localização não autorizada. Ajuste a permissão do Wildlife nos Ajustes."
        @unknown default: locationStatus = "Permissão de localização indisponível."
        }
    }

    private func beginTracking() {
        guard !isChangingJournal else {
            locationStatus = "Aguarde a nova saída ser salva para iniciar o GPS."
            return
        }
        guard UIApplication.shared.applicationState == .active else {
            awaitingTrailPermission = true
            locationStatus = "GPS autorizado · aguardando o Wildlife voltar à tela."
            return
        }
        ensureCurrent()
        if !requestedTrailName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            current?.name = String(requestedTrailName.prefix(120))
        }
        requestedTrailName = ""
        selectedArchive = nil
        current?.wasRecording = true
        current?.interruptionRecovered = false
        current?.updatedAt = Date()
        isRecording = true
        segmentID = UUID()
        distanceAnchor = nil
        hasReducedAccuracy = location.accuracyAuthorization == .reducedAccuracy
        let modes = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String] ?? []
        location.allowsBackgroundLocationUpdates = modes.contains("location")
        location.showsBackgroundLocationIndicator = true
        location.startUpdatingLocation()
        locationStatus = hasReducedAccuracy ? "Trilha iniciada · localização aproximada" : "Trilha iniciada · buscando posição GPS"
        if !modes.contains("location") { locationStatus += " · mantenha o app aberto" }
        persistCurrent()
    }

    func stopTrail() async {
        awaitingTrailPermission = false
        isRecording = false
        location.stopUpdatingLocation()
        location.allowsBackgroundLocationUpdates = false
        current?.wasRecording = false
        current?.updatedAt = Date()
        locationStatus = "Trilha parada · GPS desligado"
        flushEventBuffer()
        persistCurrent()
        _ = await lastSaveTask?.value
    }

    func requestPosition() {
        guard isReady else { return }
        switch location.authorizationStatus {
        case .notDetermined:
            awaitingPositionPermission = true
            location.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            locationStatus = "Buscando posição atual…"
            location.requestLocation()
        default: locationStatus = "Localização não autorizada. O registro pode ser salvo sem coordenadas."
        }
    }

    // Called by CameraSession after audio scheduling. No encoding, disk I/O or map rebuild here.
    /// Counts estimated exposures during an explicitly recorded trail only.
    /// This is distinct from confirmed file notifications, and does not imply one press per click.
    func recordEstimatedClicks(_ delta: Int) {
        guard isReady, isRecording, !isChangingJournal, delta > 0, delta <= 100 else { return }
        ensureCurrent()
        let prior = max(0, current?.estimatedClicks ?? 0)
        current?.estimatedClicks = min(1_000_000_000, prior + delta)
        current?.updatedAt = Date()
        schedulePersistence()
    }

    func recordPhoto(path: String, receivedAt: Date = Date(), origin: String? = nil) {
        guard isReady, !isChangingJournal else {
            if pendingPhotos.count < 5_000 { pendingPhotos.append((path, receivedAt, origin)) }
            return
        }
        ensureCurrent()
        let key = FieldMath.photoRecordIdentity(path: path, origin: origin)
        guard photoKeys.insert(key).inserted else { return }
        let fix = lastLocation.flatMap { $0.isFresh(at: receivedAt) ? $0 : nil }
        eventBuffer.append(FieldEvent(kind: .photo, severity: .information, timestamp: receivedAt,
            coordinate: fix, note: "", photoPath: path, radiusMeters: nil, speciesName: nil,
            locationBasis: "GPS próximo à notificação recebida no iPhone; exposição não medida", photoOrigin: origin))
        scheduleEventFlush()
    }

    func addEvent(id: UUID = UUID(), kind: FieldEventKind, severity: FieldSeverity, note: String,
                  radiusMeters: Double? = nil, speciesName: String? = nil, photoPath: String? = nil,
                  photoOrigin: String? = nil,
                  attachments: [FieldAttachment] = []) async -> Bool {
        guard isReady, !isChangingJournal, kind != .photo else { return false }
        ensureCurrent()
        flushEventBuffer()
        // Retrying a failed disk save updates the same event rather than duplicating it.
        let existing = current?.events.first(where: { $0.id == id })
        let now = existing?.timestamp ?? Date()
        let fix = existing?.coordinate ?? lastLocation.flatMap { $0.isFresh(at: now) ? $0 : nil }
        let species = speciesName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let event = FieldEvent(id: id, kind: kind, severity: severity, timestamp: now, coordinate: fix,
            note: String(note.trimmingCharacters(in: .whitespacesAndNewlines).prefix(4_000)),
            photoPath: photoPath,
            radiusMeters: kind == .risk ? min(1_000, max(0, radiusMeters ?? 50)) : nil,
            speciesName: (species?.isEmpty == false) ? String(species!.prefix(200)) : nil,
            locationBasis: "Posição do iPhone no registro manual", attachments: attachments.isEmpty ? nil : attachments,
            photoOrigin: photoPath == nil ? nil : photoOrigin)
        if let index = current?.events.firstIndex(where: { $0.id == id }) {
            current?.events[index] = event
            current?.updatedAt = Date()
        } else {
            eventBuffer.append(event)
        }
        selectedArchive = nil
        flushEventBuffer()
        guard let task = persistCurrent() else { return false }
        return await task.value
    }

    private func scheduleEventFlush() {
        guard eventFlushTask == nil else { return }
        eventFlushTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            self?.eventFlushTask = nil
            self?.flushEventBuffer()
        }
    }

    private func flushEventBuffer() {
        eventFlushTask?.cancel(); eventFlushTask = nil
        guard !eventBuffer.isEmpty else { return }
        ensureCurrent()
        rotateIfNeeded(extraEvents: eventBuffer.count)
        current?.events.append(contentsOf: eventBuffer)
        current?.updatedAt = Date()
        eventBuffer.removeAll(keepingCapacity: true)
        schedulePersistence()
    }

    private func rotateIfNeeded(extraEvents: Int = 0) {
        guard var old = current, old.points.count >= maxPoints || old.events.count + extraEvents > maxEvents else { return }
        let now = Date()
        old.endedAt = now; old.updatedAt = now; old.wasRecording = false
        enqueueSave(old, currentID: nil)
        current = FieldSession(name: String(old.name.prefix(100)) + " · continuação", startedAt: now,
                               updatedAt: now, wasRecording: isRecording)
        segmentID = UUID()
        distanceAnchor = nil
        // Keep a small recent deduplication window across a volume boundary.
        photoKeys = Set((Array(old.events.suffix(100)) + eventBuffer).compactMap { event in
            event.photoPath.map { FieldMath.photoRecordIdentity(path: $0, origin: event.photoOrigin) }
        })
        storageStatus = "Saída dividida em volumes; os registros anteriores permanecem no histórico."
    }

    private func schedulePersistence() {
        guard saveTimer == nil else { return }
        let delay = max(0, 10 - Date().timeIntervalSince(lastSaveDate))
        saveTimer = Task { [weak self] in
            if delay > 0 { try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
            guard !Task.isCancelled else { return }
            self?.saveTimer = nil
            self?.persistCurrent()
        }
    }

    @discardableResult private func persistCurrent() -> Task<Bool, Never>? {
        saveTimer?.cancel(); saveTimer = nil
        guard !isChangingJournal, let snapshot = current else { return nil }
        lastSaveDate = Date()
        return enqueueSave(snapshot, currentID: snapshot.id)
    }

    @discardableResult private func enqueueSave(_ snapshot: FieldSession, currentID: UUID?) -> Task<Bool, Never> {
        let previous = lastSaveTask
        let storage = store
        let task = Task { [weak self] in
            _ = await previous?.value
            do {
                let summaries = try await storage.save(snapshot, currentID: currentID)
                self?.history = summaries
                if self?.current?.id == snapshot.id {
                    self?.storageStatus = "Salvo no iPhone às " + Date().formatted(date: .omitted, time: .standard)
                }
                return true
            } catch {
                self?.storageStatus = "Falha ao salvar o diário: \(error.localizedDescription)"
                return false
            }
        }
        lastSaveTask = task
        return task
    }

    func showCurrent() { selectedArchive = nil }

    func canManage(_ id: UUID) -> Bool {
        guard isReady, !isChangingJournal else { return false }
        if id == current?.id && (isRecording || CameraSession.shared.active) { return false }
        let guide = TrailGuidanceController.shared
        if guide.isStarting || (guide.isGuiding && guide.sourceSession?.id == id) { return false }
        return true
    }

    private func replayPendingPhotos() {
        let queued = pendingPhotos; pendingPhotos.removeAll(keepingCapacity: false)
        for photo in queued { recordPhoto(path: photo.path, receivedAt: photo.time, origin: photo.origin) }
    }

    @discardableResult func renameSession(_ id: UUID, name: String) async -> Bool {
        guard canManage(id), let clean = TrailManagement.cleanName(name) else {
            storageStatus = "Digite um nome e encerre a gravação/orientação desta trilha antes de alterá-la."
            return false
        }
        isChangingJournal = true
        defer { isChangingJournal = false; replayPendingPhotos() }
        flushEventBuffer(); saveTimer?.cancel(); saveTimer = nil
        if let current { guard await enqueueSave(current, currentID: current.id).value else { return false } }
        else { _ = await lastSaveTask?.value }
        do {
            var session = try await store.read(id)
            session.name = clean; session.updatedAt = Date()
            history = try await store.save(session, currentID: current?.id)
            if current?.id == id { current = session }
            if selectedArchive?.id == id { selectedArchive = session }
            storageStatus = "Trilha renomeada e salva."
            return true
        } catch { storageStatus = "Não foi possível renomear: \(error.localizedDescription)"; return false }
    }

    @discardableResult func deleteSession(_ id: UUID) async -> Bool {
        guard canManage(id) else {
            storageStatus = "Encerre a gravação/orientação desta trilha antes de excluí-la."
            return false
        }
        isChangingJournal = true
        defer { isChangingJournal = false; replayPendingPhotos() }
        flushEventBuffer(); saveTimer?.cancel(); saveTimer = nil
        if let current { guard await enqueueSave(current, currentID: current.id).value else { return false } }
        else { _ = await lastSaveTask?.value }
        do {
            history = try await store.delete(id)
            if current?.id == id {
                current = nil; photoKeys.removeAll(); eventBuffer.removeAll()
                distanceAnchor = nil; segmentID = UUID()
            }
            if selectedArchive?.id == id { selectedArchive = nil }
            storageStatus = "Trilha excluída. Fotos originais e anexos no iPhone foram preservados."
            return true
        } catch { storageStatus = "Não foi possível excluir: \(error.localizedDescription)"; return false }
    }

    @discardableResult func importTrail(data: Data, fileName: String) async -> Bool {
        guard isReady, !isChangingJournal else { return false }
        isChangingJournal = true
        defer { isChangingJournal = false; replayPendingPhotos() }
        flushEventBuffer(); saveTimer?.cancel(); saveTimer = nil
        if let current { guard await enqueueSave(current, currentID: current.id).value else { return false } }
        else { _ = await lastSaveTask?.value }
        do {
            let session = try await Task.detached(priority: .userInitiated) {
                try TrailImporter.read(data: data, fileName: fileName)
            }.value
            history = try await store.save(session, currentID: current?.id)
            selectedArchive = session
            storageStatus = "Percurso importado como uma nova trilha. Horários e precisão do arquivo não foram medidos pelo Wildlife."
            return true
        } catch { storageStatus = "Falha na importação: \(error.localizedDescription)"; return false }
    }

    func sessionsSnapshot() async -> [FieldSession] {
        flushEventBuffer(); persistCurrent(); _ = await lastSaveTask?.value
        let snapshot = await store.snapshot()
        if snapshot.failures > 0 { storageStatus = "Não foi possível ler \(snapshot.failures) trilha(s); o relatório inclui apenas os diários legíveis." }
        return snapshot.sessions
    }

    func exportSelectedTrail(format: TrailArchiveFormat) async -> URL? {
        flushEventBuffer(); persistCurrent(); _ = await lastSaveTask?.value
        guard let session = displayedSession else { return nil }
        do { return try await store.exportTrail(session, format: format) }
        catch { storageStatus = "Falha na exportação: \(error.localizedDescription)"; return nil }
    }

    func selectSession(_ id: UUID) async {
        if id == current?.id { selectedArchive = nil; return }
        _ = await lastSaveTask?.value
        do { selectedArchive = try await store.read(id) }
        catch { storageStatus = "Não foi possível abrir esta saída: \(error.localizedDescription)" }
    }

    func exportSelectedJSON() async -> URL? { await exportSelected(gpx: false) }
    func exportSelectedGPX() async -> URL? { await exportSelected(gpx: true) }

    private func exportSelected(gpx: Bool) async -> URL? {
        flushEventBuffer()
        persistCurrent()
        _ = await lastSaveTask?.value
        guard let selected = displayedSession else { return nil }
        do { return try await store.export(selected, gpx: gpx) }
        catch { storageStatus = "Falha na exportação: \(error.localizedDescription)"; return nil }
    }

    private func receive(_ locations: [CLLocation]) {
        let now = Date()
        for fix in locations.sorted(by: { $0.timestamp < $1.timestamp }) {
            let coordinate = FieldCoordinate(latitude: fix.coordinate.latitude, longitude: fix.coordinate.longitude,
                altitude: fix.verticalAccuracy >= 0 && fix.altitude.isFinite ? fix.altitude : nil,
                horizontalAccuracy: fix.horizontalAccuracy, sampledAt: fix.timestamp)
            guard coordinate.isFresh(at: now) else { continue }
            if let lastLocation, coordinate.sampledAt < lastLocation.sampledAt { continue }
            lastLocation = coordinate
            hasReducedAccuracy = location.accuracyAuthorization == .reducedAccuracy
            locationStatus = (isRecording ? "Gravando trilha" : "Posição atualizada") + " · GPS ±\(Int(coordinate.horizontalAccuracy.rounded())) m"
            guard isRecording, !isChangingJournal else { continue }
            ensureCurrent(); rotateIfNeeded()
            if let previous = current?.points.last, previous.segmentID == segmentID {
                let seconds = coordinate.sampledAt.timeIntervalSince(previous.coordinate.sampledAt)
                guard seconds > 0 else { continue }
                let distance = FieldMath.distance(previous.coordinate, coordinate)
                // A large sampling gap starts a new segment instead of drawing a fictitious straight route.
                if seconds > 120 { segmentID = UUID(); distanceAnchor = nil }
                else {
                    guard distance / seconds < 55 else { continue }
                    guard distance >= 5 || seconds >= 15 else { continue }
                }
            }
            if let anchor = distanceAnchor {
                let progress = FieldMath.distance(anchor, coordinate)
                let threshold = max(5, min(20, (anchor.horizontalAccuracy + coordinate.horizontalAccuracy) / 2))
                if progress >= threshold {
                    current?.distanceMeters += progress
                    distanceAnchor = coordinate
                }
            } else { distanceAnchor = coordinate }
            current?.points.append(FieldTrackPoint(segmentID: segmentID, coordinate: coordinate))
            current?.updatedAt = now
            schedulePersistence()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            let status = self.location.authorizationStatus
            self.hasReducedAccuracy = self.location.accuracyAuthorization == .reducedAccuracy
            switch status {
            case .authorizedWhenInUse, .authorizedAlways:
                if self.awaitingTrailPermission {
                    self.awaitingTrailPermission = false
                    self.beginTracking()
                } else if self.awaitingPositionPermission {
                    self.awaitingPositionPermission = false
                    self.location.requestLocation()
                }
            case .denied, .restricted:
                self.awaitingTrailPermission = false; self.awaitingPositionPermission = false
                if self.isRecording { await self.stopTrail() }
                self.locationStatus = "GPS não autorizado · registros manuais continuam disponíveis."
            default: break
            }
        }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in self.receive(locations) }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let message = error.localizedDescription
        Task { @MainActor in self.locationStatus = "GPS temporariamente indisponível: \(message)" }
    }
}
