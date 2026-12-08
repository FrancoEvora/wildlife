import SwiftUI
import UniformTypeIdentifiers
@preconcurrency import UserNotifications

@MainActor final class TrainingStore: ObservableObject {
    @Published var data = AppData()
    @Published var error: String? = nil
    @Published var readFailed = false
    private let url: URL
    init() {
        url = FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("Ritmo/data.json")
        guard FileManager.default.fileExists(atPath:url.path) else { return }
        do {
            let decoded = try JSONDecoder().decode(AppData.self,from:Data(contentsOf:url))
            guard Coach.validate(decoded) else { throw CocoaError(.fileReadCorruptFile) }
            data = decoded
        } catch {
            readFailed = true
            self.error = "Não foi possível ler seus registros. O arquivo original foi preservado. Restaure uma cópia válida em Ajustes antes de continuar."
        }
    }
    @discardableResult func save() -> Bool {
        guard !readFailed else { return false }
        do { try write(data); WatchBridge.shared.publish(data); return true }
        catch { self.error = "Não foi possível salvar: \(error.localizedDescription). Exporte uma cópia antes de fechar o app."; return false }
    }
    private func write(_ value: AppData) throws {
        let encoded = try JSONEncoder().encode(value)
        try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try encoded.write(to:url,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
    }
    func restore(_ value: AppData) throws {
        guard Coach.validate(value) else { throw CocoaError(.fileReadCorruptFile) }
        try write(value)
        data = value; readFailed = false; error = nil; WatchBridge.shared.publish(data)
    }
    @discardableResult func configure(_ profile: Profile) -> Bool {
        guard !readFailed, data.active == nil, data.activeCardio == nil, profile.assessmentComplete else { return false }
        let previous = data
        data.profile = profile
        if profile.eligible { data.routines = Coach.generate(profile); data.planRevision = StrengthPlanner.revision; data.pendingCardio = nil }
        data.planCreated = Date()
        if save() { return true }
        data = previous
        return false
    }
    func start(_ routine: Routine, _ check: CheckIn) {
        guard data.active == nil, data.activeCardio == nil, !readFailed, !check.alarm, !check.pain, !routine.exercises.isEmpty else { return }
        data.active = Coach.makeSession(routine,data:data,checkIn:check); save()
    }
    @discardableResult func completeGuidedSet(exerciseID: UUID, setID: UUID, load: Double, reps: Int, rir: Int?) -> Bool {
        let previous = data
        guard data.recordGuidedSet(exerciseID:exerciseID,setID:setID,load:load,reps:reps,rir:rir) else { return false }
        let seconds = data.active?.exercises.first(where:{ $0.id == exerciseID })?.prescription.rest ?? 90
        if rest(seconds) { return true }
        data = previous
        return false
    }
    func finish() {
        guard var s = data.active, s.completedSets > 0 else { return }
        s.ended = Date()
        if !s.checkIn.pain && !s.checkIn.alarm && !s.exercises.contains(where:{ $0.pain }) {
            data.pendingCardio = data.routines.first(where:{ $0.id == s.routineID })?.cardio
        } else { data.pendingCardio = nil }
        data.sessions.append(s); data.active = nil; stopRest(); save()
    }
    @discardableResult func rest(_ seconds: Int) -> Bool {
        let until = Date().addingTimeInterval(Double(seconds))
        data.restUntil = until
        guard save() else { return false }
        let content = UNMutableNotificationContent()
        content.title = "Descanso concluído"
        content.body = "Reavalie sua disposição antes da próxima série."
        content.sound = .default
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers:["ritmo-rest"])
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized else { return }
            center.add(UNNotificationRequest(identifier:"ritmo-rest",content:content,trigger:UNTimeIntervalNotificationTrigger(timeInterval:Double(seconds),repeats:false)))
        }
        return true
    }
    func stopRest() {
        data.restUntil = nil
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers:["ritmo-rest"])
        save()
    }
    func export() -> BackupDocument { BackupDocument(bytes:(try? JSONEncoder().encode(data)) ?? Data()) }
    var planText: String {
        let rows = data.routines.map { r in
            "\(r.name) · \(r.subtitle)\n" + r.exercises.map { p in "• \(p.exercise.name): \(p.sets) × \(p.lower)–\(p.upper) repetições · \(p.rest)s de descanso\n  \(p.exercise.cue)" }.joined(separator:"\n") + (r.cardio.map { "\nAeróbico: \($0.activity.name) · \($0.minutes) min\n\($0.outline)\n\($0.intensity)" } ?? "")
        }.joined(separator:"\n\n")
        return "RITMO · Ficha de treino\nObjetivo: ganhar massa muscular e reduzir gordura\n\(data.profile.weeklyOutline)\n\n\(rows)\n\n\(CardioCoach.separatePlans(data.profile).map { "Aeróbico: \($0.activity.name) · \($0.minutes) min · \($0.outline)" }.joined(separator:"\n"))\n\nFicha inicial sugerida para revisão profissional. Cargas definidas pela execução e pelos registros, nunca pelo peso corporal. Interrompa exercícios dolorosos."
    }
}

struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var bytes: Data
    init(bytes: Data) { self.bytes = bytes }
    init(configuration: ReadConfiguration) throws { bytes = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents:bytes) }
}
