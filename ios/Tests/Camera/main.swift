import Foundation

let base = URL(string: "http://192.168.1.2:8080")!
let path = "/ccapi/ver130/contents/sd/100CRNG5/NH7A8548.CR3"
assert(cameraRelativePath(path, base: base) == path)
assert(cameraRelativePath(base.absoluteString + path, base: base) == path)
assert(cameraRelativePath("http://192.168.1.3:8080" + path, base: base) == nil)
assert(cameraRelativePath("http://192.168.1.2:8081" + path, base: base) == nil)
assert(cameraRelativePath("http://user:password@192.168.1.2:8080" + path, base: base) == nil)
assert(cameraRelativePath("//outside.example" + path, base: base) == nil)
assert(cameraRelativePath(path + "?kind=display", base: base) == nil)
assert(cameraRelativePath(path + "#fragment", base: base) == nil)
assert(cameraRelativePath("/ccapi/../private/file.jpg", base: base) == nil)
assert(cameraRelativePath("/ccapi/ver130/contents/sd/%2e%2e/file.jpg", base: base) == nil)
assert(cameraRelativePath("/ccapi/ver130/contents/sd/%252e%252e/file.jpg", base: base) == nil)
assert(cameraRelativePath("/ccapi/ver130/contents/sd/%5cfile.jpg", base: base) == nil)
assert(cameraContentPath("/ccapi/ver130/not-contents/sd/x.jpg", base: base) == nil)
assert(cameraContentPath("/ccapi/ver130/contents/sd", base: base) != nil)
let directory = "/ccapi/ver130/contents/sd/100CRNG5"
let entries = cameraContentEntries(["path": [path, path, directory + "/photo.JPG", directory + "/clip.MP4", "/ccapi/ver130/contents/cf/other.JPG", "https://external.example/a.jpg"]], parent: directory, base: base)
assert(entries.count == 2 && entries[0].isRAW && entries[1].isPhoto)
assert(CameraFile(path: "/ccapi/ver130/contents/sd/100CRNG5").isFolder)
let url = try cameraURL(path, base: base, query: [URLQueryItem(name: "kind", value: "display")])
assert(url.host == base.host && URLComponents(url: url, resolvingAgainstBaseURL: false)?.query == "kind=display")
let iso = "/ccapi/ver100/shooting/settings/iso"
let newerISO = "/ccapi/ver130/shooting/settings/iso"
let capabilities = cameraCapabilities(["ver100": [["path": iso, "get": true, "put": false], ["url": base.absoluteString + newerISO, "get": true, "put": true], ["path": "https://external.example/ccapi/ver100/shooting/settings/iso", "get": true, "put": true]]], base: base)
assert(capabilities.count == 2 && capabilities.first?.path == newerISO)
let controlPath = "/ccapi/ver130/shooting/control/shutterbutton"
let multiMethod = cameraCapabilities(["path": controlPath, "post": true, "get": false,
    "delete": true], base: base)
assert(multiMethod.count == 1 && multiMethod[0].post && multiMethod[0].delete && !multiMethod[0].put)
let mergedMethods = cameraCapabilities(["paths": [
    ["path": controlPath, "post": true],
    ["path": controlPath, "delete": true],
    ["path": controlPath, "get": true]]], base: base)
assert(mergedMethods.count == 1 && mergedMethods[0].post && mergedMethods[0].delete && mergedMethods[0].get)

let writable = CCAPICapability(path: iso, get: true, put: true)
let readonly = CCAPICapability(path: iso, get: true, put: false)
let response: [String: Any] = ["value": "2500", "ability": ["auto", "100", "2500"]]
assert(cameraSetting(response, id: "iso", title: "ISO", capability: writable)?.writable == true)
assert(cameraSetting(response, id: "iso", title: "ISO", capability: readonly)?.writable == false)
assert(cameraSetting(["value": "2500", "ability": []], id: "iso", title: "ISO", capability: writable)?.writable == false)
assert(cameraSetting(["value": "2500", "ability": ["100", "100"]], id: "iso", title: "ISO", capability: writable)?.writable == false)
assert(cameraSetting(["value": ["raw": "raw"]], id: "iso", title: "ISO", capability: writable) == nil)
assert(cameraSetting(response, id: "iso", title: "ISO", capability: writable)?.choices == ["auto", "100", "2500"])

// Profile regressions: replacement must retain camera readings, never another
// profile's uncommitted selections. Values must come from exact abilities.
func setting(_ id: String, _ value: String, _ choices: [String], writable: Bool = true) -> CameraSetting {
    CameraSetting(id: id, title: id, path: "/ccapi/ver100/shooting/settings/" + id,
                  value: value, choices: choices, writable: writable, note: "")
}
let cameraSettings = [
    setting("tv", "1/500", ["1/250", "1/500", "1/800", "1/2000", "1\""]),
    setting("av", "4.0", ["4.0", "8"]),
    setting("iso", "400", ["100", "400", "auto"]),
    setting("afoperation", "oneshot", ["oneshot", "Servo"]),
    setting("shootingmodedial", "Av", ["Av", "M"])
]
assert(cameraProfileNames.count == 6 && cameraProfileNames.allSatisfy { !cameraProfileCandidates($0).isEmpty })
assert(cameraProfileCandidates("Aves em voo") == ["tv": "1/2000", "iso": "auto", "afoperation": "servo"])
assert(cameraProfileCandidates("Aves pousadas") == ["tv": "1/800", "iso": "auto"])
assert(cameraProfileCandidates("Macro") == ["tv": "1/250", "av": "8.0", "iso": "auto"])
assert(cameraProfileCandidates("Paisagem") == ["av": "8.0", "iso": "100"])
let macro = stageCameraProfile(name: "Macro", settings: cameraSettings)
assert(macro.selectedValues["av"] == "8") // Uses the advertised equivalent, not manufactured "8.0".
assert(macro.selectedValues["tv"] == "1/250" && macro.skipped.isEmpty)
let perched = stageCameraProfile(name: "Aves pousadas", settings: cameraSettings)
assert(perched.selectedValues["av"] == "4.0") // Unapplied f/8 from Macro cannot leak.
assert(perched.selectedValues["afoperation"] == "oneshot")
assert(perched.selectedValues["tv"] == "1/800" && perched.selectedValues["iso"] == "auto")
let flight = stageCameraProfile(name: "Aves em voo", settings: cameraSettings)
assert(flight.selectedValues["afoperation"] == "Servo")
assert(flight.selectedValues["av"] == "4.0")
assert(flight.selected.allSatisfy { change in cameraSettings.first(where: { $0.id == change.id })!.choices.contains(change.to) })

