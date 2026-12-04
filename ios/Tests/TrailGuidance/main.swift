import Foundation

let epoch = Date(timeIntervalSince1970: 1_700_000_000)
func fix(_ latitude: Double, _ longitude: Double, seconds: Double = 0, accuracy: Double = 8) -> FieldCoordinate {
    FieldCoordinate(latitude: latitude, longitude: longitude, altitude: nil,
                    horizontalAccuracy: accuracy, sampledAt: epoch.addingTimeInterval(seconds))
}
func session(_ groups: [[FieldCoordinate]]) -> FieldSession {
    var result = FieldSession(name: "Trilha de verificação", startedAt: epoch, updatedAt: epoch)
    result.points = groups.flatMap { coordinates in
        let id = UUID()
        return coordinates.map { FieldTrackPoint(segmentID: id, coordinate: $0) }
    }
    return result
}
let a = fix(0, 0), b = fix(0, 0.001), c = fix(0, 0.002), d = fix(0, 0.003)
let source = session([[a, b, c]])
let forward = TrailRoute(session: source, direction: .forward)
let reverse = TrailRoute(session: source, direction: .reverse)
precondition(abs(forward.lengthMeters - 222.39) < 0.3)
precondition(reverse.segments.first?.first.longitude == c.longitude)
precondition(reverse.segments.last?.last.longitude == a.longitude)
precondition(abs(reverse.lengthMeters - forward.lengthMeters) < 0.001)
precondition(source.points.first?.coordinate.longitude == a.longitude, "Building a reverse route must not mutate the saved source")
precondition(abs(TrailGeometry.bearing(from: a, to: b)! - 90) < 0.001)
precondition(TrailGeometry.cardinal(90) == "L" && TrailGeometry.cardinal(315) == "NO")

var progress = TrailGuidanceProgress(route: forward)
progress.update(fix(0, 0.001), at: epoch)
precondition(!progress.hasJoinedSegment, "Starting in the middle cannot silently skip the first part")
progress.update(fix(0, 0, seconds: 10), at: epoch.addingTimeInterval(10))
precondition(progress.hasJoinedSegment)
for (index, longitude) in [0.0005, 0.001, 0.0015, 0.002].enumerated() {
    let time = Double((index + 2) * 10)
    progress.update(fix(0, longitude, seconds: time), at: epoch.addingTimeInterval(time))
}
precondition(progress.isComplete && progress.remainingMeters == 0)

let separated = TrailRoute(session: session([[a, b], [c, d]]), direction: .forward)
precondition(separated.segments.count == 2)
precondition(abs(separated.lengthMeters - 222.39) < 0.3, "Distance must exclude unrecorded gaps")
var gapProgress = TrailGuidanceProgress(route: separated)
gapProgress.update(a, at: epoch)
gapProgress.update(fix(0, 0.0005, seconds: 10), at: epoch.addingTimeInterval(10))
gapProgress.update(fix(0, 0.001, seconds: 20), at: epoch.addingTimeInterval(20))
precondition(gapProgress.awaitsNextSegment && gapProgress.segmentIndex == 0)
gapProgress.update(fix(0, 0.002, seconds: 30), at: epoch.addingTimeInterval(30))
precondition(gapProgress.awaitsNextSegment, "Crossing an unrecorded gap always requires explicit continuation")
gapProgress.continueToNextSegment()
precondition(gapProgress.segmentIndex == 1 && !gapProgress.hasJoinedSegment)
gapProgress.update(fix(0, 0.002, seconds: 40), at: epoch.addingTimeInterval(40))
precondition(gapProgress.hasJoinedSegment)

let loop = TrailRoute(session: session([[a, b, fix(0.001, 0.001), fix(0.001, 0), a]]), direction: .forward)
var loopProgress = TrailGuidanceProgress(route: loop)
loopProgress.update(a, at: epoch)
loopProgress.update(fix(0, 0, seconds: 5), at: epoch.addingTimeInterval(5))
precondition(!loopProgress.isComplete && loopProgress.metersAlongSegment == 0,
             "A loop cannot finish while standing at its start/finish crossing")
loopProgress.update(fix(0, 0.00004, seconds: 10), at: epoch.addingTimeInterval(10))
precondition(loopProgress.metersAlongSegment < 15, "Search must remain near current progress, not jump to a later crossing")

var stale = TrailGuidanceProgress(route: forward)
stale.update(a, at: epoch.addingTimeInterval(31))
precondition(!stale.hasJoinedSegment)
stale.update(fix(0, 0, accuracy: 36), at: epoch)
precondition(!stale.hasJoinedSegment, "Guidance needs a tighter GPS accuracy than diary recording")
stale.update(a, at: epoch)
stale.update(fix(0.001, 0.0005, seconds: 10), at: epoch.addingTimeInterval(10))
precondition(stale.isOffRoute(accuracy: 8) && stale.metersAlongSegment == 0)

var jump = TrailGuidanceProgress(route: TrailRoute(session: session([[a, b]]), direction: .forward))
jump.update(fix(0, 0, accuracy: 5), at: epoch)
jump.update(fix(0, 0.001, seconds: 1, accuracy: 5), at: epoch.addingTimeInterval(1))
precondition(jump.gpsJumpRejected && jump.metersAlongSegment == 0 && !jump.isComplete,
             "A 100 m GPS jump in one second must not complete a short route")
jump.update(fix(0, 0.00004, seconds: 2, accuracy: 5), at: epoch.addingTimeInterval(2))
precondition(!jump.gpsJumpRejected && jump.metersAlongSegment < 10,
             "Rejected GPS must not replace the last accepted position")

let deduped = TrailRoute(session: session([[a, a, b]]), direction: .forward)
precondition(deduped.segments[0].coordinates.count == 2)
let broken = TrailRoute(session: session([[a, b, fix(95, 0), c, d]]), direction: .forward)
precondition(broken.segments.count == 2, "Invalid points break the route instead of bridging missing locations")
precondition(!TrailRoute(session: session([[a]]), direction: .forward).canGuide)
let east = fix(0, 179.999), west = fix(0, -179.999)
let middle = TrailGeometry.interpolate(east, west, fraction: 0.5)
precondition(abs(abs(middle.longitude) - 180) < 0.00001)
precondition(abs(TrailGeometry.projectFraction(middle, on: east, to: west) - 0.5) < 0.00001)
print("Trail guidance: forward/reverse, progress, crossings, GPS quality/jumps, gaps and antimeridian checks passed")
