import Foundation

var checks = 0
func check(_ condition: @autoclosure () -> Bool, _ reason: String) {
    checks += 1
    precondition(condition(), reason)
}
let path = "/ccapi/ver130/contents/sd/100CANON/IMG_0001.CR3"
let a = "http://192.168.1.2:8080"
let b = "http://192.168.1.3:8080"
let first = CameraPhotoMatchCandidate(id: UUID(), path: path, origin: a)
let second = CameraPhotoMatchCandidate(id: UUID(), path: path, origin: b)
let otherFolder = CameraPhotoMatchCandidate(id: UUID(), path: path.replacingOccurrences(of: "100CANON", with: "101CANON"), origin: a)

check(CameraPhotoMatching.resolve(CameraPhotoReference(path: path, origin: a), candidates: [first, second]) == .found(ids: [first.id], origin: a), "Known origin must exclude the same filename on another camera address")
check(CameraPhotoMatching.resolve(CameraPhotoReference(path: path, origin: a), candidates: [otherFolder]) == .none, "Matching by basename would incorrectly join different folders")
check(CameraPhotoMatching.resolve(CameraPhotoReference(path: path), candidates: [first, second]) == .ambiguous, "Legacy references must not guess among multiple origins")
let cachedFromOtherOrigin = CameraPhotoMatchCandidate(id: UUID(), path: path, origin: b)
check(CameraPhotoMatching.resolve(CameraPhotoReference(path: path), candidates: [first] + [cachedFromOtherOrigin]) == .ambiguous, "Legacy resolution must combine transferred files and cached previews before choosing")
check(CameraPhotoMatching.resolve(CameraPhotoReference(path: path), candidates: [first]) == .found(ids: [first.id], origin: a), "A unique exact local identity can resolve a legacy reference")
let anotherCopy = CameraPhotoMatchCandidate(id: UUID(), path: path, origin: a + "/")
check(CameraPhotoMatching.resolve(CameraPhotoReference(path: path), candidates: [first, anotherCopy]) == .found(ids: [first.id, anotherCopy.id], origin: a), "Multiple local copies of the same identity remain usable")
check(CameraPhotoMatching.resolve(CameraPhotoReference(path: path, origin: a), candidates: [second]) == .none, "Known-origin mismatch must never fall back to another address")
check(CameraPhotoMatching.resolve(CameraPhotoReference(path: path, origin: "http://example.com:8080"), candidates: [first]) == .invalid, "Invalid known origin must not be downgraded to legacy")
check(CameraPhotoReference(path: a + path, origin: a).canonicalPath == path, "A same-origin full CCAPI URL can normalize safely")
check(!CameraPhotoReference(path: b + path, origin: a).isValid, "Cross-origin full URL is rejected")
check(!CameraPhotoReference(path: path + "?kind=original", origin: a).isValid, "Query injection cannot change preview request type")
check(!CameraPhotoReference(path: "/ccapi/ver130/contents/sd/%2e%2e/image.jpg", origin: a).isValid, "Encoded traversal remains rejected")
check(!CameraPhotoReference(path: "/ccapi/ver130/contents/sd/100CANON", origin: a).isValid, "A folder is not a photograph")
let jpg = path.replacingOccurrences(of: ".CR3", with: ".JPG")
check(CameraPhotoMatching.resolve(CameraPhotoReference(path: jpg, origin: a), candidates: [first]) == .none, "RAW/JPEG stems are not substituted during preview identity matching")
check(CameraPhotoIdentity.normalizedOrigin("http://192.168.1.2/") == "http://192.168.1.2:80", "Default HTTP port canonicalizes consistently")
check(CameraPhotoIdentity(path: path, origin: a)!.cacheKey != CameraPhotoIdentity(path: path, origin: b)!.cacheKey, "Cache identity distinguishes endpoints")
check(CameraPhotoReference(path: path, origin: a).name == "IMG_0001.CR3", "Viewer title uses the full reference's filename")
print("Photo preview matching: \(checks) checks passed")