let limitedSettings = [
    setting("tv", "1/1600", ["1/1600", "1/2500"]),
    setting("iso", "400", ["400", "800"]),
    setting("afoperation", "oneshot", ["oneshot", "servo"], writable: false)
]
let limitedFlight = stageCameraProfile(name: "Aves em voo", settings: limitedSettings)
assert(limitedFlight.selected.isEmpty && limitedFlight.skipped.count == 3)
assert(limitedFlight.selectedValues["tv"] == "1/1600") // No closest-value substitution.
assert(limitedFlight.selectedValues["iso"] == "400")
assert(limitedFlight.selectedValues["afoperation"] == "oneshot")
assert(resolveProfileValue("servo", for: setting("afoperation", "oneshot", ["servo_tracking"])) == nil)
assert(resolveProfileValue("auto", for: setting("iso", "100", ["100", "AUTO"])) == "AUTO")
assert(resolveProfileValue("8.0", for: setting("av", "4.0", ["4.0", "8.1"])) == nil)
assert(!cameraSettingValuesEquivalent("1/800", "1/1000", id: "tv"))
assert(!cameraSettingValuesEquivalent("8", "8.1", id: "av"))
assert(cameraSettingValuesEquivalent("8.0", "8", id: "av"))
assert(cameraSettingValuesEquivalent("1", "1\"", id: "tv"))
assert(!cameraSettingValuesEquivalent("bulb", "1", id: "tv"))

let night = stageCameraProfile(name: "Noturna", settings: cameraSettings)
assert(night.selectedValues["shootingmodedial"] == "M")
assert(night.selectedValues["tv"] == "1\"" && night.selectedValues["av"] == "8" && night.selectedValues["iso"] == "100")
let nightChanges = cameraPendingChanges(settings: cameraSettings, selectedValues: night.selectedValues)
assert(nightChanges.count == 4 && nightChanges.first?.id == "shootingmodedial")
assert(nightChanges.dropFirst().map(\.id) == ["tv", "av", "iso"])
let fixedDial = cameraSettings.map { item -> CameraSetting in
    var item = item
    if item.id == "shootingmodedial" { item.writable = false }
    return item
}
let restrictedNight = stageCameraProfile(name: "Noturna", settings: fixedDial)
assert(restrictedNight.selectedValues["shootingmodedial"] == "Av")
assert(!restrictedNight.selected.contains(where: { $0.id == "shootingmodedial" }) && restrictedNight.skipped.count == 1)

let manual = stageCameraProfile(name: "Lentes manuais", settings: cameraSettings)
assert(Set(manual.selected.map(\.id)) == Set(["tv", "iso"]))
assert(manual.selectedValues["afoperation"] == "oneshot" && manual.selectedValues["av"] == "4.0")
assert(manual.selectedValues["tv"] == "1/800" && manual.selectedValues["iso"] == "auto")
// A previously APPLIED aperture remains an actual camera value, not a stale draft.
var alreadyApplied = cameraSettings
alreadyApplied[1].value = "8"
let afterAppliedMacro = stageCameraProfile(name: "Aves pousadas", settings: alreadyApplied)
assert(afterAppliedMacro.selectedValues["av"] == "8")
// Equivalent readback spellings do not create false pending adjustments.
assert(cameraPendingChanges(settings: [setting("av", "8.0", ["8"])], selectedValues: ["av": "8"]).isEmpty)
let unknown = stageCameraProfile(name: "Desconhecido", settings: cameraSettings)
assert(unknown.selected.isEmpty && !unknown.skipped.isEmpty && unknown.selectedValues["tv"] == "1/500")
let lensPreset = CameraLensPreset(name: "Sigma 150–600", lens: "Sigma", values: ["tv":"1/2000","iso":"auto","av":"8.0"])
let stagedLens = stageCameraLensPreset(lensPreset, settings: cameraSettings)
assert(stagedLens.selectedValues["tv"] == "1/2000")
assert(stagedLens.selectedValues["av"] == "8" && stagedLens.selectedValues["iso"] == "auto")
let incompatible = CameraLensPreset(name: "Manual antiga", lens: "Takumar", values: ["afoperation":"servo","av":"22"])
let failLens = stageCameraLensPreset(incompatible, settings: limitedSettings)
assert(failLens.selected.isEmpty && failLens.skipped.count == 2)
assert(failLens.selectedValues["iso"] == "400")
print("Verificações de origem, caminhos, permissões, seis perfis, valores anunciados, troca de perfil e prioridade do modo aprovadas")
