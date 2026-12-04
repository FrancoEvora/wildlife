import Foundation

enum FieldAttachmentKind: String, Codable, Hashable, Sendable {
    case image, audio
    var title: String { self == .image ? "Foto do iPhone" : "Gravação de campo" }
    var fileExtension: String { self == .image ? "jpg" : "m4a" }
}

struct FieldSoundLabel: Codable, Hashable, Identifiable, Sendable {
    var identifier: String
    var confidence: Double
    var offsetSeconds: Double
    var durationSeconds: Double
    var id: String { identifier }

    var title: String {
        let names: [String: String] = [
            "bird": "Ave", "bird_chirp_tweet": "Canto de ave", "bird_squawk": "Vocalização de ave",
            "bird_singing": "Ave cantando", "birds_chirping": "Aves vocalizando", "crow_caw": "Corvídeo vocalizando",
            "owl_hoot": "Coruja vocalizando", "insect": "Inseto", "insect_buzz": "Zumbido de inseto",
            "cricket": "Grilo", "frog": "Sapo ou rã", "water": "Água", "stream": "Córrego",
            "rain": "Chuva", "wind": "Vento", "wind_noise": "Ruído de vento", "rustle": "Folhagem ou atrito",
            "speech": "Fala", "human_voice": "Voz humana", "dog_bark": "Latido", "bark": "Latido",
            "car": "Veículo", "engine": "Motor", "vehicle": "Veículo", "footsteps": "Passos",
            "silence": "Silêncio", "music": "Música", "camera": "Câmera", "camera_shutter": "Obturador de câmera"
        ]
        return names[identifier] ?? identifier.replacingOccurrences(of: "_", with: " ").capitalized
    }
}

struct FieldAttachment: Codable, Identifiable, Hashable, Sendable {
    var id: UUID
    var kind: FieldAttachmentKind
    var relativeFilename: String
    var createdAt: Date
    var durationSeconds: Double?
    var soundLabels: [FieldSoundLabel]?

    init(id: UUID = UUID(), kind: FieldAttachmentKind, createdAt: Date = Date(),
         durationSeconds: Double? = nil, soundLabels: [FieldSoundLabel]? = nil) {
        self.id = id
        self.kind = kind
        self.relativeFilename = id.uuidString + "." + kind.fileExtension
        self.createdAt = createdAt
        self.durationSeconds = durationSeconds
        self.soundLabels = soundLabels
    }

    var hasSafeFilename: Bool {
        relativeFilename == id.uuidString + "." + kind.fileExtension
    }

    var durationText: String {
        guard let seconds = durationSeconds, seconds.isFinite, seconds >= 0 else { return "" }
        let value = Int(min(seconds, 120).rounded())
        return String(format: "%d:%02d", value / 60, value % 60)
    }
}
