import Foundation

enum FieldEventKind: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case photo, sighting, safety, risk, rest, note
    var id: String { rawValue }
    var title: String {
        switch self {
        case .photo: return "Foto"
        case .sighting: return "Avistamento"
        case .safety: return "Segurança"
        case .risk: return "Área de risco"
        case .rest: return "Apoio / descanso"
        case .note: return "Anotação"
        }
    }
    var symbol: String {
        switch self {
        case .photo: return "camera.fill"
        case .sighting: return "binoculars.fill"
        case .safety: return "shield.lefthalf.filled"
        case .risk: return "exclamationmark.triangle.fill"
        case .rest: return "tent.fill"
        case .note: return "note.text"
        }
    }
    static var manualCases: [FieldEventKind] { allCases.filter { $0 != .photo } }
}

enum FieldSeverity: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case information, attention, high
    var id: String { rawValue }
    var title: String {
        switch self {
        case .information: return "Informativo"
        case .attention: return "Atenção"
        case .high: return "Risco alto"
        }
    }
}

struct FieldCoordinate: Codable, Hashable, Sendable {
    var latitude: Double
    var longitude: Double
    var altitude: Double?
    var horizontalAccuracy: Double
    var sampledAt: Date

    var isValid: Bool {
        latitude.isFinite && longitude.isFinite && horizontalAccuracy.isFinite &&
        (-90...90).contains(latitude) && (-180...180).contains(longitude) && horizontalAccuracy >= 0
    }
    func isFresh(at date: Date, maximumAge: TimeInterval = 30) -> Bool {
        let age = date.timeIntervalSince(sampledAt)
        return isValid && horizontalAccuracy <= 100 && age >= -5 && age <= maximumAge
    }
}

struct FieldTrackPoint: Codable, Identifiable, Sendable {
    var id = UUID()
    var segmentID: UUID
    var coordinate: FieldCoordinate
}

struct FieldEvent: Codable, Identifiable, Sendable {
    var id = UUID()
    var kind: FieldEventKind
    var severity: FieldSeverity
    var timestamp: Date
    var coordinate: FieldCoordinate?
    var note: String
    var photoPath: String?
    var radiusMeters: Double?
    var speciesName: String?
    // Photo timestamps are phone receipt times, not exposure times.
    var locationBasis: String
    // Optional so journals written before 2.1 continue to decode unchanged.
    var attachments: [FieldAttachment]? = nil
    // Optional for older journals. Identifies the camera endpoint that announced this file.
    var photoOrigin: String? = nil
}

struct FieldSession: Codable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    var startedAt: Date
    var updatedAt: Date
    var endedAt: Date?
    var wasRecording = false
    var interruptionRecovered = false
    var distanceMeters: Double = 0
    var points: [FieldTrackPoint] = []
    var events: [FieldEvent] = []
    // Optional preserves decoding of locally recorded journals from earlier versions.
    var importedSource: String? = nil
    // Estimated frames from drops in recordable shots, never physical shutter button presses.
    var estimatedClicks: Int? = nil

    var summary: FieldSessionSummary {
        FieldSessionSummary(id: id, name: name, startedAt: startedAt, updatedAt: updatedAt,
                            endedAt: endedAt, distanceMeters: distanceMeters, points: points.count,
                            photos: events.filter { $0.kind == .photo }.count,
                            occurrences: events.filter { $0.kind != .photo }.count,
                            recordedDurationSeconds: FieldMath.recordedDuration(points), estimatedClicks: estimatedClicks)
    }
}

struct FieldSessionSummary: Codable, Identifiable, Sendable {
    var id: UUID
    var name: String
    var startedAt: Date
    var updatedAt: Date
    var endedAt: Date?
    var distanceMeters: Double
    var points: Int
    var photos: Int
    var occurrences: Int
    var recordedDurationSeconds: Double? = nil
    var estimatedClicks: Int? = nil
}

enum FieldMath {
    static func recordedDuration(_ points: [FieldTrackPoint]) -> TimeInterval {
        var total = 0.0
        for index in points.indices.dropFirst() {
            let previous = points[index - 1], current = points[index]
            guard previous.segmentID == current.segmentID else { continue }
            let seconds = current.coordinate.sampledAt.timeIntervalSince(previous.coordinate.sampledAt)
            if seconds.isFinite && seconds > 0 { total += seconds }
        }
        return total
    }

