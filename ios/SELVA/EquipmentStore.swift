import Foundation
import Combine

private struct EquipmentArchive: Codable, Sendable {
    var version = 1
    var equipment: [EquipmentItem] = []
    var observations: [LensObservation] = []
}

private actor EquipmentPersistence {
    private func file() throws -> URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Wildlife/Equipment", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("Equipment.json")
    }
    func read() throws -> EquipmentArchive {
        let url = try file()
        guard FileManager.default.fileExists(atPath: url.path) else { return EquipmentArchive() }
        let data = try Data(contentsOf: url)
        guard data.count <= 20 * 1024 * 1024 else { throw CocoaError(.fileReadTooLarge) }
        let archive = try JSONDecoder().decode(EquipmentArchive.self, from: data)
        guard archive.version == 1 else { throw CocoaError(.coderReadCorrupt) }
        return archive
    }
    func write(_ archive: EquipmentArchive) throws {
        let data = try JSONEncoder().encode(archive)
        try data.write(to: file(), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    func export(_ archive: EquipmentArchive) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("WildlifeExports", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("Wildlife-equipamentos-\(UUID().uuidString).json")
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(archive).write(to: url, options: .atomic)
        return url
    }
}

@MainActor final class EquipmentStore: ObservableObject {
    static let shared = EquipmentStore()
    @Published private(set) var equipment: [EquipmentItem] = []
    @Published private(set) var observations: [LensObservation] = []
    @Published private(set) var ready = false
    @Published private(set) var busy = false
    @Published private(set) var status = "Carregando equipamentos…"
    private let storage = EquipmentPersistence()
    private init() { Task { await reload() } }
    func reload() async {
        guard !busy else { return }; busy = true; defer { busy = false }
        do {
            let archive = try await storage.read()
            equipment = archive.equipment; observations = archive.observations; ready = true; status = "Dados salvos neste iPhone."
        } catch { ready = false; status = "Não foi possível ler o catálogo. Os dados existentes foram preservados: \(error.localizedDescription)" }
    }
    private func commit(_ archive: EquipmentArchive) async -> Bool {
        guard ready, !busy else { return false }; busy = true; defer { busy = false }
        do {
            try await storage.write(archive)
            equipment = archive.equipment; observations = archive.observations; status = "Salvo no iPhone."
            return true
        } catch { status = "Falha ao salvar: \(error.localizedDescription)"; return false }
    }
    func save(_ item: EquipmentItem) async -> Bool {
        let trimmed = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 120, equipment.count < 1000 || equipment.contains(where: { $0.id == item.id }) else { return false }
        var archive = EquipmentArchive(equipment: equipment, observations: observations)
        var value = item; value.name = trimmed; value.notes = String(value.notes.prefix(4000))
        if let index = archive.equipment.firstIndex(where: { $0.id == item.id }) { archive.equipment[index] = value }
        else { archive.equipment.append(value) }
        return await commit(archive)
    }
    func remove(_ item: EquipmentItem) async -> Bool {
        var archive = EquipmentArchive(equipment: equipment.filter { $0.id != item.id }, observations: observations)
        // Preserve the measured history and lens label when removing an inventory entry.
        for i in archive.observations.indices where archive.observations[i].equipmentID == item.id {
            archive.observations[i].equipmentID = nil
            if archive.observations[i].metadata.lens?.isEmpty != false { archive.observations[i].metadata.lens = item.name }
        }
        return await commit(archive)
    }
    func saveObservation(_ result: ImageAnalysisResult, equipmentID: UUID?, notes: String,
                         manualFocal: Double? = nil, manualAperture: Double? = nil, extender: Double? = nil) async -> Bool {
        guard observations.count < 10_000 || observations.contains(where: { $0.id == result.id }) else { status = "Limite de 10 mil medições. Exporte e remova medições antigas."; return false }
        var archive = EquipmentArchive(equipment: equipment, observations: observations)
        var metadata = result.metadata
        if let manualFocal = PhotoEXIF.positive(manualFocal), manualFocal <= 8000 { metadata.focalMM = manualFocal }
        if let manualAperture = PhotoEXIF.positive(manualAperture), manualAperture <= 256 { metadata.aperture = manualAperture }
        if let equipmentID, let item = equipment.first(where: { $0.id == equipmentID }), metadata.lens?.isEmpty != false { metadata.lens = item.name }
        let observation = LensObservation(id: result.id, equipmentID: equipmentID, sourceName: result.sourceName,
            measuredAt: result.measuredAt, isPreview: result.isPreview, width: result.sourceWidth, height: result.sourceHeight,
            sampleWidth: result.metrics.width, sampleHeight: result.metrics.height, metadata: metadata,
            centerDetail: result.metrics.centerLaplacianVariance, peripheryDetail: result.metrics.peripheryLaplacianVariance,
            wholeDetail: result.metrics.laplacianVariance, blackPercent: result.metrics.shadowClippingPercent,
            whitePercent: result.metrics.highlightClippingPercent, aesthetics: result.aestheticsScore,
            notes: String(notes.prefix(4000)), extenderFactor: PhotoEXIF.positive(extender))
        if let index = archive.observations.firstIndex(where: { $0.id == observation.id }) { archive.observations[index] = observation }
        else { archive.observations.insert(observation, at: 0) }
        return await commit(archive)
    }
    func removeObservation(_ id: UUID) async -> Bool {
        await commit(EquipmentArchive(equipment: equipment, observations: observations.filter { $0.id != id }))
    }
    func export() async -> URL? {
        do { return try await storage.export(EquipmentArchive(equipment: equipment, observations: observations)) }
        catch { status = "Falha ao exportar: \(error.localizedDescription)"; return nil }
    }
    func label(for observation: LensObservation) -> String {
        if let id = observation.equipmentID, let item = equipment.first(where: { $0.id == id }) { return item.name }
        return observation.metadata.lens ?? "Lente não informada"
    }
}
