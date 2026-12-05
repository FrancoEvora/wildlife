import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
#if canImport(Compression)
import Compression
#endif

enum TrailFileError: LocalizedError {
    case invalid(String)
    var errorDescription: String? { if case .invalid(let message) = self { return message }; return nil }
}

enum TrailArchiveFormat: String, CaseIterable, Identifiable { case gpx, kml, kmz; var id: String { rawValue } }

enum TrailImporter {
    static let byteLimit = 10 * 1_024 * 1_024
    static func read(data: Data, fileName: String, now: Date = Date()) throws -> FieldSession {
        guard data.count <= byteLimit else { throw TrailFileError.invalid("O arquivo excede o limite de 10 MiB.") }
        let ext = (fileName as NSString).pathExtension.lowercased()
        guard ["gpx", "kml", "kmz"].contains(ext) else { throw TrailFileError.invalid("Escolha um arquivo GPX, KML ou KMZ.") }
        let xml = ext == "kmz" ? try TrailKMZ.unpack(data) : data
        guard let text = String(data: xml, encoding: .utf8), !text.uppercased().contains("<!DOCTYPE"), !text.uppercased().contains("<!ENTITY") else {
            throw TrailFileError.invalid("O arquivo deve ser XML UTF-8 sem entidades externas.")
        }
        let delegate = TrailXMLReader(kind: ext == "gpx" ? "gpx" : "kml", now: now)
        let parser = XMLParser(data: xml)
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        guard parser.parse(), delegate.failure == nil, delegate.rootMatches else {
            throw TrailFileError.invalid(delegate.failure ?? "O arquivo não contém um percurso GPX/KML válido.")
        }
        guard !delegate.points.isEmpty || !delegate.events.isEmpty else { throw TrailFileError.invalid("Nenhum ponto geográfico válido foi encontrado.") }
        var session = FieldSession(name: TrailManagement.cleanName(delegate.title) ?? String((fileName as NSString).deletingPathExtension.prefix(120)), startedAt: now, updatedAt: now)
        session.points = delegate.points; session.events = delegate.events
        session.importedSource = String(fileName.prefix(200))
        let dates = session.points.map { $0.coordinate.sampledAt } + session.events.map(\.timestamp)
        session.startedAt = dates.min() ?? now; session.endedAt = dates.max() ?? now
        var previous: FieldTrackPoint?
        for point in session.points {
            if let previous, previous.segmentID == point.segmentID { session.distanceMeters += FieldMath.distance(previous.coordinate, point.coordinate) }
            previous = point
        }
        return session
    }
}

