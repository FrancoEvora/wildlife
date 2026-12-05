import SwiftUI
import Charts
import Combine
import UniformTypeIdentifiers
import UserNotifications

@MainActor final class TrailSafetyMonitor: ObservableObject {
    static let shared = TrailSafetyMonitor()
    @Published private(set) var enabled = UserDefaults.standard.bool(forKey: "wildlife.trailRiskAlerts")
    @Published private(set) var nearby: [TrailRiskDistance] = []
    @Published private(set) var status = "Avisos de proximidade desligados"
    @Published private(set) var positionStatus = "Sem posição GPS recente"
    private var archives: [FieldSession] = []
    private var subscriptions = Set<AnyCancellable>()
    private var announced: [UUID: Date] = [:]
    private var freshnessTask: Task<Void, Never>?
    private init() {
        let journal = FieldJournal.shared
        journal.$lastLocation.sink { [weak self] coordinate in self?.update(coordinate) }.store(in: &subscriptions)
        journal.$isRecording.sink { [weak self] recording in
            if !recording { self?.nearby = [] }
        }.store(in: &subscriptions)
        if enabled {
            status = "Avisos locais ativados; GPS precisa estar ligado"
            startFreshnessCheck()
            Task { await reload() }
        }
    }
    func setEnabled(_ value: Bool) async {
        enabled = value; UserDefaults.standard.set(value, forKey: "wildlife.trailRiskAlerts")
        if value {
            startFreshnessCheck()
            let allowed = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])) == true
            status = allowed ? "Avisos locais ativados; GPS precisa estar ligado" : "Avisos visuais no app; notificações não autorizadas"
            await reload()
        } else {
            freshnessTask?.cancel(); freshnessTask = nil
            nearby = []; status = "Avisos de proximidade desligados"
        }
    }
    private func startFreshnessCheck() {
        guard freshnessTask == nil else { return }
        freshnessTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard !Task.isCancelled else { return }
                guard let self, self.enabled else { return }
                let fix = FieldJournal.shared.lastLocation
                let valid = fix?.isFresh(at: Date()) == true && (fix?.horizontalAccuracy ?? .infinity) <= 50
                self.positionStatus = valid ? "Posição GPS recente" : "Sem GPS recente ou preciso; avisos suspensos"
                if !valid { self.nearby = [] }
            }
        }
    }
    func reload() async {
        guard enabled else { return }
        archives = await FieldJournal.shared.sessionsSnapshot()
        update(FieldJournal.shared.lastLocation)
    }
    private func update(_ coordinate: FieldCoordinate?) {
        guard enabled else { return }
        let journal = FieldJournal.shared
        let current = journal.current.map { [$0] } ?? []
        let valid = coordinate?.isFresh(at: Date()) == true && (coordinate?.horizontalAccuracy ?? .infinity) <= 50
        positionStatus = valid ? "Posição GPS recente" : "Sem GPS recente ou preciso; avisos suspensos"
        let result = TrailManagement.nearbyRisks(in: current + archives.filter { $0.id != journal.current?.id }, position: coordinate, at: Date())
        nearby = Array(result.prefix(5))
        let now = Date()
        for item in nearby where now.timeIntervalSince(announced[item.id] ?? .distantPast) > 300 {
            announced[item.id] = now
            let content = UNMutableNotificationContent()
            content.title = "Wildlife · registro próximo"
            content.body = "\(item.event.kind.title) registrado a aproximadamente \(Int(item.distance)) m. Confira as condições do local."
            // A local notice contains neither precise coordinates nor private notes on the lock screen.
            let request = UNNotificationRequest(identifier: "wildlife-risk-" + item.id.uuidString, content: content, trigger: nil)
            UNUserNotificationCenter.current().add(request) { _ in }
        }
    }
}

struct TrailHistoryView: View {
    @ObservedObject private var journal = FieldJournal.shared
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var sort = TrailSort.newest
    @State private var editing: FieldSessionSummary?
    @State private var deleting: FieldSessionSummary?
    @State private var busy = false
    var onSelect: (() -> Void)? = nil
    private var items: [FieldSessionSummary] { TrailManagement.filtered(journal.history, search: query, sort: sort) }

