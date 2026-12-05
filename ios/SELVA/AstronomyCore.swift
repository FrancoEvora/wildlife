import Foundation

// Equatorial coordinate series adapted from SunCalc (Volodymyr Agafonkin, 2026),
// BSD-2-Clause. See Astronomy-LICENSE.txt distributed in the app. Day-boundary
// scanning, photographic windows and photometry calculations are Wildlife code.
// Rise/set thresholds follow USNO RST_defs; terrain and weather are not modeled.

struct AstroLocation: Equatable, Codable, Sendable {
    var latitude: Double
    var longitude: Double
    var isValid: Bool { latitude.isFinite && longitude.isFinite && (-90...90).contains(latitude) && (-180...180).contains(longitude) }
}

struct AstroPosition: Sendable {
    var azimuth: Double // Clockwise from true north, degrees.
    var elevation: Double // Geometric centre, degrees; Moon is topocentric.
}

struct AstroCrossings: Sendable {
    var rises: [Date]
    var sets: [Date]
    var alwaysAbove: Bool
    var alwaysBelow: Bool
}

struct LightWindow: Identifiable, Sendable {
    var title: String
    var start: Date
    var end: Date
    var id: String { title + String(start.timeIntervalSince1970) }
}

struct AstroDay: Sendable {
    var start: Date
    var end: Date
    var solarNoon: Date
    var sunrise: AstroCrossings
    var civil: AstroCrossings
    var nautical: AstroCrossings
    var astronomical: AstroCrossings
    var moon: AstroCrossings
    var windows: [LightWindow]
    var samples: [AstroSample]
    var daylightSeconds: Double
}

struct AstroSample: Identifiable, Sendable {
    var date: Date
    var sun: Double
    var moon: Double
    var id: Date { date }
}

struct MoonIllumination: Sendable {
    var fraction: Double
    var phase: Double
    var phaseName: String {
        switch phase {
        case ..<0.025, 0.975...: return "Lua nova"
        case ..<0.225: return "Crescente"
        case ..<0.275: return "Quarto crescente"
        case ..<0.475: return "Gibosa crescente"
        case ..<0.525: return "Lua cheia"
        case ..<0.725: return "Gibosa minguante"
        case ..<0.775: return "Quarto minguante"
        default: return "Minguante"
        }
    }
}

