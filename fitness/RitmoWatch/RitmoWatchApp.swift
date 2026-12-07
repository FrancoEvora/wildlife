import SwiftUI
import WatchKit
import WatchConnectivity
import HealthKit

@main struct RitmoWatchApp: App {
    @StateObject private var workout = WatchWorkout()
    var body: some Scene { WindowGroup { WatchTrainingView().environmentObject(workout) } }
}

@MainActor final class WatchWorkout: NSObject, ObservableObject, WCSessionDelegate, HKWorkoutSessionDelegate, HKLiveWorkoutBuilderDelegate {
    @Published var snapshot = WatchSnapshot()
    @Published var reachable = false
    @Published var running = false
    @Published var finishing = false
    @Published var starting = false
    @Published var pendingSave = false
    private var collectionEnded = false
    @Published var heartRate: Double? = nil
    private var heartRateAt: Date? = nil
    @Published var calories: Double? = nil
    @Published var message = "Abra a ficha no iPhone."
    private let health = HKHealthStore()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var workoutSessionID: UUID?
    private var lastHaptic: Date?
    private var ticker: Timer?
    private let idURL = FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent("workout-id.txt")
    override init() {
        super.init()
        WCSession.default.delegate = self; WCSession.default.activate()
        ticker = Timer.scheduledTimer(withTimeInterval:1,repeats:true) { _ in Task { @MainActor in
            guard let end = self.snapshot.restUntil, end <= Date(), end != self.lastHaptic else { return }
            self.lastHaptic = end
            if Date().timeIntervalSince(end) < 5 { WKInterfaceDevice.current().play(.notification) }
        } }
        health.recoverActiveWorkoutSession { s,_ in Task { @MainActor in
            guard let s else { return }
            self.workoutSessionID = (try? String(contentsOf:self.idURL,encoding:.utf8)).flatMap(UUID.init(uuidString:))
            self.bind(s); self.running = s.state == .running || s.state == .paused; self.message = "Sessão do relógio recuperada."
        } }
    }
    private func bind(_ s: HKWorkoutSession) {
        session = s; builder = s.associatedWorkoutBuilder(); session?.delegate = self; builder?.delegate = self
        builder?.dataSource = HKLiveWorkoutDataSource(healthStore:health,workoutConfiguration:s.workoutConfiguration)
    }
    func start() async {
        guard !running, !finishing, !starting, builder == nil, let id = snapshot.sessionID else { return }
        starting = true
        defer { starting = false }
        do {
            let hr = HKQuantityType.quantityType(forIdentifier:.heartRate)!
            let energy = HKQuantityType.quantityType(forIdentifier:.activeEnergyBurned)!
            try await health.requestAuthorization(toShare:[HKObjectType.workoutType(),energy],read:[hr,energy])
            guard health.authorizationStatus(for:HKObjectType.workoutType()) == .sharingAuthorized else { message = "Autorize a gravação de treinos no Saúde para iniciar."; return }
            let configuration = HKWorkoutConfiguration(); configuration.activityType = .traditionalStrengthTraining; configuration.locationType = .indoor
            let s = try HKWorkoutSession(healthStore:health,configuration:configuration)
            workoutSessionID = id; try id.uuidString.write(to:idURL,atomically:true,encoding:.utf8)
            bind(s); collectionEnded = false; heartRate = nil; heartRateAt = nil; calories = nil
            let start = Date(); s.startActivity(with:start)
            try await builder!.beginCollection(at:start)
            running = true; message = "Treino em andamento no Saúde."
        } catch { message = "Não foi possível iniciar: \(error.localizedDescription)"; session?.end(); session = nil; builder = nil; running = false }
    }
    func record(load:Double,reps:Int,rir:Int?) {
        guard reachable, let sid = snapshot.sessionID, let eid = snapshot.exerciseID, let set = snapshot.setID else { message = "Abra o Ritmo no iPhone para registrar a série."; return }
        let action = WatchSetAction(sessionID:sid,exerciseID:eid,setID:set,load:load,reps:reps,rir:rir)
        guard let bytes = try? JSONEncoder().encode(action) else { return }
        WCSession.default.sendMessage(["action":bytes],replyHandler:{ reply in Task { @MainActor in
            self.message = reply["message"] as? String ?? "Recebido."
            if reply["ok"] as? Bool == true { WKInterfaceDevice.current().play(.success) }
        } },errorHandler:{ error in Task { @MainActor in self.message = "Série não enviada. Confira a conexão e tente novamente." } })
    }
    func refresh() {
        reachable = WCSession.default.isReachable
        if reachable { WCSession.default.sendMessage(["refresh":true],replyHandler:{ _ in },errorHandler:{ _ in }) }
    }
    func finish() {
        guard !finishing, let builder, let sid = workoutSessionID else { return }
        finishing = true; session?.end()
        Task { @MainActor in
            do {
                if !self.collectionEnded { try await builder.endCollection(at:Date()); self.collectionEnded = true }
                let workout = try await builder.finishWorkout()
                guard workout != nil else { throw CocoaError(.fileWriteUnknown) }
                var result: [String:Any] = ["sessionID":sid.uuidString,"savedWorkout":true]
                if let q = builder.statistics(for:HKQuantityType.quantityType(forIdentifier:.heartRate)!)?.averageQuantity() { result["averageHR"] = q.doubleValue(for:HKUnit.count().unitDivided(by:.minute())) }
                if let calories = self.calories { result["energy"] = calories }
                WCSession.default.transferUserInfo(result)
                self.message = "Treino salvo no Saúde. O iPhone receberá o resumo quando conectar."
                self.session = nil; self.builder = nil; self.workoutSessionID = nil
                try? FileManager.default.removeItem(at:self.idURL)
                self.running = false; self.finishing = false; self.pendingSave = false
                WKInterfaceDevice.current().play(.success)
            } catch { self.message = "Não consegui salvar no Saúde: \(error.localizedDescription). Tente novamente."; self.finishing = false; self.running = false; self.pendingSave = true }
        }
    }
    private func receive(_ context: [String:Any]) {
        guard let bytes = context["snapshot"] as? Data, let incoming = try? JSONDecoder().decode(WatchSnapshot.self,from:bytes), incoming.updatedAt >= snapshot.updatedAt || snapshot.sessionID == nil else { return }
        if running, let sid = workoutSessionID, incoming.sessionID != sid { finish() }
        snapshot = incoming
    }
    nonisolated func session(_ session: WCSession,activationDidCompleteWith activationState:WCSessionActivationState,error:Error?) { Task { @MainActor in self.reachable = session.isReachable; self.receive(session.receivedApplicationContext) } }
    nonisolated func sessionReachabilityDidChange(_ session:WCSession) { Task { @MainActor in self.reachable = session.isReachable; self.refresh() } }
    nonisolated func session(_ session:WCSession,didReceiveApplicationContext applicationContext:[String:Any]) { Task { @MainActor in self.receive(applicationContext) } }
    nonisolated func workoutSession(_ workoutSession:HKWorkoutSession,didChangeTo toState:HKWorkoutSessionState,from fromState:HKWorkoutSessionState,date:Date) { Task { @MainActor in self.running = toState == .running || toState == .paused; if toState == .ended && !self.finishing { self.finish() } } }
    nonisolated func workoutSession(_ workoutSession:HKWorkoutSession,didFailWithError error:Error) { Task { @MainActor in self.message = error.localizedDescription; self.running = false } }
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder:HKLiveWorkoutBuilder) {}
    nonisolated func workoutBuilder(_ workoutBuilder:HKLiveWorkoutBuilder,didCollectDataOf collectedTypes:Set<HKSampleType>) {
        Task { @MainActor in
            for type in collectedTypes {
                guard let quantity = type as? HKQuantityType, let statistics = workoutBuilder.statistics(for:quantity) else { continue }
                if quantity.identifier == HKQuantityTypeIdentifier.heartRate.rawValue { self.heartRate = statistics.mostRecentQuantity()?.doubleValue(for:HKUnit.count().unitDivided(by:.minute())); self.heartRateAt = statistics.mostRecentQuantityDateInterval()?.end }
                if quantity.identifier == HKQuantityTypeIdentifier.activeEnergyBurned.rawValue { self.calories = statistics.sumQuantity()?.doubleValue(for:.kilocalorie()) }
            }
            guard WCSession.default.isReachable, let id = self.workoutSessionID else { return }
            var metrics: [String:Any] = ["sessionID":id.uuidString]
            if let hr = self.heartRate, let at = self.heartRateAt { metrics["heartRate"] = hr; metrics["heartRateAt"] = at.timeIntervalSince1970 }
            if let kcal = self.calories { metrics["energy"] = kcal }
            WCSession.default.sendMessage(metrics,replyHandler:{ _ in },errorHandler:{ _ in })
        }
    }
}