    var body: some View {
        List {
            Section {
                Text("Toque em Abrir para visualizar o percurso. Renomear e excluir ficam no próprio cartão, sem precisar de gestos ocultos.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Picker("Ordenar", selection: $sort) { ForEach(TrailSort.allCases) { Text($0.rawValue).tag($0) } }
                Button { journal.showCurrent(); onSelect?(); dismiss() } label: {
                    Label("Abrir saída atual", systemImage: "location.circle.fill").frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Section("Trilhas salvas · \(items.count)") {
                if items.isEmpty { ContentUnavailableView("Nenhuma trilha encontrada", systemImage: "map", description: Text("Tente outro nome ou registre uma saída.")) }
                ForEach(items) { item in
                    VStack(alignment: .leading, spacing: 10) {
                        Text(item.name).font(.headline).lineLimit(3)
                        Text(item.startedAt.formatted(date: .abbreviated, time: .shortened)).font(.subheadline).foregroundStyle(.secondary)
                        Text(String(format: "%.2f km · %d fotos · %d ocorrências", item.distanceMeters / 1_000, item.photos, item.occurrences))
                            .font(.caption).foregroundStyle(.secondary)
                        Text("Cliques estimados: \(item.estimatedClicks.map(String.init) ?? "não medido") · \(Int(TrailManagement.duration(item) / 60)) min")
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        Button {
                            guard !busy else { return }
                            busy = true
                            Task { await journal.selectSession(item.id); busy = false; onSelect?(); dismiss() }
                        } label: {
                            Label("Abrir trilha", systemImage: "map.fill").frame(maxWidth: .infinity)
                        }.buttonStyle(.borderedProminent).disabled(busy)
                        HStack(spacing: 12) {
                            Button { editing = item } label: {
                                Label("Renomear", systemImage: "pencil").frame(maxWidth: .infinity)
                            }.buttonStyle(.bordered)
                            Button(role: .destructive) { deleting = item } label: {
                                Label("Excluir", systemImage: "trash").frame(maxWidth: .infinity)
                            }.buttonStyle(.bordered).tint(.red)
                        }.disabled(!journal.canManage(item.id) || busy)
                        if !journal.canManage(item.id) {
                            Text("Esta trilha está em uso. Encerre sua gravação ou orientação para editá-la.")
                                .font(.caption2).foregroundStyle(.orange)
                        }
                    }.padding(.vertical, 9)
                }
            }
            Section { Text(journal.storageStatus).font(.caption).foregroundStyle(.secondary) }
        }
        .navigationTitle("Gerenciar trilhas")
        .searchable(text: $query, prompt: "Buscar pelo nome")
        .sheet(item: $editing) { item in
            NavigationStack {
                TrailRenameView(item: item)
            }.presentationDetents([.medium])
        }
        .confirmationDialog("Excluir definitivamente esta trilha?", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), titleVisibility: .visible) {
            Button("Excluir trilha", role: .destructive) {
                guard let selected = deleting else { return }
                deleting = nil
                Task { _ = await journal.deleteSession(selected.id); await TrailSafetyMonitor.shared.reload() }
            }
            Button("Cancelar", role: .cancel) { deleting = nil }
        } message: {
            Text("A trilha \(deleting?.name ?? "") e os registros deste diário serão excluídos. Fotos transferidas e arquivos de mídia serão preservados.")
        }
    }
}

private struct TrailRenameView: View {
    let item: FieldSessionSummary
    @ObservedObject private var journal = FieldJournal.shared
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var saving = false
    @State private var error: String?
    init(item: FieldSessionSummary) {
        self.item = item
        _name = State(initialValue: item.name)
    }
    var body: some View {
        Form {
            Section("Nome da trilha") {
                TextField("Nome", text: $name).textInputAutocapitalization(.sentences)
                Text("O nome será exibido no histórico, no mapa e na exportação.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let error { Section { Text(error).font(.caption).foregroundStyle(.orange) } }
            Section {
                Button(saving ? "Salvando…" : "Salvar novo nome") {
                    guard !saving else { return }
                    saving = true; error = nil
                    Task {
                        let saved = await journal.renameSession(item.id, name: name)
                        saving = false
                        if saved { dismiss() }
                        else { error = journal.storageStatus }
                    }
                }.buttonStyle(.borderedProminent)
                    .disabled(saving || TrailManagement.cleanName(name) == nil)
            }
        }.navigationTitle("Renomear trilha")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() }.disabled(saving) } }
            .interactiveDismissDisabled(saving)
    }
}

struct TrailToolsView: View {
    @ObservedObject private var journal = FieldJournal.shared
    @ObservedObject private var safety = TrailSafetyMonitor.shared
    @State private var importing = false
    @State private var busy = false
    @State private var error: String?
    @State private var exportURL: URL?
    @State private var history = false
    @State private var guidanceSession: FieldSession?
    private var session: FieldSession? { journal.displayedSession }
    var body: some View {
        List {
            Section("Biblioteca de trilhas") {
                NavigationLink("Renomear, excluir e procurar", destination: TrailHistoryView())
                Button("Importar GPX, KML ou KMZ", systemImage: "square.and.arrow.down") { importing = true }
                    .disabled(!journal.isReady || busy || journal.isChangingJournal)
                Text("A importação cria uma cópia local. Não consulta links nem baixa mapas do arquivo.").font(.caption).foregroundStyle(.secondary)
            }
            if let session {
                Section(session.name) {
                    Text(String(format: "%.2f km · %d pontos", session.distanceMeters / 1_000, session.points.count))
                    if let source = session.importedSource { Text("Importado de " + source).font(.caption).foregroundStyle(.secondary) }
                    NavigationLink("Traçado offline e altimetria", destination: TrailOfflineView(session: session))
                    Button("Refazer percurso guiado", systemImage: "location.north.line") { guidanceSession = session }
                        .disabled(session.points.count < 2 || (journal.isRecording && journal.current?.id == session.id))
                    ForEach(TrailArchiveFormat.allCases) { format in
                        Button("Exportar \(format.rawValue.uppercased())") {
                            busy = true
                            Task { exportURL = await journal.exportSelectedTrail(format: format); busy = false }
                        }.disabled(busy)
                    }
                    if let exportURL { ShareLink(item: exportURL) { Label("Compartilhar percurso", systemImage: "square.and.arrow.up") } }
                    Text("Arquivos exportados contêm coordenadas e anotações. Compartilhe apenas com quem você escolher.").font(.caption).foregroundStyle(.secondary)
                }
                Section("Voltar ao início") { TrailReturnPanel(session: session) }
            }
            Section("Proximidade de registros") {
                Toggle("Avisar sobre riscos cadastrados", isOn: Binding(get: { safety.enabled }, set: { value in Task { await safety.setEnabled(value) } }))
                Text(safety.status).font(.caption).foregroundStyle(.secondary)
                if safety.enabled { Text(safety.positionStatus).font(.caption).foregroundStyle(.secondary) }
                ForEach(safety.nearby) { item in
                    Label("\(item.event.kind.title) · aproximadamente \(Int(item.distance)) m", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                    if !item.event.note.isEmpty { Text(item.event.note).font(.caption) }
                }
                Button("Atualizar registros monitorados") { Task { await safety.reload() } }.disabled(!safety.enabled)
                Text("Usa somente pontos cadastrados por você, com GPS recente e precisão de até 50 m. Não detecta perigos desconhecidos. Inicie a trilha para manter o GPS; registros antigos podem não refletir as condições atuais.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section { Text(journal.storageStatus).font(.caption).foregroundStyle(.secondary) }
            if busy { ProgressView("Preparando…") }
            if let error { Section { Text(error).foregroundStyle(.orange).font(.caption) } }
        }
        .navigationTitle("Trilhas e segurança")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data, .xml], allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls): if let url = urls.first { importFile(url) }
            case .failure(let issue): error = issue.localizedDescription
            }
        }
        .sheet(item: $guidanceSession) { value in TrailGuidanceView(session: value) }
        .onChange(of: session?.id) { _, _ in exportURL = nil }
        .task { await safety.reload() }
    }
    private func importFile(_ url: URL) {
        busy = true; error = nil
        Task {
            do {
                let data = try await Task.detached(priority: .userInitiated) {
                    let granted = url.startAccessingSecurityScopedResource()
                    defer { if granted { url.stopAccessingSecurityScopedResource() } }
                    let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                    guard size <= TrailImporter.byteLimit else { throw TrailFileError.invalid("O arquivo excede 10 MiB.") }
                    let handle = try FileHandle(forReadingFrom: url)
                    defer { try? handle.close() }
                    let data = try handle.read(upToCount: TrailImporter.byteLimit + 1) ?? Data()
                    guard data.count <= TrailImporter.byteLimit else { throw TrailFileError.invalid("O arquivo excede 10 MiB.") }
                    return data
                }.value
                if !(await journal.importTrail(data: data, fileName: url.lastPathComponent)) { error = journal.storageStatus }
            } catch { self.error = error.localizedDescription }
            busy = false
        }
    }
}

