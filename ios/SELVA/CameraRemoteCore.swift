import Foundation

/// Decisions here depend only on the camera-advertised CCAPI URL/method matrix.
/// The app never assumes an endpoint exists solely because the Canon spec lists it.
enum RemoteHTTPMethod: String, Sendable {
    case get = "GET", post = "POST", put = "PUT", delete = "DELETE"
}

struct CameraRemoteEndpoint: Equatable, Sendable {
    let path: String
    let method: RemoteHTTPMethod
}

struct CameraRemoteRoutes: Sendable {
    let announced: [CCAPICapability]

    private func version(_ path: String) -> Int? {
        let components = path.split(separator: "/")
        guard components.count >= 3, components[0] == "ccapi",
              components[1].hasPrefix("ver"), let number = Int(components[1].dropFirst(3)) else { return nil }
        return number
    }

    func endpoint(_ suffix: String, method: RemoteHTTPMethod, sameVersion: Int? = nil) -> CameraRemoteEndpoint? {
        let matches = announced.filter { value in
            guard value.path.hasSuffix(suffix), version(value.path) != nil else { return false }
            if let sameVersion, version(value.path) != sameVersion { return false }
            switch method {
            case .get: return value.get
            case .post: return value.post
            case .put: return value.put
            case .delete: return value.delete
            }
        }
        guard let selected = matches.max(by: {
            (version($0.path) ?? 0) < (version($1.path) ?? 0)
        }) else { return nil }
        return CameraRemoteEndpoint(path: selected.path, method: method)
    }

    func versionOf(_ endpoint: CameraRemoteEndpoint) -> Int? { version(endpoint.path) }

    var still: CameraRemoteEndpoint? { endpoint("/shooting/control/shutterbutton", method: .post) }
    var manualShutter: CameraRemoteEndpoint? { endpoint("/shooting/control/shutterbutton/manual", method: .post) }
    var af: CameraRemoteEndpoint? { endpoint("/shooting/control/af", method: .post) }
    var driveFocus: CameraRemoteEndpoint? { endpoint("/shooting/control/drivefocus", method: .post) }
    var record: CameraRemoteEndpoint? { endpoint("/shooting/control/recbutton", method: .post) }
    var movieMode: CameraRemoteEndpoint? {
        guard let g = endpoint("/shooting/control/moviemode", method: .get),
              let v = versionOf(g) else { return nil }
        return endpoint("/shooting/control/moviemode", method: .post, sameVersion: v)
    }
    var movieModeStatus: CameraRemoteEndpoint? {
        guard let post = movieMode, let v = versionOf(post) else { return nil }
        return endpoint("/shooting/control/moviemode", method: .get, sameVersion: v)
    }

    // Prefer the newest complete start/frame contract rather than the
    // highest POST version in isolation (which might have no JPEG endpoint).
    var liveStart: CameraRemoteEndpoint? {
        let candidates = announced.filter { $0.post && $0.path.hasSuffix("/shooting/liveview") }
            .compactMap { entry -> (Int, CameraRemoteEndpoint)? in
                guard let version = version(entry.path),
                      endpoint("/shooting/liveview/flip", method: .get, sameVersion: version) != nil else { return nil }
                return (version, CameraRemoteEndpoint(path: entry.path, method: .post))
            }
        return candidates.max(by: { $0.0 < $1.0 })?.1
    }
    var liveFrame: CameraRemoteEndpoint? {
        guard let start = liveStart, let v = versionOf(start) else { return nil }
        return endpoint("/shooting/liveview/flip", method: .get, sameVersion: v)
    }
    var liveStop: CameraRemoteEndpoint? {
        guard let start = liveStart, let v = versionOf(start) else { return nil }
        return endpoint("/shooting/liveview", method: .delete, sameVersion: v)
            ?? endpoint("/shooting/liveview", method: .post, sameVersion: v)
    }
    var canLiveView: Bool { liveStart != nil && liveFrame != nil && liveStop != nil }
    var temperature: CameraRemoteEndpoint? { endpoint("/devicestatus/temperature", method: .get) }
    var lvZoom: CameraRemoteEndpoint? {
        guard let g = endpoint("/shooting/settings/lvzoom", method: .get),
              let v = versionOf(g) else { return nil }
        return endpoint("/shooting/settings/lvzoom", method: .put, sameVersion: v)
    }
    var lvZoomRead: CameraRemoteEndpoint? { endpoint("/shooting/settings/lvzoom", method: .get) }

    var features: [(String, Bool)] {
        [("Live View JPEG", canLiveView),
         ("Disparo remoto", still != nil),
         ("Obturador manual", manualShutter != nil),
         ("Autofoco remoto", af != nil || manualShutter != nil),
         ("Avanço do foco", driveFocus != nil),
         ("Vídeo", record != nil),
         ("Modo Foto/Vídeo", movieMode != nil),
         ("Temperatura", temperature != nil),
         ("Ampliação Live View", lvZoom != nil)]
    }
}

/// A confirmed POST request is not proof of physical exposure, focus or recording.
/// Never retry a rejected/ambiguous shutter POST automatically.
enum CameraRemotePayload {
    static func shutter(autofocus: Bool) -> [String: Any] { ["af": autofocus] }
    static func af(start: Bool) -> [String: Any] { ["action": start ? "start" : "stop"] }
    static func record(start: Bool) -> [String: Any] { ["action": start ? "start" : "stop"] }
    static func movieMode(enabled: Bool) -> [String: Any] { ["action": enabled ? "on" : "off"] }
    static func liveStart(size: String = "small") -> [String: Any] {
        ["cameradisplay": "on", "liveviewsize": size]
    }
    static var liveStop: [String: Any] { ["cameradisplay": "on", "liveviewsize": "off"] }

    // Canon documented relative focus steps. The camera may reject an action
    // based on body, lens focus switch or live-view shooting mode.
    static func focus(direction: String, magnitude: Int) -> [String: Any]? {
        guard ["near", "far"].contains(direction), (1...3).contains(magnitude) else { return nil }
        return ["value": direction + String(magnitude)]
    }
}

struct IntervalCapturePlan: Sendable, Equatable {
    var count: Int
    var intervalSeconds: Double
    var autofocus: Bool
    var scheduledDuration: Double { Double(max(0, count - 1)) * intervalSeconds }

    var isValid: Bool {
        (2...120).contains(count) && intervalSeconds.isFinite &&
        (2...3600).contains(intervalSeconds) && scheduledDuration <= 8 * 3600
    }
}

/// Frame-level *scene change* heuristic, not bird recognition, optical motion
/// tracking or autofocus confirmation. The arm/disarm control is explicit.
enum RemoteMotionMath {
    static func changedFraction(_ before: [UInt8], _ after: [UInt8], threshold: Int = 35) -> Double? {
        guard !before.isEmpty, before.count == after.count, before.count <= 100_000, (1...255).contains(threshold) else { return nil }
        let changes = zip(before, after).reduce(0) { partial, pair in
            partial + (abs(Int(pair.0) - Int(pair.1)) >= threshold ? 1 : 0)
        }
        return Double(changes) / Double(before.count)
    }
    static func shouldTrigger(fraction: Double, sensitivity: Double, elapsed: TimeInterval) -> Bool {
        fraction.isFinite && sensitivity.isFinite &&
        (0.01...0.8).contains(sensitivity) && fraction >= sensitivity && elapsed >= 8
    }
}
