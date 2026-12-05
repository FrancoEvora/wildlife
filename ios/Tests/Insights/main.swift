import Foundation

func check(_ value: @autoclosure () -> Bool, _ reason: String) { precondition(value(), reason) }
var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(secondsFromGMT: 0)!
let start = calendar.date(from: DateComponents(year: 2026, month: 3, day: 20, hour: 12))!
let coordinate = FieldCoordinate(latitude: -23.5, longitude: -46.6, altitude: 700, horizontalAccuracy: 5, sampledAt: start)
var sighting = SpeciesIdentification(photo: "A.JPG", scientificName: "Ramphastos toco", commonName: "Tucano-toco", taxonKey: nil, confirmedByUser: true, note: "observado")
sighting.observedAt = start; sighting.coordinate = coordinate
check(sighting.exportCopy(includeCoordinates: true).coordinate == nil, "Older/new sensitive observations protect coordinates by default")
sighting.hideLocationOnExport = false
check(sighting.exportCopy(includeCoordinates: false).coordinate == nil, "Global private export removes coordinates even for a public record")
check(sighting.exportCopy(includeCoordinates: true).coordinate != nil, "Explicitly unprotected coordinates can be included on request")
let legacy = "{\"id\":\"7A8C7367-5262-4DB4-9F82-DB01546B83D1\",\"createdAt\":0,\"photo\":\"A.JPG\",\"scientificName\":\"Ramphastos toco\",\"commonName\":\"Tucano\",\"confirmedByUser\":false,\"note\":\"old\"}"
let restored = try! JSONDecoder().decode(SpeciesIdentification.self, from: Data(legacy.utf8))
check(restored.habitat == nil && restored.attachments == nil && restored.protectsLocation, "Pre-3.0 species notebooks retain backward compatibility")
let encoder = JSONEncoder(); let roundTrip = try! JSONDecoder().decode(SpeciesIdentification.self, from: encoder.encode(sighting))
check(roundTrip.coordinate?.latitude == coordinate.latitude && roundTrip.observedAt == start, "Observation metadata survives save/reload")
let csv = SpeciesExport.csv([sighting])
check(!csv.contains("-23.500000"), "Default CSV never includes the precise coordinates")
check(SpeciesExport.csv([sighting], includeCoordinates: true).contains("-23.500000"), "Explicit coordinates are present in export")
check(WildlifeCSV.cell("=IMPORTXML(1)").hasPrefix("\"'="), "Spreadsheet formulas are neutralized")
check(WildlifeCSV.cell("name\"quoted").contains("\"\""), "CSV quotes are escaped")

let segment = UUID()
var session = FieldSession(name: "Mata", startedAt: start, updatedAt: start)
var p2 = coordinate; p2.sampledAt = start.addingTimeInterval(30)
var p3 = coordinate; p3.sampledAt = start.addingTimeInterval(600)
session.points = [FieldTrackPoint(segmentID: segment, coordinate: coordinate), FieldTrackPoint(segmentID: segment, coordinate: p2), FieldTrackPoint(segmentID: segment, coordinate: p3)]
session.events = [FieldEvent(kind: .photo, severity: .information, timestamp: start, coordinate: coordinate, note: "", photoPath: "A.JPG", radiusMeters: nil, speciesName: nil, locationBasis: "recebimento")]
session.distanceMeters = 1234
let report = FieldReport.build(sessions: [session], identifications: [sighting], year: 2026, calendar: calendar)
check(report.trips == 1 && report.photos == 1 && report.months[2].photos == 1, "Report groups actual records into their trip month")
check(report.gpsSeconds == 30, "Missing GPS intervals are not counted as continuous recording time")
check(report.confirmedObservations == 1 && report.namedSpecies == 1, "Confirmed identifications are counted separately")
check(report.hours[12] == 1 && report.hours.reduce(0, +) == 1, "Hour histogram uses declared calendar")
check(FieldReport.build(sessions: [session], identifications: [sighting], year: 2025, calendar: calendar).trips == 0, "Other years are excluded")
let advice = PhotographyAdvisor.advice(subject: .night, focalMM: 400, crop: 1.6, tripod: false, iso: 6400, whitePercent: 3, blackPercent: 10)
check(advice.profile == "Noturna" && advice.paragraphs.contains(where: { $0.contains("apoio") }), "Night recommendation exposes its support requirement")
var imported = session; imported.id = UUID(); imported.importedSource = "GPX"
let excludingImports = FieldReport.build(sessions: [session, imported], identifications: [], year: 2026, calendar: calendar)
check(excludingImports.trips == 1 && excludingImports.importedRoutes == 1 && excludingImports.photos == 1, "Imported copies must not inflate observed activity")
print("Field insights: legacy migration, privacy, CSV escaping, report dates, GPS gaps and contextual advice passed")