struct TrailReturnPanel: View {
    let session: FieldSession
    @ObservedObject private var journal = FieldJournal.shared
    var body: some View {
        TimelineView(.periodic(from: .now, by: 2)) { context in
            if let start = session.points.first?.coordinate {
                if let fix = journal.lastLocation, fix.isFresh(at: context.date) {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(String(format: "%.0f m até o início", FieldMath.distance(fix, start)), systemImage: "flag")
                        Text(String(format: "Rumo geográfico: %.0f° em relação ao norte", TrailManagement.bearing(from: fix, to: start)))
                            .font(.caption).foregroundStyle(.secondary)
                        Text("Distância em linha reta. Para seguir o caminho registrado, abra Refazer percurso e escolha o sentido inverso.").font(.caption).foregroundStyle(.secondary)
                        ShareLink(item: String(format: "Minha posição no Wildlife: %.6f, %.6f · GPS ±%.0f m · %@", fix.latitude, fix.longitude, fix.horizontalAccuracy, fix.sampledAt.formatted(date: .abbreviated, time: .standard))) {
                            Label("Compartilhar minha posição", systemImage: "square.and.arrow.up")
                        }
                    }
                } else { Text("Atualize o GPS para ver distância e rumo ao início.").font(.caption).foregroundStyle(.secondary) }
                Button("Atualizar posição") { journal.requestPosition() }
            } else { Text("Esta saída ainda não tem pontos de percurso.").foregroundStyle(.secondary) }
        }
    }
}

