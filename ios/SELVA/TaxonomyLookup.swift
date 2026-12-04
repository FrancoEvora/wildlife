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

struct SpeciesIdentification: Identifiable, Codable {
    var id = UUID()
    var createdAt = Date()
    var photo: String
    var scientificName: String
    var commonName: String
    var taxonKey: Int?
    var confirmedByUser: Bool
    var note: String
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

    func save(photo: String, scientificName: String, commonName: String, taxonKey: Int?, confirmed: Bool, note: String) async -> Bool {
        guard !saving, ready else { return false }
        let scientific = scientificName.trimmingCharacters(in: .whitespacesAndNewlines)
        let common = commonName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !scientific.isEmpty || !common.isEmpty else { message = "Informe o nome popular ou científico."; return false }
        saving = true
        defer { saving = false }
        var updated = identifications
        updated.insert(SpeciesIdentification(photo: String(photo.prefix(2048)), scientificName: String(scientific.prefix(250)), commonName: String(common.prefix(250)), taxonKey: taxonKey, confirmedByUser: confirmed, note: String(note.prefix(4000))), at: 0)
        do {
            try await storage.write(updated)
            identifications = updated
            message = confirmed ? "Identificação registrada como confirmada por você." : "Hipótese de identificação salva."
            return true
        } catch { message = "Não foi possível salvar: \(error.localizedDescription)"; return false }
    }

    func export() async -> URL? {
        do { return try await storage.export(identifications) }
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
    func export(_ records: [SpeciesIdentification]) throws -> URL {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; encoder.dateEncodingStrategy = .iso8601
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Wildlife-especies-\(UUID().uuidString).json")
        try encoder.encode(records).write(to: url, options: .atomic)
        return url
    }
}

struct SpeciesNotebookView: View {
    @ObservedObject private var model = TaxonomyLookup.shared
    @ObservedObject private var analysis = ImageAnalysisStore.shared
    @State private var query = ""
    @State private var scientificName = ""
    @State private var commonName = ""
    @State private var photo = ""
    @State private var selectedKey: Int?
    @State private var selectedName = ""
    @State private var confirmed = false
    @State private var note = ""
    @State private var exportURL: URL?

    var body: some View {
        Form {
            Section("Identificação da espécie") {
                Text("A análise da imagem sugere assuntos. Aqui você registra a espécie como hipótese ou como identificação confirmada por você.").font(.footnote).foregroundStyle(.secondary)
                TextField("Nome popular ou científico para consultar", text: $query)
                Button { model.search(query) } label: {
                    Label(model.searching ? "Consultando…" : "Consultar nomes no GBIF", systemImage: "magnifyingglass")
                }.disabled(model.searching || query.trimmingCharacters(in: .whitespacesAndNewlines).count < 2)
                Text("A consulta usa internet e envia somente o nome digitado ao GBIF.").font(.caption).foregroundStyle(.secondary)
                ForEach(model.suggestions) { suggestion in
                    HStack {
                        Button {
                            scientificName = suggestion.scientificName; commonName = suggestion.commonName
                            selectedKey = suggestion.id; selectedName = suggestion.scientificName; confirmed = false
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(suggestion.scientificName).italic()
                                if !suggestion.commonName.isEmpty { Text(suggestion.commonName).font(.caption) }
                                Text([suggestion.family, suggestion.status].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Link(destination: suggestion.sourceURL) { Image(systemName: "arrow.up.right.square") }
                    }
                }
            }
            Section("Registrar na fotografia") {
                TextField("Fotografia ou referência", text: $photo).textInputAutocapitalization(.never)
                TextField("Nome popular", text: $commonName)
                TextField("Nome científico", text: $scientificName).textInputAutocapitalization(.never)
                Toggle("Confirmada por mim", isOn: $confirmed)
                TextField("Características observadas e dúvidas", text: $note, axis: .vertical).lineLimit(3...6)
                Button("Salvar identificação") {
                    Task {
                        let key = scientificName == selectedName ? selectedKey : nil
                        if await model.save(photo: photo, scientificName: scientificName, commonName: commonName, taxonKey: key, confirmed: confirmed, note: note) { note = "" }
                    }
                }.disabled(!model.ready || model.saving || (scientificName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && commonName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                Text(model.message).font(.caption).foregroundStyle(.secondary)
            }
            Section("Registros salvos · \(model.identifications.count)") {
                if model.identifications.isEmpty { Text("Suas identificações ficam salvas neste iPhone.").foregroundStyle(.secondary) }
                ForEach(model.identifications.prefix(100)) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.scientificName.isEmpty ? entry.commonName : entry.scientificName).font(.headline)
                        Text(entry.confirmedByUser ? "Confirmada pelo usuário" : "Hipótese a confirmar").font(.caption).foregroundStyle(entry.confirmedByUser ? Color.green : Color.orange)
                        Text((entry.photo as NSString).lastPathComponent).font(.caption)
                        Text(entry.createdAt.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(.secondary)
                        if !entry.note.isEmpty { Text(entry.note).font(.footnote) }
                    }
                }
                if model.identifications.count > 100 { Text("Os 100 registros mais recentes estão exibidos. A exportação inclui todos.").font(.caption) }
                Button("Preparar exportação JSON") { Task { exportURL = await model.export() } }.disabled(model.identifications.isEmpty)
                if let exportURL { ShareLink("Compartilhar identificações", item: exportURL) }
            }
        }.navigationTitle("Espécies")
            .onAppear { if photo.isEmpty { photo = analysis.sourceName } }
    }
}
