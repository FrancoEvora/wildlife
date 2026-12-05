import Foundation

var checks = 0
func check(_ condition: @autoclosure () -> Bool, _ message: String) { checks += 1; precondition(condition(), message) }
let parser = ISO8601DateFormatter()
func instant(_ string: String) -> Date { parser.date(from: string)! }
let utc = TimeZone(secondsFromGMT: 0)!
func near(_ value: Date?, _ expected: String, tolerance: Double = 120) {
    check(value != nil, "Missing expected event \(expected)")
    check(abs(value!.timeIntervalSince(instant(expected))) < tolerance, "Event \(value!) differs from \(expected)")
}

// Independent reference: USNO oneday, tz=0, preserved in SunCalc's public
// test/fixtures.json (2026-06-17). These are external ephemerides, not output
// generated from Wildlife's calculations. https://aa.usno.navy.mil/data/api.html
let buenosAires = AstroLocation(latitude: -34.61315, longitude: -58.37723)
let march = WildlifeAstronomy.day(containing: instant("2026-03-20T12:00:00Z"), location: buenosAires, timeZone: utc)!
near(march.sunrise.rises.first, "2026-03-20T09:57:00Z")
near(march.sunrise.sets.first, "2026-03-20T22:05:00Z")
near(march.civil.rises.first, "2026-03-20T09:32:00Z")
near(march.civil.sets.first, "2026-03-20T22:30:00Z")
near(march.moon.rises.first, "2026-03-20T11:35:00Z", tolerance: 180)
near(march.moon.sets.first, "2026-03-20T22:49:00Z", tolerance: 180)
check(march.daylightSeconds > 12 * 3600 && march.daylightSeconds < 12.3 * 3600, "Southern equinox day length")
check(march.windows.count == 4, "Two golden and two blue intervals expected")
check(march.windows.allSatisfy { $0.start < $0.end && $0.start >= march.start && $0.end <= march.end }, "Photographic windows must stay inside civil day")

let kyiv = AstroLocation(latitude: 50.45466, longitude: 30.5238)
let june = WildlifeAstronomy.day(containing: instant("2026-06-21T12:00:00Z"), location: kyiv, timeZone: utc)!
near(june.sunrise.rises.first, "2026-06-21T01:46:00Z")
near(june.sunrise.sets.first, "2026-06-21T18:13:00Z")
near(june.moon.rises.first, "2026-06-21T09:31:00Z", tolerance: 180)
near(june.moon.sets.first, "2026-06-21T21:43:00Z", tolerance: 180)

let tromso = AstroLocation(latitude: 69.6489, longitude: 18.95508)
let polarSummer = WildlifeAstronomy.day(containing: instant("2026-06-21T12:00:00Z"), location: tromso, timeZone: utc)!
let polarWinter = WildlifeAstronomy.day(containing: instant("2026-12-21T12:00:00Z"), location: tromso, timeZone: utc)!
check(polarSummer.sunrise.rises.isEmpty && polarSummer.sunrise.sets.isEmpty && polarSummer.sunrise.alwaysAbove, "Midnight sun has no manufactured rise/set")
check(abs(polarSummer.daylightSeconds - 86400) < 1, "Polar day duration")
check(polarWinter.sunrise.alwaysBelow && polarWinter.daylightSeconds == 0, "Polar night")
near(polarWinter.civil.rises.first, "2026-12-21T08:31:00Z")
near(polarWinter.civil.sets.first, "2026-12-21T12:53:00Z")
check(polarWinter.moon.alwaysAbove && polarWinter.moon.rises.isEmpty && polarWinter.moon.sets.isEmpty, "Circumpolar Moon has no false events")

// JPL Horizons fractions preserved in the same public truth fixture, 0...1.
for (date, fraction) in [("2026-01-03T12:00:00Z", 0.9985531), ("2026-01-18T12:00:00Z", 0.0020848), ("2026-06-21T12:00:00Z", 0.4583584), ("2050-06-21T12:00:00Z", 0.0486570)] {
    check(abs(WildlifeAstronomy.illumination(at: instant(date)).fraction - fraction) < 0.005, "Illumination vs Horizons \(date)")
}

