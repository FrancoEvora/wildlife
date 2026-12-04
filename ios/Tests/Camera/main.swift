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
let writable = CCAPICapability(path: iso, get: true, put: true)
let readonly = CCAPICapability(path: iso, get: true, put: false)
let response: [String: Any] = ["value": "2500", "ability": ["auto", "100", "2500"]]
assert(cameraSetting(response, id: "iso", title: "ISO", capability: writable)?.writable == true)
assert(cameraSetting(response, id: "iso", title: "ISO", capability: readonly)?.writable == false)
assert(cameraSetting(["value": "2500", "ability": []], id: "iso", title: "ISO", capability: writable)?.writable == false)
assert(cameraSetting(["value": "2500", "ability": ["100", "100"]], id: "iso", title: "ISO", capability: writable)?.writable == false)
assert(cameraSetting(["value": ["raw": "raw"]], id: "iso", title: "ISO", capability: writable) == nil)
assert(cameraSetting(response, id: "iso", title: "ISO", capability: writable)?.choices == ["auto", "100", "2500"])
print("24 verificações de origem, caminhos, conteúdo e permissões CCAPI aprovadas")
