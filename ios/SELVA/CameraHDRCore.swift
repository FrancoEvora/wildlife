import Foundation

struct HDRShutterPlan: Equatable, Sendable {
    let original: String
    let darker: String
    let normal: String
    let brighter: String
    var steps: [String] { [darker, normal, brighter] }
}

enum CameraHDRMath {
    static func seconds(_ raw: String) -> Double? {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleaned.isEmpty, cleaned != "bulb", cleaned != "auto" else { return nil }
        if cleaned.hasSuffix("s") || cleaned.hasSuffix("\"") || cleaned.hasSuffix("″") {
            cleaned.removeLast()
            cleaned = cleaned.trimmingCharacters(in: .whitespaces)
        }
        let parts = cleaned.split(separator: "/", omittingEmptySubsequences: false)
        if parts.count == 2 {
            guard let n = Double(parts[0]), let d = Double(parts[1]), n.isFinite, d.isFinite, n > 0, d > 0 else { return nil }
            return n / d
        }
        guard let value = Double(cleaned), value.isFinite, value > 0 else { return nil }
        return value
    }

    static func plan(base: String, abilities: [String], stops: Double = 1) -> HDRShutterPlan? {
        guard let normal = seconds(base), stops.isFinite, (0.5...3).contains(stops), abilities.count <= 512 else { return nil }
        func matched(_ target: Double) -> String? {
            abilities.compactMap { candidate -> (String, Double)? in
                guard let value = seconds(candidate) else { return nil }
                return (candidate, abs(log2(value / target)))
            }.filter { $0.1 < 0.16 }.min(by: { $0.1 < $1.1 })?.0
        }
        guard let darker = matched(normal / pow(2, stops)),
              let brighter = matched(normal * pow(2, stops)),
              let original = matched(normal) else { return nil }
        return HDRShutterPlan(original: base, darker: darker, normal: original, brighter: brighter)
    }
}
