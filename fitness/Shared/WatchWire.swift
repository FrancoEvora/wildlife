import Foundation

struct WatchSnapshot: Codable {
    var sessionID: UUID?
    var exerciseID: UUID?
    var setID: UUID?
    var title = "Ritmo · Arisa"
    var exercise = "Prepare o treino no iPhone"
    var setNumber = 0
    var lower = 8
    var upper = 12
    var load: Double? = nil
    var restUntil: Date? = nil
    var canRecord = false
    var completedSets = 0
    var updatedAt = Date()
}
struct WatchSetAction: Codable {
    var commandID = UUID()
    var sessionID: UUID
    var exerciseID: UUID
    var setID: UUID
    var load: Double
    var reps: Int
    var rir: Int?
}
