import Foundation

enum TrailSort: String, CaseIterable, Identifiable {
    case newest = "Mais recentes", name = "Nome", distance = "Distância", duration = "Duração"
    var id: String { rawValue }
}

enum TrailManagement {
    static func cleanName(_ name: String) -> String? {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .controlCharacters).joined(separator: " ")
        guard !value.isEmpty else { return nil }
        return String(value.prefix(120))
    }
    static func duration(_ summary: FieldSessionSummary) -> TimeInterval {
        if let seconds = summary.recordedDurationSeconds, seconds.isFinite { return max(0, seconds) }
        return max(0, (summary.endedAt ?? summary.updatedAt).timeIntervalSince(summary.startedAt))
    }
    static func filtered(_ items: [FieldSessionSummary], search: String, sort: TrailSort) -> [FieldSessionSummary] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return items.filter { query.isEmpty || $0.name.localizedStandardContains(query) }.sorted { a, b in
            switch sort {
            case .newest: if a.startedAt != b.startedAt { return a.startedAt > b.startedAt }
            case .name:
                let c = a.name.localizedStandardCompare(b.name)
                if c != .orderedSame { return c == .orderedAscending }
            case .distance: if a.distanceMeters != b.distanceMeters { return a.distanceMeters > b.distanceMeters }
            case .duration: if duration(a) != duration(b) { return duration(a) > duration(b) }
            }
            return a.id.uuidString < b.id.uuidString
        }
    }
    static func bearing(from a: FieldCoordinate, to b: FieldCoordinate) -> Double {
        let r = Double.pi / 180
        let d = (b.longitude - a.longitude) * r
        let y = sin(d) * cos(b.latitude * r)
        let x = cos(a.latitude * r) * sin(b.latitude * r) - sin(a.latitude * r) * cos(b.latitude * r) * cos(d)
        return (atan2(y, x) / r + 360).truncatingRemainder(dividingBy: 360)
    }
    static func nearbyRisks(in sessions: [FieldSession], position: FieldCoordinate?, at date: Date) -> [TrailRiskDistance] {
        guard let position, position.isFresh(at: date), position.horizontalAccuracy <= 50 else { return [] }
        var seen = Set<UUID>()
        return sessions.flatMap(\.events).filter {
            ($0.kind == .risk || $0.kind == .safety) && seen.insert($0.id).inserted
        }.compactMap { event -> TrailRiskDistance? in
            guard let coordinate = event.coordinate, coordinate.isValid else { return nil }
            let distance = FieldMath.distance(position, coordinate)
            let radius = min(1_000, max(25, event.radiusMeters ?? 50))
            guard distance <= radius + position.horizontalAccuracy else { return nil }
            return TrailRiskDistance(event: event, distance: distance, radius: radius)
        }.sorted { $0.distance < $1.distance }
    }
    static func elevationProfile(_ session: FieldSession) -> [TrailElevationSample] {
        var result: [TrailElevationSample] = [], distance = 0.0
        var previous: FieldTrackPoint?
        for point in session.points where point.coordinate.isValid {
            if let previous, previous.segmentID == point.segmentID {
                distance += FieldMath.distance(previous.coordinate, point.coordinate)
            }
            if let altitude = point.coordinate.altitude, altitude.isFinite {
                result.append(TrailElevationSample(id: point.id, segmentID: point.segmentID, distance: distance, altitude: altitude))
            }
            previous = point
        }
        return result
    }
    // Longitude unwrapping avoids drawing a world-spanning route at the date line.
    static func project(_ session: FieldSession) -> [[TrailProjectedPoint]] {
        let points = session.points.filter { $0.coordinate.isValid }
        guard let first = points.first else { return [] }
        let lat = first.coordinate.latitude * .pi / 180
        var result: [[TrailProjectedPoint]] = [], segment: UUID?
        for point in points {
            if point.segmentID != segment { result.append([]); segment = point.segmentID }
            var lon = point.coordinate.longitude - first.coordinate.longitude
            if lon > 180 { lon -= 360 }; if lon < -180 { lon += 360 }
            result[result.count - 1].append(TrailProjectedPoint(
                x: lon * cos(lat), y: -(point.coordinate.latitude - first.coordinate.latitude)))
        }
        return result
    }
    static func kml(_ session: FieldSession) -> String {
        func n(_ value: Double) -> String { String(format: "%.7f", locale: Locale(identifier: "en_US_POSIX"), value) }
        func coordinates(_ p: FieldCoordinate) -> String { "\(n(p.longitude)),\(n(p.latitude)),\(n(p.altitude ?? 0))" }
        var result = ["<?xml version=\"1.0\" encoding=\"UTF-8\"?>", "<kml xmlns=\"http://www.opengis.net/kml/2.2\"><Document><name>\(FieldMath.xml(session.name))</name>"]
        var segment: UUID?, values: [String] = []
        func flush() {
            guard !values.isEmpty else { return }
            result.append("<Placemark><name>Trecho</name><LineString><tessellate>1</tessellate><coordinates>\(values.joined(separator: " "))</coordinates></LineString></Placemark>")
            values = []
        }
        for point in session.points where point.coordinate.isValid {
            if segment != point.segmentID { flush(); segment = point.segmentID }
            values.append(coordinates(point.coordinate))
        }
        flush()
        for event in session.events {
            guard let p = event.coordinate, p.isValid else { continue }
            let description = [event.note, event.speciesName ?? "", event.locationBasis].filter { !$0.isEmpty }.joined(separator: " · ")
            result.append("<Placemark><name>\(FieldMath.xml(event.kind.title))</name><description>\(FieldMath.xml(description))</description><TimeStamp><when>\(ISO8601DateFormatter().string(from: event.timestamp))</when></TimeStamp><Point><coordinates>\(coordinates(p))</coordinates></Point></Placemark>")
        }
        result.append("</Document></kml>")
        return result.joined(separator: "\n")
    }
}
struct TrailRiskDistance: Identifiable {
    var event: FieldEvent; var distance: Double; var radius: Double
    var id: UUID { event.id }
}
struct TrailElevationSample: Identifiable { var id: UUID; var segmentID: UUID; var distance: Double; var altitude: Double }
struct TrailProjectedPoint { var x: Double; var y: Double }