private final class TrailXMLReader: NSObject, XMLParserDelegate {
    let kind: String, now: Date
    var points: [FieldTrackPoint] = [], events: [FieldEvent] = [], title = "", failure: String?, rootMatches = false
    private var stack: [String] = [], text = "", segment = UUID(), point: FieldCoordinate?, isWaypoint = false
    private var pointName = "", note = "", eventDate: Date?, kmlCoordinates: [FieldCoordinate] = [], kmlIsPoint = false
    private var documentTitle = "", seenRoot = false
    init(kind: String, now: Date) { self.kind = kind; self.now = now }
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributes: [String: String]) {
        let name = elementName.lowercased(); stack.append(name); text = ""
        if !seenRoot { seenRoot = true; rootMatches = name == kind }
        if stack.count > 32 { fail(parser, "O XML excede a profundidade permitida."); return }
        if kind == "gpx" {
            if name == "trkseg" || name == "rte" { segment = UUID() }
            if ["trkpt", "rtept", "wpt"].contains(name) {
                pointName = ""; note = ""; isWaypoint = name == "wpt"; eventDate = nil
                guard let lat = Double(attributes["lat"] ?? ""), let lon = Double(attributes["lon"] ?? "") else { point = nil; return }
                let coordinate = FieldCoordinate(latitude: lat, longitude: lon, altitude: nil, horizontalAccuracy: 0, sampledAt: now)
                point = coordinate.isValid ? coordinate : nil
            }
        } else {
            if name == "placemark" { pointName = ""; note = ""; kmlCoordinates = []; kmlIsPoint = false; eventDate = nil }
            if name == "linestring" { segment = UUID() }
            if name == "point" { kmlIsPoint = true }
        }
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard text.utf8.count + string.utf8.count <= TrailImporter.byteLimit else { fail(parser, "Texto XML excessivo."); return }
        text += string
    }
    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if let value = String(data: CDATABlock, encoding: .utf8) { self.parser(parser, foundCharacters: value) }
    }
    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let name = elementName.lowercased(), value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        defer { if !stack.isEmpty { stack.removeLast() }; text = "" }
        if kind == "gpx" {
            if name == "name" {
                if stack.contains("wpt") || stack.contains("trkpt") || stack.contains("rtept") { pointName = String(value.prefix(200)) }
                else if title.isEmpty { title = String(value.prefix(120)) }
            }
            if name == "desc" { note = String(value.prefix(4_000)) }
            if name == "ele", let elevation = Double(value), elevation.isFinite { point?.altitude = elevation }
            if name == "time", let date = Self.date(value) { point?.sampledAt = date; eventDate = date }
            if ["trkpt", "rtept", "wpt"].contains(name), let point {
                if isWaypoint { appendEvent(point) } else { points.append(FieldTrackPoint(segmentID: segment, coordinate: point)) }
                self.point = nil
            }
        } else {
            if name == "name" {
                if stack.contains("placemark") { pointName = String(value.prefix(200)) }
                else if title.isEmpty { title = String(value.prefix(120)) }
            }
            if name == "description" { note = String(value.prefix(4_000)) }
            if name == "when" { eventDate = Self.date(value) }
            if name == "coordinates" {
                let list = value.split(whereSeparator: { $0.isWhitespace })
                guard list.count <= 25_000 else { fail(parser, "Limite de 25.000 pontos excedido."); return }
                let coords = list.compactMap { raw -> FieldCoordinate? in
                    let parts = raw.split(separator: ",", omittingEmptySubsequences: false)
                    guard parts.count >= 2, let lon = Double(parts[0]), let lat = Double(parts[1]) else { return nil }
                    let altitude = parts.count > 2 ? Double(parts[2]) : nil
                    let result = FieldCoordinate(latitude: lat, longitude: lon, altitude: altitude?.isFinite == true ? altitude : nil, horizontalAccuracy: 0, sampledAt: eventDate ?? now)
                    return result.isValid ? result : nil
                }
                if stack.contains("linestring") { points += coords.map { FieldTrackPoint(segmentID: segment, coordinate: $0) } }
                else if stack.contains("point") { kmlCoordinates += coords }
            }
            if name == "placemark", kmlIsPoint, let p = kmlCoordinates.first { appendEvent(p) }
        }
        if points.count > 25_000 || events.count > 5_000 { fail(parser, "Limite de 25.000 pontos ou 5.000 registros excedido.") }
    }
    private func appendEvent(_ coordinate: FieldCoordinate) {
        events.append(FieldEvent(kind: .note, severity: .information, timestamp: eventDate ?? coordinate.sampledAt,
            coordinate: coordinate, note: [pointName, note].filter { !$0.isEmpty }.joined(separator: " · "), photoPath: nil,
            radiusMeters: nil, speciesName: nil, locationBasis: "Coordenada importada; precisão e horário não verificados"))
    }
    private func fail(_ parser: XMLParser, _ message: String) { failure = message; parser.abortParsing() }
    private static func date(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        if let value = formatter.date(from: text) { return value }
        formatter.formatOptions.insert(.withFractionalSeconds)
        return formatter.date(from: text)
    }
}