struct TrailOfflineView: View {
    let session: FieldSession
    private var profile: [TrailElevationSample] { TrailManagement.elevationProfile(session) }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(session.name).font(.title2.bold())
                TrailRouteCanvas(session: session).frame(height: 310).background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 16))
                Text("Norte para cima · traçado salvo no iPhone. Esta visualização funciona sem internet; não inclui ruas, relevo ou imagens de satélite.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Altimetria registrada").font(.headline)
                if profile.count > 1 {
                    Chart(Array(profile.enumerated()).filter { $0.offset % max(1, profile.count / 600) == 0 }.map(\.element)) { item in
                        LineMark(x: .value("Percurso (km)", item.distance / 1_000), y: .value("Altitude (m)", item.altitude), series: .value("Trecho", item.segmentID.uuidString))
                            .foregroundStyle(.orange)
                    }.frame(height: 220).chartYAxisLabel("m").chartXAxisLabel("km")
                    if let lowest = profile.map(\.altitude).min(), let highest = profile.map(\.altitude).max() {
                        Text(String(format: "Mínima %.0f m · máxima %.0f m", lowest, highest)).font(.caption)
                    }
                    Text("Altitude fornecida pelo GPS ou pelo arquivo importado. Pode ter imprecisão e não substitui um levantamento do terreno.").font(.caption).foregroundStyle(.secondary)
                } else { Text("Sem dados de altitude suficientes neste percurso.").foregroundStyle(.secondary) }
                Divider()
                TrailReturnPanel(session: session)
            }.padding(20)
        }.navigationTitle("Percurso offline").navigationBarTitleDisplayMode(.inline)
    }
}

private struct TrailRouteCanvas: View {
    let session: FieldSession
    var body: some View {
        let segments = TrailManagement.project(session)
        let all = segments.flatMap { $0 }
        Canvas { context, size in
            guard let minX = all.map(\.x).min(), let maxX = all.map(\.x).max(), let minY = all.map(\.y).min(), let maxY = all.map(\.y).max() else { return }
            let width = max(maxX - minX, 0.00001), height = max(maxY - minY, 0.00001)
            let scale = min((size.width - 36) / width, (size.height - 36) / height)
            func point(_ p: TrailProjectedPoint) -> CGPoint {
                CGPoint(x: size.width / 2 + (p.x - (minX + maxX) / 2) * scale,
                        y: size.height / 2 + (p.y - (minY + maxY) / 2) * scale)
            }
            for segment in segments {
                var path = Path()
                for (index, p) in segment.enumerated() {
                    if index == 0 { path.move(to: point(p)) }
                    else { path.addLine(to: point(p)) }
                }
                context.stroke(path, with: .color(.red), lineWidth: 3)
            }
            if let start = all.first {
                let p = point(start)
                context.fill(Path(ellipseIn: CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12)), with: .color(.green))
            }
            if let end = all.last {
                let p = point(end)
                context.fill(Path(ellipseIn: CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10)), with: .color(.orange))
            }
            context.draw(Text("N ↑").font(.caption.bold()).foregroundStyle(.secondary), at: CGPoint(x: size.width - 25, y: 18))
        }.overlay(alignment: .bottomLeading) { Text("● Início    ● Fim").font(.caption).foregroundStyle(.secondary).padding(10) }
    }
}
