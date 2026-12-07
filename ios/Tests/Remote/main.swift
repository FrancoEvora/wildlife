import Foundation

func require(_ value: @autoclosure () -> Bool, _ message: String) {
    precondition(value(), message)
}
let base = URL(string: "http://192.168.1.2:8080")!
func endpoint(_ suffix: String, get: Bool = false, put: Bool = false, post: Bool = false, delete: Bool = false, version: Int = 100) -> [String: Any] {
    ["path": "/ccapi/ver\(version)" + suffix, "get": get, "put": put, "post": post, "delete": delete]
}
let advertised = [
    endpoint("/shooting/liveview", post: true, delete: true),
    endpoint("/shooting/liveview/flip", get: true),
    endpoint("/shooting/control/shutterbutton", post: true),
    endpoint("/shooting/control/recbutton", post: true),
    endpoint("/shooting/control/af", post: true),
    endpoint("/shooting/control/drivefocus", post: true),
    endpoint("/shooting/settings/lvzoom", get: true, put: true),
    endpoint("/devicestatus/temperature", get: true)
]
let routes = CameraRemoteRoutes(announced: cameraCapabilities(["api": advertised], base: base))
require(routes.canLiveView, "Live View requires advertised start, frame and stop")
require(routes.still?.method == .post, "A camera-advertised shutter POST is required")
require(routes.record != nil && routes.driveFocus != nil && routes.af != nil, "Remote command gates")
require(routes.temperature != nil && routes.lvZoom != nil, "Read-only and zoom operations")
require(!routes.features.isEmpty, "Feature checklist")
let noStop = CameraRemoteRoutes(announced: cameraCapabilities(["api": [
    endpoint("/shooting/liveview", get: true),
    endpoint("/shooting/liveview/flip", get: true)
]], base: base))
require(!noStop.canLiveView, "Never start Live View without advertised safe stop")
let mismatchedVersion = CameraRemoteRoutes(announced: cameraCapabilities(["api": [
    endpoint("/shooting/liveview", post: true, delete: true, version: 100),
    endpoint("/shooting/liveview/flip", get: true, version: 130)
]], base: base))
require(!mismatchedVersion.canLiveView, "Start/frames must be in the same CCAPI version")
let inactiveShutter = CameraRemoteRoutes(announced: cameraCapabilities(["api": [
    endpoint("/shooting/control/shutterbutton", get: true)
]], base: base))
require(inactiveShutter.still == nil, "GET never authorizes a remote shutter POST")
require((CameraRemotePayload.shutter(autofocus: false)["af"] as? Bool) == false, "Explicit single capture payload")
require((CameraRemotePayload.record(start: false)["action"] as? String) == "stop", "Explicit video stop")
require((CameraRemotePayload.liveStop["liveviewsize"] as? String) == "off", "Canon safe Live View stop payload")
require(CameraRemotePayload.focus(direction: "near", magnitude: 2) != nil, "Known focus step")
require(CameraRemotePayload.focus(direction: "left", magnitude: 2) == nil, "Reject arbitrary focus command")
require(IntervalCapturePlan(count: 12, intervalSeconds: 5, autofocus: false).isValid, "Normal interval plan")
require(!IntervalCapturePlan(count: 1000, intervalSeconds: 2, autofocus: false).isValid, "Prevent unbounded camera triggering")
require(!IntervalCapturePlan(count: 2, intervalSeconds: 0.1, autofocus: false).isValid, "Prevent overwhelming camera")
require(!IntervalCapturePlan(count: 50, intervalSeconds: 3600, autofocus: false).isValid, "Limit total interval schedule")
let dark = [UInt8](repeating: 2, count: 100)
let bright = [UInt8](repeating: 120, count: 100)
require(RemoteMotionMath.changedFraction(dark, dark) == 0, "No false motion on equal samples")
require(RemoteMotionMath.changedFraction(dark, bright) == 1, "Strong motion score")
require(RemoteMotionMath.changedFraction(dark, []) == nil, "Mismatched samples rejected")
require(RemoteMotionMath.shouldTrigger(fraction: 0.5, sensitivity: 0.15, elapsed: 10), "User-armed motion threshold")
require(!RemoteMotionMath.shouldTrigger(fraction: 0.5, sensitivity: 0.15, elapsed: 2), "Motion requires cooldown")

let reference = CameraHDRMath.plan(base: "1/500", abilities: ["1/1000", "1/800", "1/500", "1/250", "1/125"])
require(reference?.steps == ["1/1000", "1/500", "1/250"], "HDR must preserve camera-advertised stops")
require(reference?.original == "1/500", "HDR must retain original token")
require(CameraHDRMath.plan(base: "1/500", abilities: ["1/500", "1/250"]) == nil, "Missing dark stop disables HDR")
require(CameraHDRMath.plan(base: "bulb", abilities: ["bulb", "1/1", "1/2"]) == nil, "Bulb unsupported")
require(CameraHDRMath.seconds("1\"") == 1, "Canon one-second token")
require(CameraHDRMath.seconds("1/1000") == 0.001, "Fraction tokens")
require(CameraHDRMath.seconds("1/0") == nil, "Invalid denominator")
print("Remote CCAPI: capability gating, version matching, payloads, interval safety, motion and 3-shot HDR passed")
