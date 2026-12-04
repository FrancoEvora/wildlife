import Foundation

enum TrailDirection: String, CaseIterable, Identifiable, Sendable {
    case forward, reverse
    var id: String { rawValue }
    var title: String { self == .forward ? "Ida" : "Volta" }
}

struct TrailRouteSegment: Identifiable, Sendable {
    let id: Int
    let coordinates: [FieldCoordinate]
    let cumulativeMeters: [Double]
    var lengthMeters: Double { cumulativeMeters.last ?? 0 }
    var first: FieldCoordinate { coordinates[0] }
    var last: FieldCoordinate { coordinates[coordinates.count - 1] }

    init(id: Int, coordinates: [FieldCoordinate]) {
        self.id = id
        self.coordinates = coordinates
        var distances = [0.0]
        for index in 1..<coordinates.count {
            distances.append(distances[index - 1] + FieldMath.distance(coordinates[index - 1], coordinates[index]))
        }
        cumulativeMeters = distances
    }

    func coordinate(at distance: Double) -> FieldCoordinate {
        let position = max(0, min(lengthMeters, distance))
        let edge = edgeIndex(at: position)
        let length = cumulativeMeters[edge + 1] - cumulativeMeters[edge]
        let fraction = length > 0 ? (position - cumulativeMeters[edge]) / length : 0
        return TrailGeometry.interpolate(coordinates[edge], coordinates[edge + 1], fraction: fraction)
    }

    func projection(of point: FieldCoordinate, from start: Double, through end: Double) -> TrailProjection? {
        guard coordinates.count > 1 else { return nil }
        let lower = max(0, min(lengthMeters, start))
        let upper = max(lower, min(lengthMeters, end))
        let firstEdge = edgeIndex(at: lower), lastEdge = edgeIndex(at: upper)
        var best: TrailProjection?
        for edge in firstEdge...lastEdge {
            let edgeStart = cumulativeMeters[edge]
            let length = cumulativeMeters[edge + 1] - edgeStart
            guard length > 0 else { continue }
            let minFraction = max(0, (lower - edgeStart) / length)
            let maxFraction = min(1, (upper - edgeStart) / length)
            let fraction = max(minFraction, min(maxFraction,
                TrailGeometry.projectFraction(point, on: coordinates[edge], to: coordinates[edge + 1])))
            let projected = TrailGeometry.interpolate(coordinates[edge], coordinates[edge + 1], fraction: fraction)
            let candidate = TrailProjection(metersFromStart: edgeStart + fraction * length,
                                            distanceMeters: FieldMath.distance(point, projected))
            // At a crossing, prefer the earlier position when distances are effectively tied.
            if best == nil || candidate.distanceMeters < best!.distanceMeters - 1 ||
                (abs(candidate.distanceMeters - best!.distanceMeters) <= 1 && candidate.metersFromStart < best!.metersFromStart) {
                best = candidate
            }
        }
        return best
    }

    private func edgeIndex(at distance: Double) -> Int {
        var low = 0, high = cumulativeMeters.count - 1
        while low + 1 < high {
            let middle = (low + high) / 2
            if cumulativeMeters[middle] <= distance { low = middle } else { high = middle }
        }
        return min(coordinates.count - 2, low)
    }
}

struct TrailProjection: Sendable {
    var metersFromStart: Double
    var distanceMeters: Double
}

struct TrailRoute: Sendable {
    let sourceID: UUID
    let name: String
    let direction: TrailDirection
    let segments: [TrailRouteSegment]
    var lengthMeters: Double { segments.reduce(0) { $0 + $1.lengthMeters } }
    var canGuide: Bool { !segments.isEmpty }

    init(session: FieldSession, direction: TrailDirection) {
        sourceID = session.id; name = session.name; self.direction = direction
        var groups: [[FieldCoordinate]] = []
        var active: [FieldCoordinate] = []
        var segmentID: UUID?
        func finish() {
            if active.count > 1 { groups.append(active) }
            active = []
        }
        for point in session.points {
            guard point.coordinate.isValid else { finish(); segmentID = nil; continue }
            if point.segmentID != segmentID { finish(); segmentID = point.segmentID }
            if let previous = active.last, FieldMath.distance(previous, point.coordinate) < 0.5 { continue }
            active.append(point.coordinate)
        }
        finish()
        if direction == .reverse { groups = groups.reversed().map { Array($0.reversed()) } }
        segments = groups.enumerated().map { TrailRouteSegment(id: $0.offset, coordinates: $0.element) }
    }
}