struct WatchTrainingView: View {
    @EnvironmentObject var workout: WatchWorkout
    @State private var load = 0.0
    @State private var reps = 8
    @State private var rir = -1
    @State private var confirmFinish = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:14) {
                    Text("ARISA").font(.caption.bold()).foregroundStyle(.green)
                    Text(workout.snapshot.title).font(.headline)
                    if workout.snapshot.sessionID != nil {
                        if !workout.running && !workout.finishing && !workout.pendingSave { Button("Iniciar no Saúde") { Task { await workout.start() } }.tint(.green).disabled(workout.starting) }
                        HStack { Label(workout.heartRate.map { "\(Int($0))" } ?? "—",systemImage:"heart.fill").foregroundStyle(.red); Spacer(); Text(workout.calories.map { "\(Int($0)) kcal" } ?? "— kcal").font(.caption) }
                        Text("Calorias estimadas pelo Watch").font(.caption2).foregroundStyle(.secondary)
                        if let end = workout.snapshot.restUntil { TimelineView(.periodic(from:.now,by:1)) { c in let remaining = max(0,Int(ceil(end.timeIntervalSince(c.date)))); Text(remaining > 0 ? "Descanso \(remaining)s" : "Descanso concluído").font(.title3.bold()).foregroundStyle(.green) } }
                        Text(workout.snapshot.exercise).font(.headline)
                        if workout.snapshot.canRecord {
                            Text("Série \(workout.snapshot.setNumber) · \(workout.snapshot.lower)–\(workout.snapshot.upper) reps").font(.caption)
                            Stepper("\(load.formatted(.number.precision(.fractionLength(0...1)))) kg",value:$load,in:0...1000,step:0.5)
                            Stepper("\(reps) repetições",value:$reps,in:1...100)
                            Picker("Sobra",selection:$rir) { Text("Não sei").tag(-1); ForEach(0...5,id:\.self) { Text($0 == 5 ? "5+" : "\($0)").tag($0) } }
                            Button("Concluir série") { workout.record(load:load,reps:reps,rir:rir < 0 ? nil : rir) }.tint(.green).disabled(!workout.reachable)
                        }
                        if workout.running { Button("Finalizar treino") { confirmFinish = true }.tint(.orange) }
                    }
                    Text(workout.message).font(.caption).foregroundStyle(.secondary)
                    if !workout.reachable { Text("Séries: abra o Ritmo no iPhone para conectar.").font(.caption).foregroundStyle(.orange) }
                    Button("Atualizar") { workout.refresh() }
                    if workout.pendingSave && !workout.finishing { Button("Tentar salvar no Saúde") { workout.finish() }.tint(.orange) }
                    if workout.finishing { ProgressView("Salvando no Saúde…") }
                }.padding(.horizontal,4)
            }.navigationTitle("Ritmo")
            .onChange(of:workout.snapshot.setID) { _,_ in load = workout.snapshot.load ?? 0; reps = workout.snapshot.lower; rir = -1 }
            .confirmationDialog("Finalizar e salvar no Saúde?",isPresented:$confirmFinish,titleVisibility:.visible) { Button("Salvar treino") { workout.finish() } }
        }
    }
}
