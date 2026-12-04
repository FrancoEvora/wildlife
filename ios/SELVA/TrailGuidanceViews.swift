import SwiftUI
import MapKit
import Combine

private struct GuidanceMapSegment: Identifiable {
    let id: Int
    let coordinates: [CLLocationCoordinate2D]
}

// Retains an active guide while the user visits Camera, Photos or the field form.
// State lives for this app process; a new launch requires explicitly restarting guidance.
@MainActor final class TrailGuidanceController: ObservableObject {
    static let shared = TrailGuidanceController()
    @Published private(set) var sourceSession: FieldSession?
    @Published private(set) var progress: TrailGuidanceProgress?
    @Published private(set) var direction = TrailDirection.forward
    @Published private(set) var isGuiding = false
    @Published private(set) var isStarting = false
    @Published private(set) var status = ""
    private var locationSubscription: AnyCancellable?

    private init() {
        let journal = FieldJournal.shared
        locationSubscription = journal.$lastLocation.sink { [weak self] fix in
            guard let self, self.isGuiding, journal.isRecording else { return }
            self.progress?.update(fix, at: Date())
        }
    }

    @discardableResult
    func start(session: FieldSession, direction: TrailDirection) async -> Bool {
        let journal = FieldJournal.shared
        guard journal.isReady, !journal.isChangingJournal, !isStarting else { return false }
        guard !(journal.isRecording && journal.current?.id == session.id) else {
            status = "Pare a gravação da trilha de referência antes de refazê-la."
            return false
        }
        let route = TrailRoute(session: session, direction: direction)
        guard route.canGuide else { status = "A trilha não tem pontos suficientes."; return false }
        isStarting = true
        defer { isStarting = false }
        status = ""
        if !journal.isRecording {
            guard await journal.newJournal(name: "Refazendo · " + String(session.name.prefix(90))) else {
                status = journal.storageStatus
                return false
            }
            journal.startTrail()
        }
        sourceSession = session
        self.direction = direction
        progress = TrailGuidanceProgress(route: route)
        isGuiding = true
        if journal.isRecording { progress?.update(journal.lastLocation, at: Date()) }
        return true
    }

    func stop() {
        isGuiding = false
        status = ""
        // GPS belongs to the field journal. Only its explicit Stop control stops recording.
    }

    func continueToNextSegment() {
        guard isGuiding else { return }
        progress?.continueToNextSegment()
        let journal = FieldJournal.shared
        if journal.isRecording { progress?.update(journal.lastLocation, at: Date()) }
    }
}

struct TrailGuidanceView: View {
    let session: FieldSession
    @ObservedObject private var journal = FieldJournal.shared
    @ObservedObject private var controller = TrailGuidanceController.shared
    @Environment(\.dismiss) private var dismiss
    @State private var previewDirection = TrailDirection.forward
    @State private var previewRoute: TrailRoute
    @State private var mapSegments: [GuidanceMapSegment]
    @State private var position: MapCameraPosition = .automatic
    @State private var confirmReplacement = false
    @State private var showRiskNote = false
    @State private var riskNote = ""
    @State private var selectedCameraPhoto: CameraPhotoReference?
    private let risks: [FieldEvent]
    private let cameraPhotos: [FieldEvent]
    private let accent = Color(red: 0.85, green: 0.06, blue: 0.08)

    private var guiding: Bool { controller.isGuiding && controller.sourceSession?.id == session.id }
    private var guidance: TrailGuidanceProgress {
        if guiding, let progress = controller.progress { return progress }
        return TrailGuidanceProgress(route: previewRoute)
    }

