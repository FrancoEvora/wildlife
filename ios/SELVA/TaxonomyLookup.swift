import Foundation
import SwiftUI

struct TaxonSuggestion: Identifiable {
    let id: Int
    let scientificName: String
    let commonName: String
    let family: String
    let status: String
    var sourceURL: URL { URL(string: "https://www.gbif.org/species/\(id)")! }
}

/// Taxonomic name lookup is deliberately separate from image classification.
/// Only the typed name is sent to GBIF after the user taps Search.
@MainActor final class TaxonomyLookup: ObservableObject {
    static let shared = TaxonomyLookup()
    @Published private(set) var suggestions: [TaxonSuggestion] = []
    @Published private(set) var searching = false
    @Published private(set) var message = "Consulte um nome popular ou científico, ou registre a identificação manualmente."
    @Published private(set) var identifications: [SpeciesIdentification] = []
    @Published private(set) var saving = false
    @Published private(set) var ready = false
    private var searchTask: Task<Void, Never>?
    private let storage = IdentificationStorage()

    private init() {
        Task {
            do { identifications = try await storage.load(); ready = true }
            catch { message = "Não foi possível ler as identificações salvas: \(error.localizedDescription)" }
        }
    }

    func search(_ text: String) {
        let name = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
        guard name.count >= 2 else { message = "Digite ao menos duas letras."; return }
        searchTask?.cancel(); searching = true; suggestions = []
        searchTask = Task {
            do {
                var components = URLComponents(string: "https://api.gbif.org/v1/species/search")!
                components.queryItems = [URLQueryItem(name: "q", value: name), URLQueryItem(name: "rank", value: "SPECIES"), URLQueryItem(name: "limit", value: "20")]
                var request = URLRequest(url: components.url!)
                request.timeoutInterval = 15
                request.setValue("application/json", forHTTPHeaderField: "Accept")
                let (data, response) = try await URLSession.shared.data(for: request)
                try Task.checkCancellation()
                guard let http = response as? HTTPURLResponse, http.statusCode == 200, data.count < 2_000_000,
                      let document = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let results = document["results"] as? [[String: Any]] else { throw URLError(.badServerResponse) }
                var names = Set<String>()
                suggestions = results.compactMap { result in
                    guard let key = result["key"] as? Int, key > 0,
                          let canonical = (result["canonicalName"] ?? result["scientificName"]) as? String,
                          !canonical.isEmpty, names.insert(canonical.lowercased()).inserted else { return nil }
                    let vernacular = result["vernacularNames"] as? [[String: Any]] ?? []
                    let preferred = vernacular.first { ($0["language"] as? String)?.lowercased().hasPrefix("por") == true || ($0["language"] as? String) == "pt" } ?? vernacular.first
                    return TaxonSuggestion(id: key, scientificName: canonical,
                        commonName: preferred?["vernacularName"] as? String ?? "",
                        family: result["family"] as? String ?? "", status: result["taxonomicStatus"] as? String ?? "")
                }
                message = suggestions.isEmpty ? "Nenhum nome encontrado. Você pode registrar uma hipótese manualmente." : "Resultados de nomes no GBIF. A correspondência com a fotografia precisa da sua confirmação."
                searching = false
            } catch is CancellationError { }
            catch {
                guard !Task.isCancelled else { return }
                searching = false
                message = "Consulta on-line indisponível. O registro manual continua disponível. \(error.localizedDescription)"
            }
        }
    }

    func save(id: UUID = UUID(), photo: String, scientificName: String, commonName: String,
              taxonKey: Int?, confirmed: Bool, note: String, observedAt: Date = Date(),
              habitat: String = "", behavior: String = "", coordinate: FieldCoordinate? = nil,
              photoOrigin: String? = nil, attachments: [FieldAttachment] = [], hideLocation: Bool = true) async -> Bool {
        guard !saving, ready else { return false }
        let scientific = scientificName.trimmingCharacters(in: .whitespacesAndNewlines)
        let common = commonName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !scientific.isEmpty || !common.isEmpty else { message = "Informe o nome popular ou científico."; return false }
        guard observedAt.timeIntervalSince1970.isFinite, attachments.count <= 8,
              attachments.allSatisfy(\.hasSafeFilename), coordinate == nil || coordinate?.isValid == true else {
            message = "Revise a data, localização e anexos do registro."; return false
        }
        saving = true
        defer { saving = false }
        var updated = identifications
        let old = updated.first { $0.id == id }
        let entry = SpeciesIdentification(id: id, createdAt: old?.createdAt ?? Date(),
            photo: String(photo.prefix(2048)), scientificName: String(scientific.prefix(250)),
            commonName: String(common.prefix(250)), taxonKey: taxonKey, confirmedByUser: confirmed,
            note: String(note.prefix(4000)), observedAt: observedAt, habitat: String(habitat.prefix(250)),
            behavior: String(behavior.prefix(1000)), coordinate: coordinate, photoOrigin: photoOrigin,
            attachments: attachments.isEmpty ? nil : attachments, hideLocationOnExport: hideLocation)
        if let index = updated.firstIndex(where: { $0.id == id }) { updated[index] = entry }
        else { updated.insert(entry, at: 0) }
        do {
            try await storage.write(updated)
            identifications = updated.sorted { $0.observationDate > $1.observationDate }
            message = confirmed ? "Identificação registrada como confirmada por você." : "Hipótese de identificação salva."
            return true
        } catch { message = "Não foi possível salvar: \(error.localizedDescription)"; return false }
    }

    func delete(_ id: UUID) async -> Bool {
        guard !saving, ready else { return false }
        saving = true
        defer { saving = false }
        let updated = identifications.filter { $0.id != id }
        do {
            try await storage.write(updated)
            identifications = updated
            message = "Registro excluído. Fotos e gravações originais foram preservadas."
            return true
        } catch { message = "Não foi possível excluir: \(error.localizedDescription)"; return false }
    }

    func export(format: String = "json", includeCoordinates: Bool = false) async -> URL? {
        do { return try await storage.export(identifications, format: format, includeCoordinates: includeCoordinates) }
        catch { message = "Falha na exportação: \(error.localizedDescription)"; return nil }
    }

}

private actor IdentificationStorage {
    private func folder() throws -> URL {
        let root = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let folder = root.appendingPathComponent("Wildlife/Species", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
    func load() throws -> [SpeciesIdentification] {
        let path = try folder().appendingPathComponent("identifications.json")
        guard FileManager.default.fileExists(atPath: path.path) else { return [] }
        return try JSONDecoder().decode([SpeciesIdentification].self, from: Data(contentsOf: path))
    }
    func write(_ records: [SpeciesIdentification]) throws {
        let data = try JSONEncoder().encode(records)
        try data.write(to: folder().appendingPathComponent("identifications.json"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    func export(_ records: [SpeciesIdentification], format: String, includeCoordinates: Bool) throws -> URL {
        let ext = format == "csv" ? "csv" : "json"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Wildlife-especies-\(UUID().uuidString).\(ext)")
        if ext == "csv" {
            try SpeciesExport.csv(records, includeCoordinates: includeCoordinates).write(to: url, atomically: true, encoding: .utf8)
        } else {
            let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(records.map { $0.exportCopy(includeCoordinates: includeCoordinates) }).write(to: url, options: .atomic)
        }
        return url
    }

}