// A bounded ZIP reader for a KML document only. No files are extracted and no network links followed.
enum TrailKMZ {
    private static func u16(_ data: Data, _ i: Int) -> Int { Int(data[i]) | Int(data[i + 1]) << 8 }
    private static func u32(_ data: Data, _ i: Int) -> Int { u16(data, i) | u16(data, i + 2) << 16 }
    static func unpack(_ data: Data) throws -> Data {
        func invalid() -> TrailFileError { .invalid("KMZ inválido, protegido ou maior que o limite permitido.") }
        guard data.count >= 22 else { throw invalid() }
        var end: Int?
        for offset in stride(from: data.count - 22, through: max(0, data.count - 65_557), by: -1) {
            if u32(data, offset) == 0x06054b50, offset + 22 + u16(data, offset + 20) == data.count { end = offset; break }
        }
        guard let end, u16(data, end + 4) == 0, u16(data, end + 6) == 0,
              u16(data, end + 8) == u16(data, end + 10), u16(data, end + 10) <= 1_000 else { throw invalid() }
        let count = u16(data, end + 10), size = u32(data, end + 12)
        var cursor = u32(data, end + 16)
        guard cursor >= 0, size >= 0, cursor + size <= end else { throw invalid() }
        var candidates: [(name: String, flags: Int, method: Int, crc: UInt32, compressed: Int, length: Int, offset: Int)] = []
        for _ in 0..<count {
            guard cursor + 46 <= end, u32(data, cursor) == 0x02014b50 else { throw invalid() }
            let nameLength = u16(data, cursor + 28), extra = u16(data, cursor + 30), comment = u16(data, cursor + 32)
            guard cursor + 46 + nameLength + extra + comment <= end else { throw invalid() }
            let name = String(data: data.subdata(in: cursor + 46 ..< cursor + 46 + nameLength), encoding: .utf8) ?? ""
            if name.lowercased().hasSuffix(".kml") {
                candidates.append((name, u16(data, cursor + 8), u16(data, cursor + 10), UInt32(u32(data, cursor + 16)), u32(data, cursor + 20), u32(data, cursor + 24), u32(data, cursor + 42)))
            }
            cursor += 46 + nameLength + extra + comment
        }
        guard let file = candidates.first(where: { $0.name.lowercased() == "doc.kml" }) ?? candidates.first,
              file.flags & 1 == 0, [0, 8].contains(file.method), file.length > 0, file.length <= TrailImporter.byteLimit,
              file.compressed > 0, file.compressed <= TrailImporter.byteLimit,
              file.offset >= 0, file.offset + 30 < data.count, u32(data, file.offset) == 0x04034b50 else { throw invalid() }
        let start = file.offset + 30 + u16(data, file.offset + 26) + u16(data, file.offset + 28)
        guard start >= 0, start + file.compressed <= data.count else { throw invalid() }
        let source = data.subdata(in: start ..< start + file.compressed)
        let decoded: Data
        if file.method == 0 { decoded = source }
        else {
            #if canImport(Compression)
            var output = Data(count: file.length + 1)
            let outputCapacity = output.count
            let n = output.withUnsafeMutableBytes { destination in
                source.withUnsafeBytes { input in
                    compression_decode_buffer(destination.baseAddress!.assumingMemoryBound(to: UInt8.self), outputCapacity,
                        input.baseAddress!.assumingMemoryBound(to: UInt8.self), source.count, nil, COMPRESSION_ZLIB)
                }
            }
            guard n == file.length else { throw invalid() }; output.count = n; decoded = output
            #else
            throw TrailFileError.invalid("Descompressão de KMZ indisponível neste ambiente.")
            #endif
        }
        guard decoded.count == file.length, crc32(decoded) == file.crc else { throw invalid() }
        return decoded
    }
    static func pack(kml: String) -> Data {
        let bytes = Data(kml.utf8), name = Data("doc.kml".utf8), crc = crc32(bytes)
        var result = Data()
        func add(_ value: UInt32, _ count: Int) { for n in 0..<count { result.append(UInt8((value >> (8 * n)) & 255)) } }
        add(0x04034b50, 4); add(20, 2); add(0, 2); add(0, 2); add(0, 2); add(0, 2); add(crc, 4)
        add(UInt32(bytes.count), 4); add(UInt32(bytes.count), 4); add(UInt32(name.count), 2); add(0, 2)
        result.append(name); result.append(bytes)
        let centralStart = result.count
        add(0x02014b50, 4); add(20, 2); add(20, 2); add(0, 2); add(0, 2); add(0, 2); add(0, 2)
        add(crc, 4); add(UInt32(bytes.count), 4); add(UInt32(bytes.count), 4); add(UInt32(name.count), 2)
        add(0, 2); add(0, 2); add(0, 2); add(0, 2); add(0, 4); add(0, 4); result.append(name)
        let centralLength = result.count - centralStart
        add(0x06054b50, 4); add(0, 2); add(0, 2); add(1, 2); add(1, 2)
        add(UInt32(centralLength), 4); add(UInt32(centralStart), 4); add(0, 2)
        return result
    }
    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xffffffff
        for byte in data { crc ^= UInt32(byte); for _ in 0..<8 { crc = (crc >> 1) ^ ((crc & 1) == 0 ? 0 : 0xedb88320) } }
        return crc ^ 0xffffffff
    }
}