    init(session: FieldSession) {
        self.session = session
        risks = Array(session.events.filter {
            ($0.kind == .risk || $0.kind == .safety) && $0.coordinate?.isValid == true
        }.suffix(100))
        cameraPhotos = Array(session.events.filter {
            $0.kind == .photo && $0.coordinate?.isValid == true &&
                $0.photoPath?.isEmpty == false
        }.suffix(200))
        let controller = TrailGuidanceController.shared
        let direction = controller.isGuiding && controller.sourceSession?.id == session.id ? controller.direction : .forward
        let route = TrailRoute(session: session, direction: direction)
        _previewDirection = State(initialValue: direction)
        _previewRoute = State(initialValue: route)
        _mapSegments = State(initialValue: Self.drawSegments(route))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(session.name).font(.title3.bold())
                    Text("Refazer o percurso registrado").font(.subheadline).foregroundStyle(.secondary)
                    Picker("Sentido", selection: $previewDirection) {
                        ForEach(TrailDirection.allCases) { value in Text(value.title).tag(value) }
                    }.pickerStyle(.segmented).disabled(guiding || controller.isStarting)
                    Text(previewDirection == .forward ? "Começa no primeiro ponto da trilha salva." : "Começa no último ponto e segue o percurso em sentido inverso.")
                        .font(.caption).foregroundStyle(.secondary)
                    routeMap
                    if guiding {
                        TimelineView(.periodic(from: .now, by: 2)) { context in
                            guidancePanel(at: context.date)
                        }
                        Button("Encerrar orientação") { controller.stop(); rebuildPreview() }
                            .buttonStyle(.bordered).frame(maxWidth: .infinity)
                        Text("O GPS continua registrando a saída atual. Para desligá-lo, use Parar trilha na aba Campo.")
                            .font(.caption).foregroundStyle(.secondary)
                        Text("Você pode voltar ao diário e usar as outras abas; Retomar orientação reabre este acompanhamento. Se o aplicativo for encerrado, será necessário iniciar a orientação novamente.")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        previewPanel
                    }
                    Text("A orientação usa os pontos GPS salvos e funciona sem consulta a um serviço de rotas. O mapa de fundo pode depender de internet. O traçado não confirma acesso, obstáculos ou condições atuais do terreno.")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("A direção indicada é um rumo geográfico relativo ao norte, não uma seta que acompanha a orientação do telefone. Confira o mapa e o ambiente.")
                        .font(.caption).foregroundStyle(.secondary)
                }.padding(18)
            }
            .background(Color.black)
            .navigationTitle("Refazer trilha")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(guiding ? "Voltar ao diário" : "Fechar") { dismiss() }
                }
            }
        }
        .tint(accent)
        .onChange(of: previewDirection) { _, _ in rebuildPreview() }
        .alert("Substituir a orientação atual?", isPresented: $confirmReplacement) {
            Button("Cancelar", role: .cancel) { }
            Button("Seguir esta trilha") { Task { await startGuidance() } }
        } message: {
            Text("Você está acompanhando \(controller.sourceSession?.name ?? "outra trilha"). O novo percurso será usado como referência; o diário atual continuará preservado.")
        }
        .alert("Registro histórico", isPresented: $showRiskNote) {
            Button("Fechar", role: .cancel) { }
        } message: {
            Text(riskNote)
        }
        .sheet(item: $selectedCameraPhoto) { reference in
            CameraPhotoViewer(reference: reference)
        }
    }

    private var routeMap: some View {
        VStack(alignment: .leading, spacing: 10) {
            Map(position: $position) {
                ForEach(mapSegments) { item in
                    MapPolyline(coordinates: item.coordinates)
                        .stroke(item.id == guidance.segmentIndex ? accent : Color.gray, lineWidth: 4)
                }
                ForEach(risks) { event in
                    if let fix = event.coordinate {
                        if event.kind == .risk, let radius = event.radiusMeters, radius > 0 {
                            MapCircle(center: mapCoordinate(fix), radius: radius)
                                .foregroundStyle(riskColor(event).opacity(0.18))
                        }
                        Annotation(event.kind.title, coordinate: mapCoordinate(fix)) {
                            Button {
                                riskNote = event.timestamp.formatted(date: .abbreviated, time: .shortened) +
                                    " · " + event.severity.title + "\n\n" +
                                    (event.note.isEmpty ? "Sem observações adicionais." : event.note) +
                                    "\n\nRegistro da saída anterior. As condições atuais podem ter mudado."
                                showRiskNote = true
                            } label: {
                                Image(systemName: event.kind.symbol).font(.caption.bold())
                                    .foregroundStyle(.black).padding(7)
                                    .background(riskColor(event), in: Circle())
                            }.buttonStyle(.plain)
                        }
                    }
                }
                ForEach(cameraPhotos) { event in
                    if let fix = event.coordinate, let path = event.photoPath {
                        Annotation("Foto", coordinate: mapCoordinate(fix)) {
                            Button {
                                selectedCameraPhoto = CameraPhotoReference(path: path,
                                    origin: event.photoOrigin, recordedAt: event.timestamp)
                            } label: {
                                Image(systemName: "camera.fill").font(.caption.bold())
                                    .foregroundStyle(.black).frame(width: 36, height: 36)
                                    .background(Color.cyan, in: Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Abrir foto " + (path as NSString).lastPathComponent)
                        }
                    }
                }
                if let start = guidance.route.segments.first?.first {
                    Marker("Início", systemImage: "flag", coordinate: mapCoordinate(start)).tint(.green)
                }
                if let finish = guidance.route.segments.last?.last {
                    Marker("Fim", systemImage: "flag.checkered", coordinate: mapCoordinate(finish)).tint(.orange)
                }
                if guiding, let target = guidance.target {
                    Annotation(guidance.hasJoinedSegment ? "Referência adiante" : "Início do trecho", coordinate: mapCoordinate(target)) {
                        Image(systemName: "scope").font(.title2.bold()).foregroundStyle(.yellow)
                    }
                }
                if let fix = journal.lastLocation, fix.isFresh(at: Date()), !(guiding && guidance.gpsJumpRejected) {
                    Marker("Você", systemImage: "location.fill", coordinate: mapCoordinate(fix)).tint(.blue)
                }
            }
            .mapStyle(.standard(elevation: .flat))
            .mapControls { MapCompass(); MapScaleView() }
            .frame(height: 330)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            HStack {
                Button("Ver percurso") { position = .automatic }
                Spacer()
                Button("Minha posição") {
                    if let fix = journal.lastLocation, fix.isFresh(at: Date()) {
                        position = .region(MKCoordinateRegion(center: mapCoordinate(fix),
                            span: MKCoordinateSpan(latitudeDelta: 0.005, longitudeDelta: 0.005)))
                    } else { journal.requestPosition() }
                }
            }.font(.caption)
            if !risks.isEmpty {
                Text("O mapa mostra até 100 registros anteriores de risco e segurança. Toque no marcador para ler a observação; ela não confirma as condições atuais.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !cameraPhotos.isEmpty {
                Text("Até 200 fotos anteriores aparecem em azul. Toque na câmera para abrir a imagem. O ponto usa a posição do iPhone próxima do recebimento da notificação.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var previewPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(distance(guidance.route.lengthMeters)) de percurso registrado · \(guidance.route.segments.count) trecho(s)")
                .font(.headline)
            if guidance.route.segments.count > 1 {
                Label("Existem lacunas entre trechos", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                    .font(.subheadline).foregroundStyle(.orange)
                Text("As lacunas não entram na distância. Ao fim de cada trecho, você decide se pode seguir até o próximo; o aplicativo não desenha um caminho onde não houve registro.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !guidance.route.canGuide {
                Text("Esta saída ainda não tem pontos suficientes para orientar um percurso.")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else if journal.isRecording && journal.current?.id == session.id {
                Text("Pare a gravação desta trilha antes de refazê-la. O percurso salvo será preservado e o novo acompanhamento ficará em outra saída.")
                    .font(.subheadline).foregroundStyle(.orange)
            } else {
                Button {
                    if controller.isGuiding && controller.sourceSession?.id != session.id {
                        confirmReplacement = true
                    } else { Task { await startGuidance() } }
                } label: {
                    Label(controller.isStarting ? "Preparando…" : "Iniciar orientação", systemImage: "location.north.line.fill")
                        .frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent).disabled(controller.isStarting || !journal.isReady || journal.isChangingJournal)
                Text(journal.isRecording ? "A posição e o percurso serão registrados na saída que já está ativa." : "Será criada uma nova saída e iniciado o GPS. A trilha usada como referência permanece salva.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !controller.status.isEmpty { Text(controller.status).font(.caption).foregroundStyle(.orange) }
        }.padding(15).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(white: 0.09), in: RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder private func guidancePanel(at now: Date) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Trecho \(guidance.segmentIndex + 1) de \(guidance.route.segments.count)").font(.headline)
            ProgressView(value: guidance.fractionComplete).tint(accent)
            Text("Restante registrado: \(distance(guidance.remainingMeters))")
                .font(.subheadline).monospacedDigit()
            if guidance.isComplete {
                Label("Fim do percurso alcançado", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                Text("Chegada estimada pela proximidade GPS ao último ponto registrado.").font(.caption).foregroundStyle(.secondary)
            } else if guidance.awaitsNextSegment {
                Label("Fim deste trecho · há uma lacuna", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                Text("Não há um caminho registrado até o próximo trecho. Confira se existe uma passagem adequada antes de continuar.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Orientar ao início do próximo trecho") {
                    controller.continueToNextSegment()
                    position = .automatic
                }.buttonStyle(.bordered)
            } else if !journal.isRecording {
                Label("GPS da trilha está parado", systemImage: "location.slash").foregroundStyle(.orange)
                Text(journal.locationStatus).font(.caption).foregroundStyle(.secondary)
                Button("Iniciar GPS da saída atual") { journal.startTrail() }.buttonStyle(.bordered)
            } else if !TrailGeometry.usable(journal.lastLocation, at: now) {
                Label("Aguardando posição GPS precisa", systemImage: "location.magnifyingglass").foregroundStyle(.orange)
                Text("O progresso fica pausado com uma posição antiga ou precisão pior que ±35 m.")
                    .font(.caption).foregroundStyle(.secondary)
                Text(journal.locationStatus).font(.caption).foregroundStyle(.secondary)
            } else if guidance.gpsJumpRejected {
                Label("Variação GPS incoerente", systemImage: "location.slash").foregroundStyle(.orange)
                Text("O progresso foi mantido na última posição aceita. Aguarde uma nova leitura de GPS para continuar.")
                    .font(.caption).foregroundStyle(.secondary)
            } else if let fix = journal.lastLocation, let target = guidance.target {
                if !guidance.hasJoinedSegment {
                    Text("Vá até o início deste trecho para começar a acompanhá-lo.")
                        .font(.subheadline)
                    Text("A distância abaixo é em linha reta até o ponto; ela não indica um caminho transitável.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                HStack(spacing: 25) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(distance(FieldMath.distance(fix, target))).font(.title2.bold()).monospacedDigit()
                        Text(guidance.hasJoinedSegment ? "Até a referência adiante" : "Até o início do trecho")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if let bearing = TrailGeometry.bearing(from: fix, to: target) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(TrailGeometry.cardinal(bearing)) · \(Int(bearing.rounded()))°").font(.title2.bold()).monospacedDigit()
                            Text("Rumo geográfico").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Text("Precisão GPS ±\(Int(fix.horizontalAccuracy.rounded())) m").font(.caption).foregroundStyle(.secondary)
                if guidance.isOffRoute(accuracy: fix.horizontalAccuracy), let deviation = guidance.deviationMeters {
                    Label("Afastamento do traçado: aproximadamente \(distance(deviation))", systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline).foregroundStyle(.orange)
                    Text("Confira a referência no mapa. A orientação não calcula atalhos para retornar.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }.padding(15).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(white: 0.09), in: RoundedRectangle(cornerRadius: 16))
    }

    @MainActor private func startGuidance() async {
        if await controller.start(session: session, direction: previewDirection) {
            position = .automatic
        }
    }

    private func rebuildPreview() {
        let route = TrailRoute(session: session, direction: previewDirection)
        previewRoute = route
        mapSegments = Self.drawSegments(route)
        position = .automatic
    }
    private func riskColor(_ event: FieldEvent) -> Color {
        event.severity == .high ? .red : .orange
    }
    private func distance(_ meters: Double) -> String {
        meters >= 1_000 ? String(format: "%.2f km", meters / 1_000) : "\(Int(meters.rounded())) m"
    }
    private func mapCoordinate(_ fix: FieldCoordinate) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: fix.latitude, longitude: fix.longitude)
    }
    private static func drawSegments(_ route: TrailRoute) -> [GuidanceMapSegment] {
        let count = route.segments.reduce(0) { $0 + $1.coordinates.count }
        let step = max(1, Int(ceil(Double(count) / 2_000)))
        return route.segments.map { segment in
            let coordinates = segment.coordinates.enumerated().compactMap { index, coordinate -> CLLocationCoordinate2D? in
                guard index == 0 || index == segment.coordinates.count - 1 || index % step == 0 else { return nil }
                return CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude)
            }
            return GuidanceMapSegment(id: segment.id, coordinates: coordinates)
        }
    }
}