enum WildlifeAstronomy {
    static let rad = Double.pi / 180
    private struct Equatorial {
        var ra: Double
        var dec: Double
        var longitude: Double
        var distance: Double = 149_598_000
    }
    private static func wrap(_ value: Double, modulus: Double) -> Double {
        let v = value.truncatingRemainder(dividingBy: modulus)
        return v < 0 ? v + modulus : v
    }
    private static func days(_ date: Date) -> Double { date.timeIntervalSince1970 / 86400 + 2440587.5 - 2451545 }
    private static func terrestrialDays(_ d: Double) -> Double {
        let y = 2000 + d / 365.2425
        let t: Double, seconds: Double
        if y < 1920 {
            t = y - 1900; seconds = -2.79 + t * (1.494119 + t * (-0.0598939 + t * (0.0061966 - t * 0.000197)))
        } else if y < 1941 {
            t = y - 1920; seconds = 21.20 + t * (0.84493 + t * (-0.076100 + t * 0.0020936))
        } else if y < 1961 {
            t = y - 1950; seconds = 29.07 + t * (0.407 + t * (-1.0 / 233 + t / 2547))
        } else if y < 1986 {
            t = y - 1975; seconds = 45.45 + t * (1.067 + t * (-1.0 / 260 - t / 718))
        } else if y < 2005 {
            t = y - 2000; seconds = 63.86 + t * (0.3345 + t * (-0.060374 + t * (0.0017275 + t * (0.000651814 + t * 0.00002373599))))
        } else if y < 2050 {
            t = y - 2000; seconds = 62.92 + t * (0.32217 + t * 0.005589)
        } else {
            t = (y - 1820) / 100; seconds = -20 + 32 * t * t - 0.5628 * (2150 - y)
        }
        return d + seconds / 86400
    }
    private static func sunCoordinates(_ d: Double) -> Equatorial {
        let t = d / 36525
        let meanLongitude = rad * (280.46646 + t * (36000.76983 + t * 0.0003032))
        let m = rad * (357.52911 + t * (35999.05029 - t * 0.0001537))
        let centre = rad * ((1.914602 - t * (0.004817 + t * 0.000014)) * sin(m) + (0.019993 - 0.000101 * t) * sin(2 * m) + 0.000289 * sin(3 * m))
        let node = rad * (125.04 - 1934.136 * t)
        let longitude = meanLongitude + centre - rad * (0.00569 + 0.00478 * sin(node))
        let obliquity = rad * (23.439291 - t * (0.0130042 + t * (0.00000016 - t * 0.000000504)) + 0.00256 * cos(node))
        return Equatorial(ra: atan2(cos(obliquity) * sin(longitude), cos(longitude)), dec: asin(sin(obliquity) * sin(longitude)), longitude: longitude)
    }
    private static func moonCoordinates(_ d: Double) -> Equatorial {
        let t = d / 36525
        let lp = 218.3164477 + t * (481267.88123421 + t * (-0.0015786 + t * (1 / 538841.0 - t / 65194000)))
        let elongation = rad * (297.8501921 + t * (445267.1114034 + t * (-0.0018819 + t * (1 / 545868.0 - t / 113065000))))
        let m = rad * (357.5291092 + t * (35999.0502909 + t * (-0.0001536 + t / 24490000)))
        let mp = rad * (134.9633964 + t * (477198.8675055 + t * (0.0087414 + t * (1 / 69699.0 - t / 14712000))))
        let f = rad * (93.2720950 + t * (483202.0175233 + t * (-0.0036539 + t * (-1 / 3526000.0 + t / 863310000))))
        let a1 = rad * (119.75 + 131.849 * t)
        let a2 = rad * (53.09 + 479264.290 * t)
        let a3 = rad * (313.45 + 481266.484 * t)
        let e = 1 - t * (0.002516 + t * 0.0000074)
        var sl = 0.0, sr = 0.0, sb = 0.0
        for term in moonLongitudeTerms {
            let arg = term[0] * elongation + term[1] * m + term[2] * mp + term[3] * f
            let factor = pow(e, abs(term[1]))
            sl += term[4] * factor * sin(arg)
            sr += term[5] * factor * cos(arg)
        }
        for term in moonLatitudeTerms {
            let arg = term[0] * elongation + term[1] * m + term[2] * mp + term[3] * f
            sb += term[4] * pow(e, abs(term[1])) * sin(arg)
        }
        let lpr = rad * lp
        sl += 3958 * sin(a1) + 1962 * sin(lpr - f) + 318 * sin(a2)
        sb += -2235 * sin(lpr) + 382 * sin(a3) + 175 * sin(a1 - f) + 175 * sin(a1 + f) + 127 * sin(lpr - mp) - 115 * sin(lpr + mp)
        let node = rad * (125.04452 - 1934.136261 * t)
        let ls = rad * (280.4665 + 36000.7698 * t)
        let lm = rad * (218.3165 + 481267.8813 * t)
        let nutation = (-17.20 * sin(node) - 1.32 * sin(2 * ls) - 0.23 * sin(2 * lm) + 0.21 * sin(2 * node)) / 3600
        let obliquityCorrection = (9.20 * cos(node) + 0.57 * cos(2 * ls) + 0.10 * cos(2 * lm) - 0.09 * cos(2 * node)) / 3600
        let eps = rad * (23.439291 - t * (0.0130042 + t * (0.00000016 - t * 0.000000504)) + obliquityCorrection)
        let longitude = rad * (lp + sl / 1e6 + nutation)
        let latitude = rad * (sb / 1e6)
        return Equatorial(ra: atan2(sin(longitude) * cos(eps) - tan(latitude) * sin(eps), cos(longitude)), dec: asin(sin(latitude) * cos(eps) + cos(latitude) * sin(eps) * sin(longitude)), longitude: longitude, distance: 385000.56 + sr / 1000)
    }
    private static func position(_ date: Date, location: AstroLocation, moon: Bool) -> (AstroPosition, Double) {
        let d = days(date)
        let c = moon ? moonCoordinates(terrestrialDays(d)) : sunCoordinates(terrestrialDays(d))
        let hourAngle = rad * (280.46061837 + 360.98564736629 * d + location.longitude) - c.ra
        let phi = rad * location.latitude
        let geocentric = asin(min(1, max(-1, sin(phi) * sin(c.dec) + cos(phi) * cos(c.dec) * cos(hourAngle))))
        let altitude = moon ? geocentric - asin(6378.14 / c.distance * cos(geocentric)) : geocentric
        let az = wrap(atan2(sin(hourAngle), cos(hourAngle) * sin(phi) - tan(c.dec) * cos(phi)) / rad + 180, modulus: 360)
        return (AstroPosition(azimuth: az, elevation: altitude / rad), c.distance)
    }
    static func sunPosition(at date: Date, location: AstroLocation) -> AstroPosition { position(date, location: location, moon: false).0 }
    static func moonPosition(at date: Date, location: AstroLocation) -> AstroPosition { position(date, location: location, moon: true).0 }
    static func illumination(at date: Date) -> MoonIllumination {
        let d = terrestrialDays(days(date)), s = sunCoordinates(d), m = moonCoordinates(d)
        let elongation = acos(min(1, max(-1, sin(s.dec) * sin(m.dec) + cos(s.dec) * cos(m.dec) * cos(s.ra - m.ra))))
        let incidence = atan2(s.distance * sin(elongation), m.distance - s.distance * cos(elongation))
        return MoonIllumination(fraction: min(1, max(0, (1 + cos(incidence)) / 2)), phase: wrap((m.longitude - s.longitude) / (2 * .pi), modulus: 1))
    }
    private static func moonHorizonHeight(at date: Date, location: AstroLocation) -> Double {
        let (position, distance) = position(date, location: location, moon: true)
        // Topocentric centre + lunar semidiameter + standard 34 arcmin refraction.
        return position.elevation + asin(1737.4 / distance) / rad + 34.0 / 60
    }