enum TrailGeometry {
    static func longitudeDelta(_ delta: Double) -> Double {
        let normalized = (delta + 540).truncatingRemainder(dividingBy: 360) - 180
        return normalized < -180 ? normalized + 360 : normalized
    }
    static func interpolate(_ a: FieldCoordinate, _ b: FieldCoordinate, fraction: Double) -> FieldCoordinate {
        let t = max(0, min(1, fraction))
        var result = a
        result.latitude = a.latitude + (b.latitude - a.latitude) * t
        result.longitude = longitudeDelta(a.longitude + longitudeDelta(b.longitude - a.longitude) * t)
        return result
    }
    static func projectFraction(_ p: FieldCoordinate, on a: FieldCoordinate, to b: FieldCoordinate) -> Double {
        let radians = Double.pi / 180
        let scale = cos(a.latitude * radians)
        let x = longitudeDelta(b.longitude - a.longitude) * scale
        let y = b.latitude - a.latitude
        let px = longitudeDelta(p.longitude - a.longitude) * scale
        let py = p.latitude - a.latitude
        let denominator = x * x + y * y
        return denominator > 0 ? (px * x + py * y) / denominator : 0
    }
    static func bearing(from a: FieldCoordinate, to b: FieldCoordinate) -> Double? {
        guard a.isValid, b.isValid, FieldMath.distance(a, b) > 1 else { return nil }
        let radians = Double.pi / 180
        let lat1 = a.latitude * radians, lat2 = b.latitude * radians
        let longitude = longitudeDelta(b.longitude - a.longitude) * radians
        let y = sin(longitude) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(longitude)
        return (atan2(y, x) / radians + 360).truncatingRemainder(dividingBy: 360)
    }
    static func cardinal(_ bearing: Double) -> String {
        let directions = ["N", "NE", "L", "SE", "S", "SO", "O", "NO"]
        let normalized = (bearing + 360).truncatingRemainder(dividingBy: 360)
        return directions[Int((normalized / 45).rounded()) % directions.count]
    }
    static func usable(_ coordinate: FieldCoordinate?, at time: Date) -> Bool {
        guard let coordinate else { return false }
        return coordinate.isFresh(at: time) && coordinate.horizontalAccuracy <= 35
    }
}

// Pure progress model; independent of GPS permissions, audio and the camera polling loop.
struct TrailGuidanceProgress: Sendable {
    let route: TrailRoute
    private(set) var segmentIndex = 0
    private(set) var metersAlongSegment = 0.0
    private(set) var hasJoinedSegment = false
    private(set) var awaitsNextSegment = false
    private(set) var isComplete = false
    private(set) var deviationMeters: Double?
    private(set) var gpsJumpRejected = false
    private var lastFix: FieldCoordinate?

    init(route: TrailRoute) { self.route = route }

    var segment: TrailRouteSegment? {
        route.segments.indices.contains(segmentIndex) ? route.segments[segmentIndex] : nil
    }
    var completedMeters: Double {
        route.segments.prefix(segmentIndex).reduce(0) { $0 + $1.lengthMeters } + metersAlongSegment
    }
    var remainingMeters: Double { max(0, route.lengthMeters - completedMeters) }
    var fractionComplete: Double { route.lengthMeters > 0 ? min(1, completedMeters / route.lengthMeters) : 0 }
    var target: FieldCoordinate? {
        guard let segment else { return nil }
        if !hasJoinedSegment { return segment.first }
        return segment.coordinate(at: min(segment.lengthMeters, metersAlongSegment + 20))
    }

    mutating func update(_ fix: FieldCoordinate?, at now: Date) {
        guard !isComplete, !awaitsNextSegment, let segment,
              TrailGeometry.usable(fix, at: now), let fix else { return }
        if let previous = lastFix, fix.sampledAt <= previous.sampledAt { return }
        let previous = lastFix
        if let previous {
            let seconds = fix.sampledAt.timeIntervalSince(previous.sampledAt)
            let movement = FieldMath.distance(previous, fix)
            // Walking/cycling guidance must not advance on an implausible GPS jump.
            // Include both reported error radii, but retain the last accepted fix.
            let uncertainty = max(10, previous.horizontalAccuracy + fix.horizontalAccuracy)
            guard movement <= 12 * seconds + uncertainty else {
                gpsJumpRejected = true
                return
            }
        }
        gpsJumpRejected = false
        lastFix = fix
        let arrival = max(8, min(18, fix.horizontalAccuracy))
        if !hasJoinedSegment {
            deviationMeters = nil
            if FieldMath.distance(fix, segment.first) <= arrival { hasJoinedSegment = true }
            return
        }
        let movement = previous.map { FieldMath.distance($0, fix) } ?? 0
        // Search locally along the route, not across all future crossings or loop endings.
        let advance = min(150, max(15, movement * 1.5 + min(20, fix.horizontalAccuracy)))
        if let projected = segment.projection(of: fix, from: max(0, metersAlongSegment - 20),
                                              through: metersAlongSegment + advance) {
            deviationMeters = projected.distanceMeters
            if projected.distanceMeters <= max(20, fix.horizontalAccuracy * 1.5), movement >= 1 {
                metersAlongSegment = max(metersAlongSegment, projected.metersFromStart)
            }
        }
        let remaining = segment.lengthMeters - metersAlongSegment
        // Closed loops must not finish merely because their start is near their finish.
        if metersAlongSegment >= segment.lengthMeters * 0.8 && remaining <= arrival * 2 &&
            FieldMath.distance(fix, segment.last) <= arrival {
            metersAlongSegment = segment.lengthMeters
            if segmentIndex == route.segments.count - 1 { isComplete = true }
            else { awaitsNextSegment = true }
        }
    }

    mutating func continueToNextSegment() {
        guard awaitsNextSegment, segmentIndex + 1 < route.segments.count else { return }
        segmentIndex += 1
        metersAlongSegment = 0
        hasJoinedSegment = false
        awaitsNextSegment = false
        deviationMeters = nil
        gpsJumpRejected = false
        lastFix = nil
    }

    func isOffRoute(accuracy: Double) -> Bool {
        guard hasJoinedSegment, !awaitsNextSegment, !isComplete, let deviationMeters else { return false }
        return deviationMeters > max(25, accuracy * 2)
    }
}
