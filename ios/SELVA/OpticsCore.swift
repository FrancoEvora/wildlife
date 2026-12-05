import Foundation

/// Thin-lens geometrical estimates. They are not measured lens resolution or autofocus performance.
struct OpticsInput: Equatable, Sendable {
    var focalMM = 400.0
    var aperture = 5.6
    var distanceM = 20.0
    var sensorWidthMM = 36.0
    var sensorHeightMM = 24.0
    var circleOfConfusionMM = 0.03
    var extender = 1.0
    var subjectWidthM = 0.3
    var pixelWidth = 8192.0
}

struct OpticsEstimate: Equatable, Sendable {
    let effectiveFocalMM: Double
    let effectiveAperture: Double
    let cropFactor: Double
    let equivalentFocalMM: Double
    let horizontalAngleDegrees: Double
    let verticalAngleDegrees: Double
    let fieldWidthM: Double
    let fieldHeightM: Double
    let hyperfocalM: Double
    let nearM: Double
    let farM: Double? // nil represents infinity
    let subjectPixels: Double
    let extenderLightLossStops: Double
}

enum OpticsMath {
    static func estimate(_ value: OpticsInput) -> OpticsEstimate? {
        let all = [value.focalMM, value.aperture, value.distanceM, value.sensorWidthMM,
                   value.sensorHeightMM, value.circleOfConfusionMM, value.extender,
                   value.subjectWidthM, value.pixelWidth]
        guard all.allSatisfy({ $0.isFinite && $0 > 0 }), value.extender >= 1,
              value.focalMM >= 0.1, value.focalMM <= 4000, value.aperture >= 0.1, value.aperture <= 128, value.distanceM <= 1_000_000,
              value.sensorWidthMM >= 0.1, value.sensorWidthMM <= 300, value.sensorHeightMM >= 0.1, value.sensorHeightMM <= 300,
              value.circleOfConfusionMM >= 0.000001, value.circleOfConfusionMM <= 1, value.extender <= 4,
              value.pixelWidth <= 1_000_000, value.subjectWidthM <= 1_000_000 else { return nil }
        let f = value.focalMM * value.extender
        let n = value.aperture * value.extender
        let s = value.distanceM * 1000
        guard s > f else { return nil }
        let h = f * f / (n * value.circleOfConfusionMM) + f
        let near = (h - f) * s / (h + s - 2 * f) / 1000
        let farDenominator = h - s
        let far: Double? = farDenominator > max(h, s) * 1e-12 ? (h - f) * s / farDenominator / 1000 : nil
        let crop = hypot(36, 24) / hypot(value.sensorWidthMM, value.sensorHeightMM)
        // Thin-lens magnification, ignoring focus breathing, distortion and entrance-pupil shift.
        let fieldWidth = value.sensorWidthMM * (s - f) / f / 1000
        let fieldHeight = value.sensorHeightMM * (s - f) / f / 1000
        return OpticsEstimate(effectiveFocalMM: f, effectiveAperture: n,
            cropFactor: crop, equivalentFocalMM: f * crop,
            horizontalAngleDegrees: 2 * atan(value.sensorWidthMM / (2 * f)) * 180 / .pi,
            verticalAngleDegrees: 2 * atan(value.sensorHeightMM / (2 * f)) * 180 / .pi,
            fieldWidthM: fieldWidth, fieldHeightM: fieldHeight, hyperfocalM: h / 1000,
            nearM: near, farM: far, subjectPixels: value.subjectWidthM / fieldWidth * value.pixelWidth,
            extenderLightLossStops: 2 * log2(value.extender))
    }
}

struct PhotoEXIF: Codable, Equatable, Sendable {
    var camera: String?
    var lens: String?
    var focalMM: Double?
    var aperture: Double?
    var shutterSeconds: Double?
    var iso: Double?
    var capturedAt: Date?
    /// EXIF without UTC offset is interpreted in the iPhone time zone, not a synchronized clock.
    var captureDateHasOffset: Bool = false

    static func positive(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value > 0 else { return nil }; return value
    }
    static func captureDate(date: String?, subsecond: String?, offset: String?) -> Date? {
        guard let date, date.count >= 19 else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.isLenient = false
        var input = String(date.prefix(19))
        if let offset, offset.range(of: "^[+-][0-9]{2}:[0-9]{2}$", options: .regularExpression) != nil {
            formatter.dateFormat = "yyyy:MM:dd HH:mm:ssXXXXX"; input += offset
        } else { formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"; formatter.timeZone = .current }
        guard let result = formatter.date(from: input) else { return nil }
        let digits = (subsecond ?? "").prefix(9)
        guard !digits.isEmpty, digits.allSatisfy({ $0.isNumber }), let fraction = Double("0." + digits) else { return result }
        return result.addingTimeInterval(fraction)
    }
}

enum EquipmentKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case camera, lens, extender, filter, accessory
    var id: String { rawValue }
    var title: String {
        switch self { case .camera: return "Câmera"; case .lens: return "Lente"; case .extender: return "Extensor"; case .filter: return "Filtro"; case .accessory: return "Acessório" }
    }
}
struct EquipmentItem: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var kind: EquipmentKind = .lens
    var manualFocus = false
    var focalMinimumMM: Double?
    var focalMaximumMM: Double?
    var maximumAperture: Double?
    var extenderFactor: Double?
    var notes = ""
    var createdAt = Date()
}
struct LensObservation: Codable, Identifiable, Sendable {
    var id: UUID
    var equipmentID: UUID?
    var sourceName: String
    var measuredAt: Date
    var isPreview: Bool
    var width: Int
    var height: Int
    var sampleWidth: Int
    var sampleHeight: Int
    var metadata: PhotoEXIF
    var centerDetail: Double
    var peripheryDetail: Double
    var wholeDetail: Double
    var blackPercent: Double
    var whitePercent: Double
    var aesthetics: Double?
    var notes: String
    var extenderFactor: Double? = nil
}

