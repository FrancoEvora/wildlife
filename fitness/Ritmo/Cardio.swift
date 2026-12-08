import Foundation

enum CardioActivity: String, Codable, CaseIterable, Identifiable {
    case walk, treadmill, bike, elliptical
    var id: String { rawValue }
    var name: String { switch self { case .walk: return "Caminhada ao ar livre"; case .treadmill: return "Caminhada na esteira"; case .bike: return "Bike indoor"; case .elliptical: return "Elíptico" } }
    var symbol: String { switch self { case .walk,.treadmill: return "figure.walk"; case .bike: return "figure.indoor.cycle"; case .elliptical: return "figure.elliptical" } }
    var guidance: String { switch self {
    case .walk: return "Escolha um percurso plano e seguro. Caminhe com passos confortáveis e postura natural. Reduza o ritmo se não conseguir conversar."
    case .treadmill: return "Aprenda os comandos e use o dispositivo de segurança. Comece devagar, sem inclinação. Ajuste a velocidade ao seu esforço; não há velocidade universal."
    case .bike: return "Ajuste o banco para manter leve flexão do joelho no ponto mais baixo. Mantenha o quadril estável e pedale sentado com resistência confortável. Não é uma aula de spinning com sprints. Peça ajuda para regular o aparelho."
    case .elliptical: return "Aprenda a subir, parar e descer com segurança. Mantenha os pés apoiados e a postura estável, com resistência baixa no início. Evite se pendurar nos apoios."
    } }
}
enum CardioPlacement: String, Codable, CaseIterable { case afterStrength = "Após musculação", separate = "Dias separados" }
struct CardioPreferences: Codable, Equatable {
    var enabled = true
    var activities: [CardioActivity] = [.walk]
    var placement = CardioPlacement.afterStrength
    var regular = false
    var valid: Bool { Set(activities).count == activities.count && (!enabled || !activities.isEmpty) }
}
struct CardioPrescription: Codable, Equatable, Identifiable {
    var id = UUID()
    var activity: CardioActivity
    var minutes: Int
    var easy = true
    var valid: Bool { (8...40).contains(minutes) }
    var warmup: Int { minutes >= 20 ? 5 : 3 }
    var cooldown: Int { minutes >= 20 ? 5 : 2 }
    var mainMinutes: Int { minutes - warmup - cooldown }
    var intensity: String { easy ? "Leve · esforço 3–4 de 10, conversando confortavelmente" : "Moderado · esforço 5–6 de 10; consegue conversar, mas cantar fica difícil" }
    var outline: String { "\(warmup) min leve + \(mainMinutes) min \(easy ? "confortável" : "moderado") + \(cooldown) min desacelerando" }
    func phase(at seconds: TimeInterval) -> String {
        if seconds < Double(warmup*60) { return "Aquecimento · comece leve" }
        if seconds < Double((minutes-cooldown)*60) { return "Parte principal · \(intensity)" }
        if seconds < Double(minutes*60) { return "Desaceleração · reduza gradualmente" }
        return "Tempo planejado atingido · confirme o que realizou"
    }
}
struct CardioSession: Codable, Equatable, Identifiable {
    var id = UUID()
    var plan: CardioPrescription
    var started = Date()
    var ended: Date? = nil
    var accumulated: TimeInterval = 0
    var runningSince: Date? = nil
    var effort: Int? = nil
    var discomfort = false
    var note = ""
    func elapsed(at now: Date = Date()) -> TimeInterval { accumulated + (runningSince.map { max(0,now.timeIntervalSince($0)) } ?? 0) }
    mutating func pause(at now: Date = Date()) { accumulated = min(21600,elapsed(at:now)); runningSince = nil }
    mutating func resume(at now: Date = Date()) { guard ended == nil, !discomfort, runningSince == nil else { return }; runningSince = now }
    var valid: Bool { plan.valid && accumulated.isFinite && (0...21600).contains(accumulated) && (effort == nil || (0...10).contains(effort!)) && (ended == nil || (runningSince == nil && accumulated > 0 && ended! >= started)) }
}
enum CardioCoach {
    static func nextPlan(_ data: AppData) -> CardioPrescription? {
        guard data.profile.eligible, let preferences = data.profile.cardio, preferences.enabled, preferences.valid else { return nil }
        if let pending = data.pendingCardio, pending.valid, preferences.activities.contains(pending.activity) { return pending }
        return prescription(data.profile,index:(data.cardioSessions ?? []).count,separate:preferences.placement == .separate)
    }
    static func duration(_ p: Profile,separate: Bool) -> Int {
        let regular = p.cardio?.regular == true
        if separate { return regular ? 25 : 15 }
        return regular ? (p.minutes >= 60 ? 20 : (p.minutes >= 45 ? 15 : 10)) : 10
    }
    static func prescription(_ p: Profile,index: Int,separate: Bool,easy: Bool = false) -> CardioPrescription? {
        guard p.eligible, let preferences = p.cardio, preferences.enabled, preferences.valid else { return nil }
        let activities = preferences.activities
        return CardioPrescription(activity:activities[max(0,index) % activities.count],minutes:duration(p,separate:separate),easy:easy || !preferences.regular)
    }
    static func separatePlans(_ p: Profile) -> [CardioPrescription] {
        guard p.cardio?.placement == .separate else { return [] }
        return (0..<2).compactMap { prescription(p,index:$0,separate:true) }
    }
    static func weeklySeconds(_ d: AppData,now: Date = Date(),calendar: Calendar = .current) -> TimeInterval {
        let start = calendar.dateInterval(of:.weekOfYear,for:now)?.start ?? now
        return (d.cardioSessions ?? []).filter { $0.ended != nil && $0.started >= start && $0.started <= now }.reduce(0) { $0+$1.accumulated }
    }
}
extension AppData {
    mutating func beginCardio(_ plan: CardioPrescription,check: CheckIn,now: Date = Date()) -> Bool {
        guard profile.eligible, active == nil, activeCardio == nil, !check.pain, !check.alarm, plan.valid,
              profile.cardio?.enabled == true, profile.cardio?.activities.contains(plan.activity) == true else { return false }
        var adjusted = plan
        if check.light { adjusted.easy = true; adjusted.minutes = min(10,plan.minutes) }
        activeCardio = CardioSession(plan:adjusted,started:now,runningSince:now)
        return true
    }
    mutating func finishCardio(effort: Int?,note: String,actualSeconds: TimeInterval? = nil,now: Date = Date()) -> Bool {
        guard var current = activeCardio, effort == nil || (0...10).contains(effort!) else { return false }
        current.pause(at:now)
        if let seconds = actualSeconds {
            guard seconds.isFinite, seconds > 0, seconds <= current.accumulated else { return false }
            current.accumulated = seconds
        }
        current.ended = now; current.effort = effort; current.note = note
        guard current.valid else { return false }
        cardioSessions = (cardioSessions ?? []) + [current]
        activeCardio = nil
        if pendingCardio?.id == current.plan.id { pendingCardio = nil }
        return true
    }
}
