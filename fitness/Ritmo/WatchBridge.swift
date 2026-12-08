import SwiftUI
import WatchConnectivity
import HealthKit

@MainActor final class WatchBridge: NSObject, ObservableObject, WCSessionDelegate {
    static let shared = WatchBridge()
    @Published var status = "Verificando Apple Watch…"
    @Published var syncIssue: String? = nil
    @Published var heartRate: Double? = nil
    @Published var energy: Double? = nil
    @Published var metricsAt: Date? = nil
    @Published var healthMessage = "Conecte para consultar os treinos autorizados no Saúde."
    @Published var healthWorkouts: [HKWorkout] = []
    private let health = HKHealthStore()
    private weak var store: TrainingStore?
    override init() {
        super.init()
        if WCSession.isSupported() { WCSession.default.delegate = self; WCSession.default.activate() }
    }
    func attach(_ store: TrainingStore) { self.store = store; publish(store.data); refreshStatus() }
    func refreshStatus() {
        guard WCSession.isSupported() else { status = "Watch não disponível"; return }
        let s = WCSession.default
        guard s.activationState == .activated else { status = "Preparando conexão com o Watch"; return }
        status = !s.isPaired ? "Nenhum Apple Watch pareado" : (!s.isWatchAppInstalled ? "Instale o Ritmo no app Watch do iPhone" : (s.isReachable ? "Apple Watch conectado" : "Apple Watch pareado · abra o Ritmo no relógio"))
    }
    func publish(_ data: AppData) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        refreshStatus()
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { syncIssue = nil; return }
        var snap = WatchSnapshot()
        if let active = data.active {
            snap.sessionID = active.id; snap.title = active.name; snap.completedSets = active.completedSets; snap.restUntil = data.restUntil
            if let e = active.exercises.first(where:{ !$0.pain && $0.sets.contains(where:{ !$0.done }) }), let i = e.sets.firstIndex(where:{ !$0.done }) {
                snap.exerciseID = e.id; snap.setID = e.sets[i].id; snap.exercise = e.prescription.exercise.name; snap.setNumber = i+1
                snap.lower = e.prescription.lower; snap.upper = e.prescription.upper; snap.load = e.sets[i].load; snap.canRecord = true
            } else { snap.exercise = "Séries registradas · revise no iPhone" }
        } else { heartRate = nil; energy = nil; metricsAt = nil }
        do { try session.updateApplicationContext(["snapshot":try JSONEncoder().encode(snap)]); syncIssue = nil }
        catch { syncIssue = "Sincronização pendente: \(error.localizedDescription). O treino continua disponível no iPhone." }
    }
    func connectHealth() async {
        guard HKHealthStore.isHealthDataAvailable() else { healthMessage = "Saúde indisponível neste aparelho."; return }
        do {
            try await health.requestAuthorization(toShare:[],read:[HKObjectType.workoutType()])
            healthMessage = "Consulta solicitada conforme suas escolhas no Saúde. A ausência de dados também pode significar acesso não concedido."
            refreshHealth()
        } catch { healthMessage = "Não foi possível acessar o Saúde: \(error.localizedDescription). Verifique as permissões e a assinatura do aplicativo." }
    }
    func refreshHealth() {
        let start = Date().addingTimeInterval(-30*86400)
        let predicate = HKQuery.predicateForSamples(withStart:start,end:Date())
        let query = HKSampleQuery(sampleType:HKObjectType.workoutType(),predicate:predicate,limit:5,sortDescriptors:[NSSortDescriptor(key:HKSampleSortIdentifierEndDate,ascending:false)]) { _,samples,error in
            Task { @MainActor in self.healthWorkouts = samples as? [HKWorkout] ?? []; if let error { self.healthMessage = error.localizedDescription } }
        }
        health.execute(query)
    }
    func openWatch() {
        guard HKHealthStore.isHealthDataAvailable() else { healthMessage = "Saúde indisponível."; return }
        let c = HKWorkoutConfiguration(); c.activityType = .traditionalStrengthTraining; c.locationType = .indoor
        health.startWatchApp(with:c) { success,error in Task { @MainActor in if !success { self.healthMessage = error?.localizedDescription ?? "Abra o Ritmo manualmente no Watch." } } }
    }
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) { Task { @MainActor in self.refreshStatus(); if let d = self.store?.data { self.publish(d) } } }
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    nonisolated func sessionReachabilityDidChange(_ session: WCSession) { Task { @MainActor in self.refreshStatus() } }
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) { Task { @MainActor in self.refreshStatus(); if let d = self.store?.data { self.publish(d) } } }
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String:Any], replyHandler: @escaping ([String:Any])->Void) {
        Task { @MainActor in
            guard let store = self.store, !store.readFailed else { replyHandler(["ok":false,"message":"Abra o aplicativo no iPhone."]); return }
            if let bytes = message["action"] as? Data, let a = try? JSONDecoder().decode(WatchSetAction.self,from:bytes) {
                let previous = store.data
                switch store.data.recordFromWatch(a) {
                case .applied(let rest):
                    if store.rest(rest) { replyHandler(["ok":true,"message":"Série salva no iPhone."]) }
                    else { store.data = previous; self.publish(previous); replyHandler(["ok":false,"message":"Não foi possível salvar. Confira o iPhone antes de continuar."]) }
                case .alreadySaved: replyHandler(["ok":true,"message":"Série já registrada."])
                case .rejected: replyHandler(["ok":false,"message":"Confira os dados e a sessão no iPhone."]); self.publish(store.data)
                }
            } else if message["refresh"] != nil { self.publish(store.data); replyHandler(["ok":true]) }
            else { self.receiveMetrics(message); replyHandler(["ok":true]) }
        }
    }
    nonisolated func session(_ session: WCSession,didReceiveUserInfo userInfo:[String:Any]) { Task { @MainActor in self.receiveMetrics(userInfo) } }
    private func receiveMetrics(_ message:[String:Any]) {
        guard let id = message["sessionID"] as? String, let uuid = UUID(uuidString:id), let store else { return }
        let hr = message["heartRate"] as? Double
        let kcal = message["energy"] as? Double
        if store.data.active?.id == uuid {
            if let reading = PulseReading.fromWatch(bpm:hr,timestamp:message["heartRateAt"] as? Double,now:Date()) { heartRate = reading.bpm; metricsAt = reading.date }
            if let kcal,kcal >= 0,kcal < 10000 { energy = kcal }
        }
        guard message["savedWorkout"] as? Bool == true else { return }
        let average = message["averageHR"] as? Double
        if store.data.active?.id == uuid {
            store.data.active?.watchAverageHR = average; store.data.active?.watchEnergy = kcal
            if (store.data.active?.completedSets ?? 0) > 0 { store.finish() } else { store.save() }
        } else if let i = store.data.sessions.firstIndex(where:{ $0.id == uuid }) {
            store.data.sessions[i].watchAverageHR = average; store.data.sessions[i].watchEnergy = kcal; store.save()
        }
        healthMessage = "Treino salvo pelo Apple Watch no Saúde."; refreshHealth()
    }
}