    /// The requested civil day, including 23/25-hour DST days. Never substitutes an
    /// event from the neighboring date when a rise or set does not occur today.
    static func day(containing date: Date, location: AstroLocation, timeZone: TimeZone) -> AstroDay? {
        guard location.isValid, date.timeIntervalSince1970.isFinite else { return nil }
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = timeZone
        guard (1900...2100).contains(calendar.component(.year, from: date)), let interval = calendar.dateInterval(of: .day, for: date) else { return nil }
        let start = interval.start, end = interval.end
        let sun: (Date) -> Double = { sunPosition(at: $0, location: location).elevation }
        let moon: (Date) -> Double = { moonHorizonHeight(at: $0, location: location) }
        let sunValues = sampled(start: start, end: end, function: sun)
        let moonValues = sampled(start: start, end: end, function: moon)
        func crossings(_ threshold: Double) -> AstroCrossings { findCrossings(samples: sunValues, threshold: threshold, function: sun) }
        let sunrise = crossings(-0.833333), civil = crossings(-6), nautical = crossings(-12), astronomical = crossings(-18)
        let solarNoon = maximumTime(samples: sunValues, function: sun)
        let golden = windows(start: start, end: end, lower: crossings(-4), upper: crossings(6), initialValue: sunValues[0].1, low: -4, high: 6, title: "Luz dourada")
        let blue = windows(start: start, end: end, lower: civil, upper: crossings(-4), initialValue: sunValues[0].1, low: -6, high: -4, title: "Hora azul")
        let daylight = windows(start: start, end: end, lower: sunrise, upper: AstroCrossings(rises: [], sets: [], alwaysAbove: false, alwaysBelow: true), initialValue: sunValues[0].1, low: -0.833333, high: 100, title: "Dia").reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }
        var chart: [AstroSample] = []
        var sampleDate = start
        while sampleDate < end {
            chart.append(AstroSample(date: sampleDate, sun: sun(sampleDate), moon: moonPosition(at: sampleDate, location: location).elevation))
            sampleDate = sampleDate.addingTimeInterval(900)
        }
        chart.append(AstroSample(date: end, sun: sun(end), moon: moonPosition(at: end, location: location).elevation))
        return AstroDay(start: start, end: end, solarNoon: solarNoon, sunrise: sunrise, civil: civil, nautical: nautical, astronomical: astronomical, moon: findCrossings(samples: moonValues, threshold: 0, function: moon), windows: (golden + blue).sorted { $0.start < $1.start }, samples: chart, daylightSeconds: daylight)
    }

    private static func sampled(start: Date, end: Date, function: (Date) -> Double) -> [(Date, Double)] {
        var result: [(Date, Double)] = [], date = start
        while date < end { result.append((date, function(date))); date = date.addingTimeInterval(120) }
        result.append((end, function(end))); return result
    }
    private static func findCrossings(samples: [(Date, Double)], threshold: Double, function: (Date) -> Double) -> AstroCrossings {
        var rises: [Date] = [], sets: [Date] = []
        for i in 1..<samples.count {
            let a = samples[i - 1], b = samples[i]
            let fa = a.1 - threshold, fb = b.1 - threshold
            guard (fa < 0 && fb >= 0) || (fa >= 0 && fb < 0) else { continue }
            var lo = a.0, hi = b.0
            let rising = fa < fb
            for _ in 0..<16 {
                let mid = lo.addingTimeInterval(hi.timeIntervalSince(lo) / 2)
                if (function(mid) < threshold) == rising { lo = mid } else { hi = mid }
            }
            let cross = lo.addingTimeInterval(hi.timeIntervalSince(lo) / 2)
            guard cross < samples.last!.0 else { continue }
            if rising { rises.append(cross) } else { sets.append(cross) }
        }
        let above = samples.allSatisfy { $0.1 >= threshold }, below = samples.allSatisfy { $0.1 < threshold }
        return AstroCrossings(rises: rises, sets: sets, alwaysAbove: above, alwaysBelow: below)
    }
    private static func maximumTime(samples: [(Date, Double)], function: (Date) -> Double) -> Date {
        guard let index = samples.indices.max(by: { samples[$0].1 < samples[$1].1 }) else { return samples[0].0 }
        var a = samples[max(0, index - 1)].0, b = samples[min(samples.count - 1, index + 1)].0
        for _ in 0..<24 {
            let d = b.timeIntervalSince(a) / 3
            let left = a.addingTimeInterval(d), right = b.addingTimeInterval(-d)
            if function(left) < function(right) { a = left } else { b = right }
        }
        return a.addingTimeInterval(b.timeIntervalSince(a) / 2)
    }
    private static func windows(start: Date, end: Date, lower: AstroCrossings, upper: AstroCrossings, initialValue: Double, low: Double, high: Double, title: String) -> [LightWindow] {
        let marks = (lower.rises.map { ($0, 1) } + lower.sets.map { ($0, -1) } + upper.rises.map { ($0, 2) } + upper.sets.map { ($0, -2) }).sorted { $0.0 < $1.0 }
        var aboveLow = initialValue >= low, belowHigh = initialValue < high
        var entered: Date? = aboveLow && belowHigh ? start : nil
        var result: [LightWindow] = []
        for (date, kind) in marks {
            if kind == 1 { aboveLow = true }; if kind == -1 { aboveLow = false }
            if kind == 2 { belowHigh = false }; if kind == -2 { belowHigh = true }
            if aboveLow && belowHigh { if entered == nil { entered = date } }
            else if let opened = entered { if date > opened { result.append(LightWindow(title: title, start: opened, end: date)) }; entered = nil }
        }
        if let opened = entered, opened < end { result.append(LightWindow(title: title, start: opened, end: end)) }
        return result
    }

    // Meeus 47.A and 47.B as transcribed by SunCalc, BSD-2-Clause.
    private static let moonLongitudeTerms: [[Double]] = [
        [0,0,1,0,6288774,-20905355],[2,0,-1,0,1274027,-3699111],[2,0,0,0,658314,-2955968],[0,0,2,0,213618,-569925],
        [0,1,0,0,-185116,48888],[0,0,0,2,-114332,-3149],[2,0,-2,0,58793,246158],[2,-1,-1,0,57066,-152138],
        [2,0,1,0,53322,-170733],[2,-1,0,0,45758,-204586],[0,1,-1,0,-40923,-129620],[1,0,0,0,-34720,108743],
        [0,1,1,0,-30383,104755],[2,0,0,-2,15327,10321],[0,0,1,2,-12528,0],[0,0,1,-2,10980,79661],
        [4,0,-1,0,10675,-34782],[0,0,3,0,10034,-23210],[4,0,-2,0,8548,-21636],[2,1,-1,0,-7888,24208],
        [2,1,0,0,-6766,30824],[1,0,-1,0,-5163,-8379],[1,1,0,0,4987,-16675],[2,-1,1,0,4036,-12831],
        [2,0,2,0,3994,-10445],[4,0,0,0,3861,-11650],[2,0,-3,0,3665,14403],[0,1,-2,0,-2689,-7003],
        [2,0,-1,2,-2602,0],[2,-1,-2,0,2390,10056],[1,0,1,0,-2348,6322],[2,-2,0,0,2236,-9884],
        [0,1,2,0,-2120,5751],[0,2,0,0,-2069,0],[2,-2,-1,0,2048,-4950],[2,0,1,-2,-1773,4130],
        [2,0,0,2,-1595,0],[4,-1,-1,0,1215,-3958],[0,0,2,2,-1110,0],[3,0,-1,0,-892,3258],
        [2,1,1,0,-810,2616],[4,-1,-2,0,759,-1897],[0,2,-1,0,-713,-2117],[2,2,-1,0,-700,2354],
        [2,1,-2,0,691,0],[2,-1,0,-2,596,0],[4,0,1,0,549,-1423],[0,0,4,0,537,-1117],
        [4,-1,0,0,520,-1571],[1,0,-2,0,-487,-1739],[2,1,0,-2,-399,0],[0,0,2,-2,-381,-4421],
        [1,1,1,0,351,0],[3,0,-2,0,-340,0],[4,0,-3,0,330,0],[2,-1,2,0,327,0],
        [0,2,1,0,-323,1165],[1,1,-1,0,299,0],[2,0,3,0,294,0],[2,0,-1,-2,0,8752]
    ]
    private static let moonLatitudeTerms: [[Double]] = [
        [0,0,0,1,5128122],[0,0,1,1,280602],[0,0,1,-1,277693],[2,0,0,-1,173237],
        [2,0,-1,1,55413],[2,0,-1,-1,46271],[2,0,0,1,32573],[0,0,2,1,17198],
        [2,0,1,-1,9266],[0,0,2,-1,8822],[2,-1,0,-1,8216],[2,0,-2,-1,4324],
        [2,0,1,1,4200],[2,1,0,-1,-3359],[2,-1,-1,1,2463],[2,-1,0,1,2211],
        [2,-1,-1,-1,2065],[0,1,-1,-1,-1870],[4,0,-1,-1,1828],[0,1,0,1,-1794],
        [0,0,0,3,-1749],[0,1,-1,1,-1565],[1,0,0,1,-1491],[0,1,1,1,-1475],
        [0,1,1,-1,-1410],[0,1,0,-1,-1344],[1,0,0,-1,-1335],[0,0,3,1,1107],
        [4,0,0,-1,1021],[4,0,-1,1,833],[0,0,1,-3,777],[4,0,-2,1,671],
        [2,0,0,-3,607],[2,0,2,-1,596],[2,-1,1,-1,491],[2,0,-2,1,-451],
        [0,0,3,-1,439],[2,0,2,1,422],[2,0,-3,-1,421],[2,1,-1,1,-366],
        [2,1,0,1,-351],[4,0,0,1,331],[2,-1,1,1,315],[2,-2,0,-1,302],
        [0,0,1,3,-283],[2,1,1,-1,-229],[1,1,0,-1,223],[1,1,0,1,223],
        [0,1,-2,-1,-220],[2,1,-1,-1,-220],[1,0,1,1,-185],[2,-1,-2,-1,181],
        [0,1,2,1,-177],[4,0,-2,-1,176],[4,-1,-1,-1,166],[1,0,1,-1,-164],
        [4,0,1,-1,132],[1,0,-1,-1,-119],[4,-1,0,-1,115],[2,-2,0,1,107]
    ]
}

