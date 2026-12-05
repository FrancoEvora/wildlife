import Foundation

struct SpeciesIdentification: Identifiable, Codable, Sendable {
    var id = UUID()
    var createdAt = Date()
    var photo: String
    var scientificName: String
    var commonName: String
    var taxonKey: Int?
    var confirmedByUser: Bool
    var note: String
    // Optional fields retain compatibility with notebooks created before 3.0.
    var observedAt: Date? = nil
    var habitat: String? = nil
    var behavior: String? = nil
    var coordinate: FieldCoordinate? = nil
    var photoOrigin: String? = nil
    var attachments: [FieldAttachment]? = nil
    var hideLocationOnExport: Bool? = nil

    var title: String { scientificName.isEmpty ? commonName : scientificName }
    var observationDate: Date { observedAt ?? createdAt }
    var protectsLocation: Bool { hideLocationOnExport ?? true }
    var groupingKey: String {
        title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "pt_BR"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    func exportCopy(includeCoordinates: Bool) -> SpeciesIdentification {
        var result = self
        if !includeCoordinates || protectsLocation { result.coordinate = nil }
        return result
    }
}

enum WildlifeCSV {
    // Neutralize spreadsheet formulas in free-form text as well as escaping CSV.
    static func cell(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let numeric = Double(trimmed).map { $0.isFinite } ?? false
        let formula = !numeric && ["=", "+", "-", "@"].contains(where: { trimmed.hasPrefix($0) })
        let safe = formula ? "'" + text : text
        return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
    static func row(_ values: [String]) -> String { values.map(cell).joined(separator: ",") }
    static func number(_ value: Double, digits: Int = 6) -> String {
        guard value.isFinite else { return "" }
        return String(format: "%.*f", locale: Locale(identifier: "en_US_POSIX"), digits, value)
    }
}

enum SpeciesExport {
    static func csv(_ records: [SpeciesIdentification], includeCoordinates: Bool = false) -> String {
        let dates = ISO8601DateFormatter()
        var lines = [WildlifeCSV.row(["id", "data", "nome_cientifico", "nome_popular", "confirmada_usuario", "habitat", "comportamento", "latitude", "longitude", "precisao_m", "foto", "anexos", "notas"])]
        for original in records {
            let item = original.exportCopy(includeCoordinates: includeCoordinates)
            lines.append(WildlifeCSV.row([item.id.uuidString, dates.string(from: item.observationDate), item.scientificName,
                item.commonName, item.confirmedByUser ? "sim" : "hipotese", item.habitat ?? "", item.behavior ?? "",
                item.coordinate.map { WildlifeCSV.number($0.latitude) } ?? "",
                item.coordinate.map { WildlifeCSV.number($0.longitude) } ?? "",
                item.coordinate.map { WildlifeCSV.number($0.horizontalAccuracy, digits: 1) } ?? "",
                item.photo, (item.attachments ?? []).map(\.relativeFilename).joined(separator: " | "), item.note]))
        }
        return "\u{FEFF}" + lines.joined(separator: "\r\n") + "\r\n"
    }
}