struct WatchStatusView: View {
    @ObservedObject private var bridge = WatchBridge.shared
    @ObservedObject private var pulse = HealthPulse.shared
    @EnvironmentObject var store: TrainingStore
    var body: some View {
        Form {
            Section("Pulsação no iPhone") {
                PulseValueView()
                Button(pulse.signingBlocked ? "Verificar após reinstalação" : "Autorizar leitura de batimentos") { Task { await pulse.authorize() } }.accessibilityIdentifier("health-authorize")
                if pulse.enabled {
                    Button(pulse.querying ? "Consultando…" : "Atualizar leitura") { pulse.refresh() }.disabled(pulse.querying)
                    Button("Pausar consulta no Ritmo") { pulse.disable() }
                }
                Text(pulse.message).font(.subheadline).foregroundStyle(.secondary)
                if let issue = pulse.issue { Text(issue).font(.caption).foregroundStyle(.orange) }
                if let at = pulse.queriedAt { Text("Última consulta: \(at.formatted(date:.abbreviated,time:.standard)). Consulte o horário da medição acima para saber a idade do dado.").font(.caption).foregroundStyle(.secondary) }
            }
            Section { NavigationLink("Diagnóstico e instalação do HealthKit") { HealthSigningHelp() }.accessibilityIdentifier("health-signing-help") }
            if !pulse.signingBlocked { Section("Como receber uma leitura do Watch") {
                Text("1. Autorize Frequência Cardíaca no pedido do Saúde.\n2. No relógio, abra Frequência Cardíaca para medir, ou use o app Treino da Apple durante a atividade.\n3. Aguarde a medição chegar ao Saúde do iPhone e toque em Atualizar leitura.").accessibilityIdentifier("health-instructions")
                Text("Essa consulta funciona sem instalar o Ritmo no relógio. Mostra o último registro disponível no Saúde, com sua origem e horário; não força a sincronização nem garante atualização imediata.").font(.subheadline).foregroundStyle(.secondary)
                Text("Se não houver dados, confira Frequência Cardíaca no Saúde e as permissões do Ritmo. O Saúde não informa ao app se você negou a leitura. Uma assinatura sem acesso ao HealthKit também pode impedir a consulta.").font(.caption).foregroundStyle(.secondary)
            }
            }
            Section("Transmissão ao vivo · opcional") {
                Label(bridge.status,systemImage:"applewatch")
                if let issue = bridge.syncIssue { Text(issue).font(.caption).foregroundStyle(.secondary) }
                Text("Para transmitir ao vivo, instale e abra o Ritmo no Watch, inicie a ficha no iPhone e toque em Iniciar no Saúde no relógio. A instalação no Watch depende da assinatura utilizada.").font(.subheadline)
                Button("Atualizar conexão com o Ritmo no Watch") { bridge.refreshStatus(); bridge.publish(store.data) }
                Button("Abrir Ritmo no Watch") { bridge.openWatch() }.disabled(store.data.active == nil)
            }
            Section("Histórico de treinos do Saúde") {
                Button("Autorizar consulta de treinos") { Task { await bridge.connectHealth() } }.disabled(pulse.signingBlocked)
                Text(bridge.healthMessage).font(.subheadline).foregroundStyle(.secondary)
                ForEach(bridge.healthWorkouts,id:\.uuid) { workout in VStack(alignment:.leading,spacing:4) { Text(workout.startDate,style:.date); Text("\(Int(workout.duration/60)) minutos · \(workout.sourceRevision.source.name)").font(.subheadline).foregroundStyle(.secondary) } }
            }
            Section { Text("A pulsação é informativa. O Ritmo não usa um valor isolado ou desatualizado para aumentar sua carga. As leituras consultadas ficam na memória do app e não são enviadas a serviços externos.").font(.caption).foregroundStyle(.secondary) }
        }.navigationTitle("Batimentos e Saúde").navigationBarTitleDisplayMode(.inline)
        .task { bridge.refreshStatus(); pulse.refresh() }
    }
}
