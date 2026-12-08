import SwiftUI
import HealthKit

@MainActor final class HealthPulse: ObservableObject {
    static let shared = HealthPulse()
    @Published private(set) var reading: PulseReading? = nil
    @Published private(set) var querying = false
    @Published private(set) var queriedAt: Date? = nil
    @Published private(set) var enabled = UserDefaults.standard.bool(forKey:"ritmo-health-pulse-enabled")
    @Published private(set) var message = "Autorize a leitura de frequência cardíaca no Apple Saúde."
    @Published private(set) var issue: String? = nil
    @Published private(set) var signingBlocked = false
    private let health = HKHealthStore()
    private let type = HKQuantityType.quantityType(forIdentifier:.heartRate)!
    private var query: HKSampleQuery?
    private var generation = UUID()
    private var authorizing = false
    func authorize() async {
        guard !authorizing else { return }
        guard HKHealthStore.isHealthDataAvailable() else { issue = "O Apple Saúde não está disponível neste aparelho."; return }
        authorizing = true; signingBlocked = false
        defer { authorizing = false }
        do {
            try await health.requestAuthorization(toShare:[],read:[type])
            // Completion means the request finished, not that read access was granted.
            enabled = true; UserDefaults.standard.set(true,forKey:"ritmo-health-pulse-enabled")
            issue = nil; refresh()
        } catch { handleFailure(error) }
    }
    private func handleFailure(_ error: Error) {
        reading = nil
        if HealthAccessIssue.missingEntitlement(error.localizedDescription) {
            signingBlocked = true; enabled = false
            UserDefaults.standard.set(false,forKey:"ritmo-health-pulse-enabled")
            pause(); message = HealthAccessIssue.signingTitle; issue = HealthAccessIssue.signingMessage
        } else { issue = "Não foi possível consultar o Saúde. Detalhe: \(error.localizedDescription)" }
    }
    func disable() {
        enabled = false; UserDefaults.standard.set(false,forKey:"ritmo-health-pulse-enabled")
        pause(); reading = nil; queriedAt = nil; issue = nil
        message = "Consulta pausada no Ritmo. Você pode revogar o acesso nos ajustes do Saúde."
    }
    func pause() {
        generation = UUID()
        if let query { health.stop(query) }; query = nil; querying = false
    }
    func refresh() {
        guard enabled, !querying, !signingBlocked else { return }
        guard HKHealthStore.isHealthDataAvailable() else { reading = nil; issue = "Apple Saúde indisponível neste aparelho."; return }
        querying = true
        let token = UUID(); generation = token
        let now = Date()
        let predicate = HKQuery.predicateForSamples(withStart:now.addingTimeInterval(-7*86400),end:now,options:.strictEndDate)
        let request = HKSampleQuery(sampleType:type,predicate:predicate,limit:1,sortDescriptors:[NSSortDescriptor(key:HKSampleSortIdentifierEndDate,ascending:false)]) { [weak self] _,samples,error in
            let sample = (samples as? [HKQuantitySample])?.first
            let value: PulseReading? = sample.map { sample in
                let product = (sample.sourceRevision.productType ?? "").lowercased()
                let isWatch = product.hasPrefix("watch") || (sample.device?.model?.lowercased().contains("watch") == true && sample.device?.manufacturer == "Apple")
                let manual = sample.metadata?[HKMetadataKeyWasUserEntered] as? Bool == true
                let name = sample.sourceRevision.source.name
                let source = manual ? "\(name) · registro manual" : (isWatch ? "Apple Watch · \(name)" : name)
                let discrete = sample as? HKDiscreteQuantitySample
                let quantity = discrete?.mostRecentQuantity ?? sample.quantity
                let measuredAt = discrete?.mostRecentQuantityDateInterval.end ?? sample.endDate
                return PulseReading(bpm:quantity.doubleValue(for:HKUnit.count().unitDivided(by:.minute())),date:measuredAt,source:source,origin:.health)
            }
            Task { @MainActor in
                guard let self, self.generation == token, self.enabled else { return }
                self.querying = false; self.query = nil; self.queriedAt = Date()
                if let error { self.handleFailure(error); return }
                self.issue = nil
                self.reading = value.flatMap { $0.usable(at:Date()) ? $0 : nil }
                self.message = self.reading == nil ? "Nenhuma leitura disponível nos últimos 7 dias. Pode faltar permissão ou a medição ainda não ter sincronizado com o iPhone." : "Último registro disponível no Saúde. A sincronização do Watch pode levar tempo."
            }
        }
        query = request; health.execute(request)
    }
}

