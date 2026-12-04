import Foundation

struct CameraPhotoReference: Identifiable, Hashable, Sendable {
    let id = UUID()
    var path: String
    var origin: String?
    var recordedAt: Date?
    init(path: String, origin: String? = nil, recordedAt: Date? = nil) {
        self.path = path; self.origin = origin; self.recordedAt = recordedAt
    }
    var name: String { ((URLComponents(string: path)?.path ?? path) as NSString).lastPathComponent }
    var canonicalOrigin: String? { CameraPhotoIdentity.normalizedOrigin(origin) }
    var canonicalPath: String? {
        let base = canonicalOrigin.flatMap(URL.init(string:)) ?? URL(string: "http://192.168.1.1:80")!
        guard let value = cameraContentPath(path, base: base), CameraFile(path: value).isPhoto else { return nil }
        return value
    }
    var isValid: Bool { canonicalPath != nil && (origin == nil || canonicalOrigin != nil) }
}

struct CameraPhotoIdentity: Hashable, Codable, Sendable {
    let origin: String
    let path: String
    init?(path: String, origin: String) {
        guard let normalized = Self.normalizedOrigin(origin), let base = URL(string: normalized),
              let relative = cameraContentPath(path, base: base), CameraFile(path: relative).isPhoto else { return nil }
        self.origin = normalized; self.path = relative
    }
    var cacheKey: String { origin + "\n" + path }
    static func normalizedOrigin(_ raw: String?) -> String? {
        guard let raw, let parts = URLComponents(string: raw),
              parts.scheme?.lowercased() == "http", let host = parts.host,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.path.isEmpty || parts.path == "/",
              let base = localCameraURL(host + ":" + String(parts.port ?? 80)),
              let validHost = base.host, let validPort = base.port else { return nil }
        return "http://\(validHost.lowercased()):\(validPort)"
    }
}

struct CameraPhotoMatchCandidate: Sendable {
    let id: UUID
    let path: String
    let origin: String
}

enum CameraPhotoMatchResolution: Equatable {
    case found(ids: [UUID], origin: String)
    case none
    case ambiguous
    case invalid
}

enum CameraPhotoMatching {
    /// Requires the complete CCAPI content path. A filename or RAW/JPEG stem is
    /// never sufficient to establish a match across folders, cards or cameras.
    static func resolve(_ reference: CameraPhotoReference, candidates: [CameraPhotoMatchCandidate]) -> CameraPhotoMatchResolution {
        guard reference.isValid, let path = reference.canonicalPath else { return .invalid }
        let exact = candidates.compactMap { candidate -> (UUID, CameraPhotoIdentity)? in
            guard let identity = CameraPhotoIdentity(path: candidate.path, origin: candidate.origin), identity.path == path else { return nil }
            if let expected = reference.canonicalOrigin, expected != identity.origin { return nil }
            return (candidate.id, identity)
        }
        guard !exact.isEmpty else { return .none }
        let origins = Set(exact.map { $0.1.origin })
        guard origins.count == 1, let origin = origins.first else { return .ambiguous }
        return .found(ids: exact.map { $0.0 }, origin: origin)
    }
}
