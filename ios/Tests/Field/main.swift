import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

func runFieldCoreChecks() {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let a = FieldCoordinate(latitude: 0, longitude: 0, altitude: nil, horizontalAccuracy: 8, sampledAt: now)
    let b = FieldCoordinate(latitude: 0, longitude: 0.001, altitude: 100, horizontalAccuracy: 9, sampledAt: now)
    precondition(abs(FieldMath.distance(a, b) - 111.195) < 0.1, "GPS distance must be measured in meters")
    precondition(FieldMath.distance(a, a) == 0)
    var east = a; east.longitude = 179.999
    var west = a; west.longitude = -179.999
    precondition(abs(FieldMath.distance(east, west) - 222.39) < 0.2, "Antimeridian should use the short distance")
    precondition(a.isFresh(at: now.addingTimeInterval(29)))
    precondition(!a.isFresh(at: now.addingTimeInterval(31)), "Old GPS must never be attached as a current photo location")
    precondition(!a.isFresh(at: now.addingTimeInterval(-6)), "A future GPS timestamp must not be treated as current")
    var inaccurate = a; inaccurate.horizontalAccuracy = 101
    precondition(!inaccurate.isFresh(at: now))
    precondition(FieldMath.photoIdentity("/sd/100CANON/A.CR3") == FieldMath.photoIdentity("/sd/100CANON/A.JPG?kind=display"))
    let cameraA = "http://192.168.1.2:8080"
    let cameraB = "http://192.168.1.3:8080"
    precondition(FieldMath.photoRecordIdentity(path: "/sd/100CANON/A.CR3", origin: cameraA) ==
        FieldMath.photoRecordIdentity(path: "/sd/100CANON/A.JPG", origin: cameraA + "/"), "One capture must retain one marker within the same camera endpoint")
    precondition(FieldMath.photoRecordIdentity(path: "/sd/100CANON/A.CR3", origin: cameraA) !=
        FieldMath.photoRecordIdentity(path: "/sd/100CANON/A.CR3", origin: cameraB), "Two endpoints with the same filename must not suppress each other's marker")
    precondition(FieldMath.photoRecordIdentity(path: "/sd/100CANON/A.CR3", origin: nil) == FieldMath.photoIdentity("/sd/100CANON/A.CR3"), "Legacy journals must keep their prior photo identity")

    var trip = FieldSession(name: "Rio & <mata> \"norte\"", startedAt: now, updatedAt: now)
    trip.points = [FieldTrackPoint(segmentID: UUID(), coordinate: a), FieldTrackPoint(segmentID: UUID(), coordinate: b)]
    trip.events = [FieldEvent(kind: .risk, severity: .high, timestamp: now, coordinate: a,
        note: "Atenção: água & pedras <soltas>\u{000B}", photoPath: nil, radiusMeters: 50, speciesName: nil, locationBasis: "manual"),
        FieldEvent(kind: .photo, severity: .information, timestamp: now, coordinate: nil,
        note: "Sem GPS", photoPath: "/foto.CR3", radiusMeters: nil, speciesName: nil, locationBasis: "recebimento")]
    let gpx = FieldMath.gpx(trip)
    precondition(gpx.contains("Rio &amp; &lt;mata&gt; &quot;norte&quot;"))
    precondition(gpx.components(separatedBy: "<trkseg>").count == 3, "Sampling gaps require separate GPX segments")
    precondition(gpx.components(separatedBy: "<wpt ").count == 2, "An event without GPS must not produce invented coordinates")
    precondition(XMLParser(data: Data(gpx.utf8)).parse(), "GPX must remain well-formed XML with escaped user notes")
    let encoded = try! JSONEncoder().encode(trip)
    let restored = try! JSONDecoder().decode(FieldSession.self, from: encoded)
    precondition(restored.events.count == 2 && restored.events[1].coordinate == nil)
    precondition(restored.points[0].segmentID != restored.points[1].segmentID)
    precondition(restored.events.allSatisfy { $0.attachments == nil }, "Journals without attachment keys must decode unchanged")
    precondition(restored.events.allSatisfy { $0.photoOrigin == nil }, "Journals from 2.1 without camera endpoint keys must decode unchanged")
    trip.events[1].photoOrigin = cameraA
    let clip = FieldAttachment(kind: .audio, createdAt: now, durationSeconds: 4.2,
        soundLabels: [FieldSoundLabel(identifier: "bird", confidence: 0.8, offsetSeconds: 1, durationSeconds: 2)])
    precondition(clip.hasSafeFilename)
    var tampered = clip; tampered.relativeFilename = "../../private.m4a"
    precondition(!tampered.hasSafeFilename, "Imported journal metadata must never select arbitrary local paths")
    tampered.relativeFilename = UUID().uuidString + ".m4a"
    precondition(!tampered.hasSafeFilename, "Attachment paths must agree with their own UUID")
    trip.events[0].attachments = [clip]
    let withMedia = try! JSONDecoder().decode(FieldSession.self, from: JSONEncoder().encode(trip))
    precondition(withMedia.events[0].attachments?.first == clip, "Media labels and association must survive journal persistence")
    precondition(withMedia.events[1].photoOrigin == cameraA, "The camera endpoint must survive journal persistence so a map marker opens the correct source")
    precondition(FieldMath.gpx(trip).contains(clip.relativeFilename), "GPX should retain a reference to attached media")
    var withClicks = trip
    withClicks.estimatedClicks = 37
    let clicked = try! JSONDecoder().decode(FieldSession.self, from: JSONEncoder().encode(withClicks))
    precondition(clicked.estimatedClicks == 37, "Estimated clicks are persisted separately from file events")
    precondition(restored.estimatedClicks == nil, "Old trails without click counts must remain unmeasured, not zero")
    print("Field journal: distance, GPS freshness, RAW/JPEG identity, GPX and click persistence passed")
}

runFieldCoreChecks()