struct PulseValueView: View {
    @ObservedObject private var pulse = HealthPulse.shared
    @ObservedObject private var bridge = WatchBridge.shared
    var body: some View {
        TimelineView(.periodic(from:.now,by:1)) { context in
            let live = bridge.heartRate.flatMap { rate in bridge.metricsAt.map { PulseReading(bpm:rate,date:$0,source:"Ritmo no Apple Watch",origin:.live) } }
            if let reading = PulseReading.displayed(live:live,health:pulse.reading,now:context.date) {
                VStack(alignment:.leading,spacing:6) {
                    Text("\(Int(reading.bpm.rounded())) bpm").font(.system(size:34,weight:.bold,design:.rounded)).accessibilityIdentifier("pulse-value")
                    Text(reading.status(at:context.date)).font(.subheadline.bold()).foregroundStyle(reading.isLive(at:context.date) ? Style.green : .secondary).accessibilityIdentifier("pulse-status")
                    Text("Medição: \(reading.date.formatted(date:.abbreviated,time:.standard))").font(.caption).foregroundStyle(.secondary)
                    Text("Origem: \(reading.source)").font(.caption).foregroundStyle(.secondary)
                    if reading.origin == .health { Text("Registro sincronizado · não é transmissão ao vivo.").font(.caption).foregroundStyle(.secondary) }
                }
            } else {
                Text("Sem leitura disponível").font(.headline).foregroundStyle(.secondary).accessibilityIdentifier("pulse-empty")
                if live != nil { Text("Sem medição recente do Watch. Aguardando nova leitura.").font(.caption).foregroundStyle(.secondary) }
            }
        }
    }
}

struct PulseCard: View {
    var settingsID = "pulse-settings"
    @ObservedObject private var pulse = HealthPulse.shared
    @Environment(\.scenePhase) private var phase
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            HStack { Label("Pulsação",systemImage:"heart.fill").font(.headline).foregroundStyle(.red); Spacer(); NavigationLink("Configurar") { WatchStatusView() }.font(.subheadline).accessibilityIdentifier(settingsID) }
            PulseValueView()
            if pulse.signingBlocked { NavigationLink("Resolver acesso ao Saúde") { HealthSigningHelp() }.accessibilityIdentifier("pulse-signing-help") }
            else if !pulse.enabled { Button("Ler batimentos do Saúde") { Task { await pulse.authorize() } }.accessibilityIdentifier("pulse-authorize") }
            else { Button(pulse.querying ? "Consultando…" : "Atualizar leitura") { pulse.refresh() }.disabled(pulse.querying).accessibilityIdentifier("pulse-refresh") }
            if pulse.issue != nil { Text(pulse.signingBlocked ? "Assinatura sem HealthKit. Sua ficha e o cronômetro continuam funcionando." : "Não foi possível consultar o Saúde. Veja os detalhes em Configurar.").font(.caption).foregroundStyle(.orange) }
            else if pulse.reading == nil { Text("Consulte as medições sincronizadas pelo Watch, mesmo sem o Ritmo instalado no relógio.").font(.caption).foregroundStyle(.secondary) }
        }.panel()
        .task {
            while !Task.isCancelled {
                if phase == .active { pulse.refresh() }
                do { try await Task.sleep(for:.seconds(15)) } catch { break }
            }
        }
    }
}
