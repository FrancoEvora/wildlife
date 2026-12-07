import Foundation

struct PulseReading: Equatable {
    enum Origin: Equatable { case health, live }
    let bpm: Double
    let date: Date
    let source: String
    let origin: Origin
    var valid: Bool { bpm.isFinite && bpm > 0 && bpm < 1000 }
    func age(at now: Date) -> TimeInterval { now.timeIntervalSince(date) }
    func usable(at now: Date) -> Bool { valid && age(at:now) >= -5 }
    func isLive(at now: Date) -> Bool { origin == .live && usable(at:now) && age(at:now) <= 30 }
    func status(at now: Date) -> String {
        if origin == .live { return isLive(at:now) ? "Ao vivo · recebido do Watch" : "Transmissão interrompida" }
        return age(at:now) <= 60 ? "Leitura recente do Saúde" : "Leitura anterior · desatualizada"
    }
    static func fromWatch(bpm: Double?, timestamp: Double?, now: Date) -> PulseReading? {
        guard let bpm, let timestamp, timestamp.isFinite else { return nil }
        let reading = PulseReading(bpm:bpm,date:Date(timeIntervalSince1970:timestamp),source:"Ritmo no Apple Watch",origin:.live)
        return reading.usable(at:now) ? reading : nil
    }
    static func displayed(live: PulseReading?, health: PulseReading?, now: Date) -> PulseReading? {
        if let live, live.isLive(at:now) { return live }
        // Health data must never inherit the live label, even when just synchronized.
        if let health, health.usable(at:now), health.origin == .health { return health }
        return nil
    }
}