enum LensStatistics {
    static func median(_ values: [Double]) -> Double? {
        let a = values.filter(\.isFinite).sorted()
        guard !a.isEmpty else { return nil }
        return a.count.isMultiple(of: 2) ? (a[a.count / 2 - 1] + a[a.count / 2]) / 2 : a[a.count / 2]
    }
    static func apertureGroups(_ observations: [LensObservation]) -> [(aperture: Double, count: Int, center: Double, periphery: Double)] {
        let groups = Dictionary(grouping: observations.filter { PhotoEXIF.positive($0.metadata.aperture) != nil }) {
            (($0.metadata.aperture ?? 0) * 10).rounded() / 10
        }
        return groups.keys.sorted().compactMap { key in
            guard let items = groups[key], let c = median(items.map(\.centerDetail)), let p = median(items.map(\.peripheryDetail)) else { return nil }
            return (key, items.count, c, p)
        }
    }
}

struct BurstFrameKey: Identifiable, Sendable {
    var id: UUID
    var origin: String
    var directory: String
    var capturedAt: Date?
}
/// Groups only timestamps from EXIF; an unknown capture time gets its own group.
/// This is a temporal selection aid, not evidence of shutter timing or one physical burst.
enum BurstGrouping {
    static func groups(_ frames: [BurstFrameKey], maximumGap: TimeInterval = 2) -> [[UUID]] {
        guard maximumGap.isFinite && maximumGap > 0 else { return frames.map { [$0.id] } }
        let sorted = frames.sorted {
            if $0.origin != $1.origin { return $0.origin < $1.origin }
            if $0.directory != $1.directory { return $0.directory < $1.directory }
            return ($0.capturedAt ?? .distantFuture) < ($1.capturedAt ?? .distantFuture)
        }
        var result: [[UUID]] = []
        var previous: BurstFrameKey?
        for frame in sorted {
            if let p = previous, let a = p.capturedAt, let b = frame.capturedAt,
               p.origin == frame.origin, p.directory == frame.directory,
               b.timeIntervalSince(a) >= 0, b.timeIntervalSince(a) <= maximumGap, !result.isEmpty {
                result[result.count - 1].append(frame.id)
            } else { result.append([frame.id]) }
            previous = frame
        }
        return result
    }
}

enum LensGroupDimension: String, CaseIterable, Identifiable {
    case aperture, focal, shutter, iso, extender
    var id: String { rawValue }
    var title: String {
        switch self { case .aperture: return "Abertura"; case .focal: return "Distância focal"; case .shutter: return "Velocidade"; case .iso: return "ISO"; case .extender: return "Extensor" }
    }
    func value(_ item: LensObservation) -> Double? {
        switch self {
        case .aperture: return item.metadata.aperture.map { ($0 * 10).rounded() / 10 }
        case .focal: return item.metadata.focalMM.map { $0.rounded() }
        case .shutter: return item.metadata.shutterSeconds
        case .iso: return item.metadata.iso.map { $0.rounded() }
        case .extender: return item.extenderFactor
        }
    }
    func label(_ value: Double) -> String {
        switch self {
        case .aperture: return String(format: "f/%.1f", value)
        case .focal: return String(format: "%.0f mm", value)
        case .iso: return String(format: "ISO %.0f", value)
        case .extender: return String(format: "%.1f×", value)
        case .shutter:
            let reciprocal = 1 / value
            if value < 1, reciprocal.isFinite, reciprocal < 1e9 { return "1/\(Int(reciprocal.rounded())) s" }
            return String(format: "%.4g s", value)
        }
    }
}
struct LensMeasurementGroup: Identifiable {
    var id: Double
    var label: String
    var count: Int
    var center: Double
    var periphery: Double
}
extension LensStatistics {
    static func groups(_ observations: [LensObservation], by dimension: LensGroupDimension) -> [LensMeasurementGroup] {
        let available = observations.filter { PhotoEXIF.positive(dimension.value($0)) != nil }
        let grouped = Dictionary(grouping: available) { dimension.value($0)! }
        return grouped.keys.sorted().compactMap { key in
            guard let items = grouped[key], let center = median(items.map(\.centerDetail)), let periphery = median(items.map(\.peripheryDetail)) else { return nil }
            return LensMeasurementGroup(id: key, label: dimension.label(key), count: items.count, center: center, periphery: periphery)
        }
    }
}

func exposureTimeText(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds > 0 else { return "—" }
    let inverse = 1 / seconds
    return seconds < 1 && inverse.isFinite && inverse < 1e9 ? "1/\(Int(inverse.rounded())) s" : String(format: "%.4g s", seconds)
}