    static func distance(_ a: FieldCoordinate, _ b: FieldCoordinate) -> Double {
        guard a.isValid, b.isValid else { return 0 }
        let radians = Double.pi / 180
        let lat1 = a.latitude * radians, lat2 = b.latitude * radians
        let dLat = (b.latitude - a.latitude) * radians
        let dLon = (b.longitude - a.longitude) * radians
        let h = pow(sin(dLat / 2), 2) + cos(lat1) * cos(lat2) * pow(sin(dLon / 2), 2)
        return 6_371_000 * 2 * asin(sqrt(min(1, max(0, h))))
    }

    static func xml(_ value: String) -> String {
        let valid = value.unicodeScalars.filter {
            let v = $0.value
            return v == 9 || v == 10 || v == 13 || (0x20...0xD7FF).contains(v) ||
                (0xE000...0xFFFD).contains(v) || (0x10000...0x10FFFF).contains(v)
        }.map { String($0) }.joined()
        return valid.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    static func photoIdentity(_ path: String) -> String {
        // RAW + JPEG of the same capture share a marker.
        let plain = path.components(separatedBy: "?").first ?? path
        return (plain as NSString).deletingPathExtension.lowercased()
    }

    static func photoRecordIdentity(path: String, origin: String?) -> String {
        let file = photoIdentity(path)
        let endpoint = (origin ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
        return endpoint.isEmpty ? file : endpoint + "|" + file
    }

    static func gpx(_ session: FieldSession) -> String {
        let dates = ISO8601DateFormatter()
        func number(_ n: Double) -> String { String(format: "%.7f", locale: Locale(identifier: "en_US_POSIX"), n) }
        func stamp(_ date: Date) -> String { dates.string(from: date) }
        var lines = ["<?xml version=\"1.0\" encoding=\"UTF-8\"?>",
                     "<gpx version=\"1.1\" creator=\"Wildlife\" xmlns=\"http://www.topografix.com/GPX/1/1\">",
                     "<metadata><name>\(xml(session.name))</name><desc>Locais de fotos associados ao recebimento no iPhone; não são coordenadas medidas na exposição.</desc><time>\(stamp(session.startedAt))</time></metadata>"]
        for event in session.events {
            guard let p = event.coordinate, p.isValid else { continue }
            let radius = event.radiusMeters.map { "Raio de atenção: \(Int($0)) m" } ?? ""
            let media = (event.attachments ?? []).map { $0.relativeFilename }.joined(separator: ", ")
            let details = [event.note, event.speciesName ?? "", event.photoPath ?? "", media, event.locationBasis,
                           event.severity.title, radius,
                           "Precisão GPS ±\(Int(p.horizontalAccuracy.rounded())) m",
                           "GPS em \(stamp(p.sampledAt))"].filter { !$0.isEmpty }.joined(separator: " · ")
            lines.append("<wpt lat=\"\(number(p.latitude))\" lon=\"\(number(p.longitude))\">")
            if let altitude = p.altitude, altitude.isFinite { lines.append("<ele>\(number(altitude))</ele>") }
            lines.append("<time>\(stamp(event.timestamp))</time><name>\(xml(event.kind.title))</name><desc>\(xml(details))</desc><type>\(xml(event.kind.rawValue))</type></wpt>")
        }
        if !session.points.isEmpty {
            lines.append("<trk><name>\(xml(session.name))</name>")
            var segment: UUID?
            for point in session.points where point.coordinate.isValid {
                if segment != point.segmentID {
                    if segment != nil { lines.append("</trkseg>") }
                    lines.append("<trkseg>")
                    segment = point.segmentID
                }
                let p = point.coordinate
                lines.append("<trkpt lat=\"\(number(p.latitude))\" lon=\"\(number(p.longitude))\">")
                if let altitude = p.altitude, altitude.isFinite { lines.append("<ele>\(number(altitude))</ele>") }
                lines.append("<time>\(stamp(p.sampledAt))</time></trkpt>")
            }
            if segment != nil { lines.append("</trkseg>") }
            lines.append("</trk>")
        }
        lines.append("</gpx>")
        return lines.joined(separator: "\n")
    }
}