let newYorkZone = TimeZone(identifier: "America/New_York")!
let newYork = AstroLocation(latitude: 40.7128, longitude: -74.006)
let shortDay = WildlifeAstronomy.day(containing: instant("2026-03-08T16:00:00Z"), location: newYork, timeZone: newYorkZone)!
let longDay = WildlifeAstronomy.day(containing: instant("2026-11-01T16:00:00Z"), location: newYork, timeZone: newYorkZone)!
check(shortDay.end.timeIntervalSince(shortDay.start) == 23 * 3600, "Spring DST day must be 23 hours")
check(longDay.end.timeIntervalSince(longDay.start) == 25 * 3600, "Autumn DST day must be 25 hours")
for (longitude, offset) in [(179.7, 12 * 3600), (-179.7, -12 * 3600)] {
    let zone = TimeZone(secondsFromGMT: offset)!
    let day = WildlifeAstronomy.day(containing: instant("2026-08-19T12:00:00Z"), location: AstroLocation(latitude: 40, longitude: longitude), timeZone: zone)!
    let events = day.sunrise.rises + day.sunrise.sets + day.moon.rises + day.moon.sets + day.civil.rises + day.civil.sets
    check(!events.isEmpty && events.allSatisfy { $0 >= day.start && $0 < day.end }, "Antimeridian events must belong to requested civil day")
}
let lateMoon = WildlifeAstronomy.day(containing: instant("2026-09-30T16:00:00Z"), location: AstroLocation(latitude: 42.764767, longitude: -71.042023), timeZone: newYorkZone)!
near(lateMoon.moon.rises.first, "2026-10-01T00:23:00Z", tolerance: 180)
check(WildlifeAstronomy.day(containing: Date(), location: AstroLocation(latitude: .nan, longitude: 0), timeZone: utc) == nil, "Reject invalid coordinates")
check(WildlifeAstronomy.day(containing: instant("2200-01-01T12:00:00Z"), location: buenosAires, timeZone: utc) == nil, "Reject unsupported dates")

let ev = LightMeterMath.ev100(aperture: 16, seconds: 1.0 / 125, iso: 100)!
check(abs(ev - log2(32000)) < 0.000001, "EV100 reference")
check(abs(LightMeterMath.seconds(ev100: ev, aperture: 8, iso: 400)! - 1.0 / 2000) < 0.0000001, "Equivalent exposure")
check(abs(LightMeterMath.ev100(aperture: 16, seconds: 1.0 / 125, iso: 100, calibration: 1)! - ev - 1) < 0.00001, "Calibration sign")
check(LightMeterMath.ev100(aperture: 0, seconds: 1, iso: 100) == nil, "Invalid aperture")
check(LightMeterMath.ev100(aperture: 4, seconds: 0, iso: 100) == nil, "Invalid exposure duration")
check(LightMeterMath.seconds(ev100: .nan, aperture: 4, iso: 100) == nil, "Non-finite meter values")
let suggestionEV = LightMeterMath.ev100(aperture: 5.6, seconds: 1.0 / 800, iso: 800)!
let suggestion = MeterExposureAdvisor.recommend(ev100: suggestionEV, aperture: 5.6, seconds: 1.0 / 800)!
check(suggestion.iso == 800 && suggestion.shutterToken == "1/800", "Recommendation should recover reference camera settings")
check(suggestion.warning == nil && abs(suggestion.differenceEV) < 0.0001, "Exact ISO has no rounding error")
check(MeterExposureAdvisor.recommend(ev100: .nan, aperture: 5.6, seconds: 1.0 / 800) == nil, "Invalid meter suggestion is rejected")
check(MeterExposureAdvisor.recommend(ev100: -5, aperture: 8, seconds: 1.0 / 2000)?.warning != nil, "Insufficient light warning")
print("Astronomy and photometry: \(checks) checks passed")