enum LightMeterMath {
    static func ev100(aperture: Double, seconds: Double, iso: Double, calibration: Double = 0) -> Double? {
        guard aperture.isFinite, aperture > 0, seconds.isFinite, seconds > 0, iso.isFinite, iso > 0, calibration.isFinite else { return nil }
        return log2(aperture * aperture / seconds) - log2(iso / 100) + calibration
    }
    static func seconds(ev100: Double, aperture: Double, iso: Double) -> Double? {
        guard ev100.isFinite, abs(ev100) < 50, aperture.isFinite, aperture > 0, iso.isFinite, iso > 0 else { return nil }
        return aperture * aperture / (pow(2, ev100) * iso / 100)
    }
    static func shutterLabel(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "—" }
        if seconds >= 1 { return String(format: "%.1f s", seconds) }
        return String(format: "1/%.0f s", 1 / seconds)
    }
}


// Reflected-light exposure suggestion for an explicitly chosen shutter and aperture.
// It estimates a *standard ISO*; the user must review Canon camera abilities before applying.
struct MeterExposureSuggestion: Identifiable, Sendable {
    var id = UUID()
    var seconds: Double
    var aperture: Double
    var iso: Double
    var requiredISO: Double
    var differenceEV: Double
    var warning: String?
    var shutterToken: String {
        if seconds >= 1 { return String(format: "%.0f", seconds) + "\"" }
        return "1/\(Int((1 / seconds).rounded()))"
    }
    var apertureToken: String { String(format: "%.1f", aperture) }
    var isoToken: String { String(Int(iso)) }
}
enum MeterExposureAdvisor {
    static let isos: [Double] = [100, 125, 160, 200, 250, 320, 400, 500, 640, 800, 1000, 1250, 1600, 2000, 2500, 3200, 4000, 5000, 6400, 8000, 10000, 12800, 16000, 20000, 25600]
    static func recommend(ev100: Double, aperture: Double, seconds: Double) -> MeterExposureSuggestion? {
        guard ev100.isFinite, abs(ev100) < 45, aperture.isFinite, aperture > 0, aperture < 256,
              seconds.isFinite, seconds > 0, seconds < 120 else { return nil }
        let required = 100 * aperture * aperture / (pow(2, ev100) * seconds)
        guard required.isFinite, required > 0 else { return nil }
        let iso = isos.min(by: { abs(log2($0 / required)) < abs(log2($1 / required)) })!
        let difference = log2(iso / required)
        let warning: String?
        if required > isos.last! { warning = "Luz insuficiente para esta velocidade/abertura dentro da faixa ISO sugerida. A foto pode ficar subexposta; considere uma abertura maior, iluminação ou velocidade menor." }
        else if required < isos.first! { warning = "Luz muito intensa para a combinação; ISO mínimo pode produzir exposição maior. Considere uma velocidade mais rápida." }
        else { warning = nil }
        return MeterExposureSuggestion(seconds: seconds, aperture: aperture, iso: iso, requiredISO: required, differenceEV: difference, warning: warning)
    }
}
