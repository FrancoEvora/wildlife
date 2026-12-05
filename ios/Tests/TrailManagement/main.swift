import Foundation

func expectFailure(_ body: () throws -> Void) {
    do { try body(); preconditionFailure("Expected rejected import") } catch { }
}
let now = Date(timeIntervalSince1970: 1_700_000_000)
let a = FieldCoordinate(latitude: -23.5, longitude: -46.6, altitude: 700, horizontalAccuracy: 5, sampledAt: now)
let b = FieldCoordinate(latitude: -23.501, longitude: -46.601, altitude: 705, horizontalAccuracy: 5, sampledAt: now.addingTimeInterval(10))
var session = FieldSession(name: "Mata & Rio", startedAt: now, updatedAt: now.addingTimeInterval(60))
let segmentA = UUID(), segmentB = UUID()
session.points = [FieldTrackPoint(segmentID: segmentA, coordinate: a), FieldTrackPoint(segmentID: segmentA, coordinate: b), FieldTrackPoint(segmentID: segmentB, coordinate: a)]
session.events = [FieldEvent(kind: .risk, severity: .high, timestamp: now, coordinate: b, note: "Ponte <danificada>", photoPath: nil, radiusMeters: 250, speciesName: nil, locationBasis: "Manual")]

precondition(TrailManagement.cleanName("  \n Mata\t ") == "Mata")
precondition(TrailManagement.cleanName("  ") == nil)
precondition(TrailManagement.cleanName(String(repeating: "a", count: 130))?.count == 120)
let original = session.summary
var farther = original; farther.id = UUID(); farther.name = "Outra"; farther.distanceMeters = 5_000
precondition(TrailManagement.filtered([original, farther], search: "mata", sort: .distance).map(\.id) == [original.id])
precondition(TrailManagement.filtered([original, farther], search: "", sort: .distance).first?.id == farther.id)
precondition(TrailManagement.duration(original) == 10)
let profile = TrailManagement.elevationProfile(session)
precondition(profile.count == 3)
precondition(profile[1].distance == profile[2].distance, "Elevation must not bridge disconnected segments")
precondition(TrailManagement.nearbyRisks(in: [session, session], position: a, at: now).count == 1, "Duplicate diary should not duplicate warnings")
var inaccurate = a; inaccurate.horizontalAccuracy = 75
precondition(TrailManagement.nearbyRisks(in: [session], position: inaccurate, at: now).isEmpty)
precondition(TrailManagement.nearbyRisks(in: [session], position: a, at: now.addingTimeInterval(40)).isEmpty)
var east = a; east.longitude += 0.01
precondition(abs(TrailManagement.bearing(from: a, to: east) - 90) < 0.1)

let gpx = Data(FieldMath.gpx(session).utf8)
let restored = try! TrailImporter.read(data: gpx, fileName: "track.gpx", now: now)
precondition(restored.id != session.id && restored.name == session.name)
precondition(restored.points.count == 3 && restored.events.count == 1)
precondition(Set(restored.points.map(\.segmentID)).count == 2)
precondition(abs(restored.distanceMeters - FieldMath.distance(a, b)) < 0.1)
precondition(restored.events[0].photoPath == nil, "Imported notes cannot forge local photo identities")
precondition(restored.events[0].locationBasis.contains("importada"))
let kml = TrailManagement.kml(session)
let fromKML = try! TrailImporter.read(data: Data(kml.utf8), fileName: "track.kml", now: now)
precondition(fromKML.points.count == 3 && fromKML.events.count == 1)
precondition(Set(fromKML.points.map(\.segmentID)).count == 2)
precondition(fromKML.events[0].note.contains("Ponte <danificada>"))
precondition(TrailKMZ.crc32(Data("123456789".utf8)) == 0xcbf43926)
let kmz = TrailKMZ.pack(kml: kml)
precondition(try! TrailKMZ.unpack(kmz) == Data(kml.utf8))
precondition((try! TrailImporter.read(data: kmz, fileName: "route.kmz", now: now)).points.count == 3)
var corrupt = kmz; corrupt[40] ^= 1
expectFailure { _ = try TrailKMZ.unpack(corrupt) }
expectFailure { _ = try TrailImporter.read(data: Data("<!DOCTYPE a [<!ENTITY x SYSTEM 'http://example.com'>]><gpx/>".utf8), fileName: "evil.gpx") }
expectFailure { _ = try TrailImporter.read(data: Data("<wrong/>".utf8), fileName: "wrong.gpx") }
expectFailure { _ = try TrailImporter.read(data: Data("<gpx><wpt lat='91' lon='0'/></gpx>".utf8), fileName: "wrong.gpx") }
expectFailure { _ = try TrailImporter.read(data: Data(repeating: 1, count: TrailImporter.byteLimit + 1), fileName: "big.gpx") }
expectFailure { _ = try TrailImporter.read(data: Data("<gpx/>".utf8), fileName: "wrong.txt") }
expectFailure { _ = try TrailKMZ.unpack(Data(repeating: 0, count: 22)) }
var dateline = session
var p1 = a; p1.longitude = 179.99
var p2 = b; p2.longitude = -179.99
let lineID = UUID()
dateline.points = [FieldTrackPoint(segmentID: lineID, coordinate: p1), FieldTrackPoint(segmentID: lineID, coordinate: p2)]
let projected = TrailManagement.project(dateline)[0]
precondition(abs(projected[1].x - projected[0].x) < 0.03, "Date line crossings must remain local")
print("Trail management: names, sorting, GPS risk bounds, segments, GPX/KML/KMZ, CRC, malicious XML and offline projection passed")

#if canImport(Compression)
let deflated = Data(base64Encoded: "UEsDBBQAAAAIAMe0hF3AkYlcdQAAAKUAAAAHAAAAZG9jLmttbLPJzs2xs3HJTy7NTc0rsbPJS8xNtXPOzy0oSi0uTk2x0QcL2ATkJCan5iYWZdvZ+GTmpQaXFGXmpdvZJOfnF6Vk5iWWpBbb6ZqY6Znp6BoZ65nqmBsYKID5BoYQESBtbmBoo4+swUYf2Sh9JCv0Ee7RB7kPAFBLAQIUAxQAAAAIAMe0hF3AkYlcdQAAAKUAAAAHAAAAAAAAAAAAAACAAQAAAABkb2Mua21sUEsFBgAAAAABAAEANQAAAJoAAAAAAA==")!
precondition((try! TrailImporter.read(data: deflated, fileName: "deflated.kmz", now: now)).points.count == 2)
#endif
