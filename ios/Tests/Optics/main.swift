import Foundation
var tests = 0
func check(_ value: @autoclosure () -> Bool, _ note: String) { tests += 1; precondition(value(), note) }
func near(_ a: Double, _ b: Double, tolerance: Double = 1e-6) -> Bool { abs(a - b) <= tolerance }
var input = OpticsInput()
input.focalMM = 50; input.aperture = 8; input.distanceM = 10
let normal = OpticsMath.estimate(input)!
check(near(normal.hyperfocalM, 10.4666666667), "50mm f8 /0.03mm hyperfocal")
check(normal.nearM < 10 && normal.farM! > 10, "DOF brackets focus distance")
check(near(normal.horizontalAngleDegrees, 39.597752709), "36mm sensor and 50mm horizontal FOV")
input.distanceM = normal.hyperfocalM
let hyper = OpticsMath.estimate(input)!
check(hyper.farM == nil, "Focus at hyperfocal reaches infinity")
check(near(hyper.nearM, normal.hyperfocalM / 2), "Near limit at hyperfocal is H/2")
input = OpticsInput(); let base = OpticsMath.estimate(input)!
input.extender = 2; let extended = OpticsMath.estimate(input)!
check(extended.effectiveFocalMM == base.effectiveFocalMM * 2, "2x extender doubles focal length")
check(extended.effectiveAperture == base.effectiveAperture * 2 && extended.extenderLightLossStops == 2, "2x loses two geometric stops")
check(extended.horizontalAngleDegrees < base.horizontalAngleDegrees, "2x narrows field of view")
input.distanceM = input.focalMM * input.extender / 1000
check(OpticsMath.estimate(input) == nil, "Focus at focal distance is invalid")
input = OpticsInput(); input.aperture = .nan
check(OpticsMath.estimate(input) == nil, "NaN cannot contaminate UI/calculation")
input = OpticsInput(); input.sensorWidthMM = 22.3; input.sensorHeightMM = 14.9
let crop = OpticsMath.estimate(input)!
check(crop.cropFactor > 1.60 && crop.cropFactor < 1.62, "Canon APS-C crop based on diagonal")
check(crop.effectiveAperture == base.effectiveAperture, "Crop never changes physical f-number")
let timestamp = PhotoEXIF.captureDate(date: "2026:12:04 12:00:00", subsecond: "125", offset: "-03:00")!
let utc = ISO8601DateFormatter().date(from: "2026-12-04T15:00:00Z")!
check(near(timestamp.timeIntervalSince(utc), 0.125), "EXIF offset and fractional seconds honored")
check(PhotoEXIF.captureDate(date: "invalid", subsecond: nil, offset: nil) == nil, "Invalid date rejected")
let first = UUID(), second = UUID(), other = UUID(), missing = UUID()
let frames = [BurstFrameKey(id:first, origin:"a", directory:"one", capturedAt:utc),
              BurstFrameKey(id:second, origin:"a", directory:"one", capturedAt:utc.addingTimeInterval(1)),
              BurstFrameKey(id:other, origin:"b", directory:"one", capturedAt:utc),
              BurstFrameKey(id:missing, origin:"a", directory:"one", capturedAt:nil)]
let groups = BurstGrouping.groups(frames)
check(groups.count == 3, "Origins and absent EXIF cannot merge")
check(groups.contains([first, second]), "Nearby known capture times grouped")
check(LensStatistics.median([1, 4, 2, 3, .nan]) == 2.5, "Finite robust median")
print("Optics: \(tests) geometry, extender, metadata and grouping checks passed")
