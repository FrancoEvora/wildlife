import Foundation

var checks = 0
func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    checks += 1
    precondition(condition(), message)
}

let image = FieldAttachment(kind: .image)
check(image.hasSafeFilename, "Generated image path is safe")
check(image.relativeFilename.hasSuffix(".jpg"), "Image is local JPEG copy")
let audio = FieldAttachment(kind: .audio, durationSeconds: 61.2)
check(audio.hasSafeFilename && audio.relativeFilename.hasSuffix(".m4a"), "Audio uses bounded M4A filename")
check(audio.durationText == "1:01", "Audio duration is presented consistently")
var unsafe = image
unsafe.relativeFilename = "../outside.jpg"
check(!unsafe.hasSafeFilename, "Path traversal must be rejected")
unsafe.relativeFilename = image.id.uuidString + ".m4a"
check(!unsafe.hasSafeFilename, "Kind and extension must agree")
unsafe.relativeFilename = UUID().uuidString + ".jpg"
check(!unsafe.hasSafeFilename, "Filename must belong to attachment identity")
var invalidDuration = audio
invalidDuration.durationSeconds = .infinity
check(invalidDuration.durationText.isEmpty, "Non-finite duration must not reach Int conversion")
invalidDuration.durationSeconds = -1
check(invalidDuration.durationText.isEmpty, "Negative duration is invalid")
let label = FieldSoundLabel(identifier: "bird_chirp_tweet", confidence: 0.8, offsetSeconds: 4.5, durationSeconds: 1.5)
check(label.title == "Canto de ave", "Generic label remains generic, not species")
var classified = audio
classified.soundLabels = [label]
let encoded = try JSONEncoder().encode(classified)
let decoded = try JSONDecoder().decode(FieldAttachment.self, from: encoded)
check(decoded == classified, "Attachment metadata and time-localized labels survive persistence")
check(image.soundLabels == nil, "Unanalyzed is distinct from an empty analysis")
print("Field media: \(checks) checks passed")
