import Foundation

struct ShotSignal {
    private(set) var remaining: Int?
    mutating func reset() { remaining = nil }
    mutating func ingest(_ event: [String: Any]) -> Int {
        guard let n = (event["recordable"] as? [String: Any])?["recordableshots"] as? Int, n >= 0 else { return 0 }
        let old = remaining
        remaining = n
        guard let old, event["deletedcontents"] == nil, (1...20).contains(old - n) else { return 0 }
        return old - n
    }
}

struct Cadence {
    private(set) var next = 0.0
    mutating func reset() { next = 0 }
    mutating func plan(now: Double, count: Int, fps: Int, horizon: Double = 0.15) -> [Double] {
        guard count > 0, [8,12,20].contains(fps) else { return [] }
        var result: [Double] = []
        var at = max(now, next)
        for _ in 0..<min(count, 20) {
            guard at <= now + horizon + 0.000001 else { break }
            result.append(at)
            at += 1 / Double(fps)
        }
        if !result.isEmpty { next = at }
        return result
    }
}

struct PhotoTracker {
    private var seen = Set<String>()
    mutating func ingest(_ event: [String: Any], baseline: Bool) -> [String] {
        var result: [String] = []
        for path in event["addedcontents"] as? [String] ?? [] {
            guard path.hasPrefix("/ccapi/"), !path.contains(".."), !path.contains("?"), !path.contains("#"),
                  ["cr3","cr2","jpg","jpeg","heif","hif"].contains((path as NSString).pathExtension.lowercased()) else { continue }
            let key = (path as NSString).deletingPathExtension.uppercased()
            if seen.insert(key).inserted && !baseline { result.append(path) }
        }
        return result
    }
}

func localCameraURL(_ address: String) -> URL? {
    guard let c = URLComponents(string: "http://" + address.trimmingCharacters(in: .whitespacesAndNewlines)),
          let host = c.host, let port = c.port, (1...65535).contains(port), c.path.isEmpty,
          c.user == nil, c.password == nil, c.query == nil, c.fragment == nil else { return nil }
    let p = host.split(separator: ".").compactMap { Int($0) }
    guard p.count == 4, p.allSatisfy({ (0...255).contains($0) }),
          p[0] == 10 || (p[0] == 192 && p[1] == 168) || (p[0] == 172 && (16...31).contains(p[1])) else { return nil }
    return c.url
}
