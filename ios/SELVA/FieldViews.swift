import SwiftUI
import MapKit

private extension FieldCoordinate {
    var mapCoordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
    var coordinateText: String { String(format: "%.5f, %.5f", latitude, longitude) }
}

private extension FieldEvent {
    var markerColor: Color {
        if severity == .high { return .red }
        switch kind {
        case .photo: return .cyan
        case .sighting: return .green
        case .safety: return .orange
        case .risk: return .yellow
        case .rest: return .mint
        case .note: return .white
        }
    }
}

private struct FieldMapSegment: Identifiable {
    var id: UUID
    var coordinates: [CLLocationCoordinate2D]
}

struct FieldJournalView: View {
    @ObservedObject private var journal = FieldJournal.shared
    @ObservedObject private var guidance = TrailGuidanceController.shared
    @State private var position: MapCameraPosition = .automatic
    @State private var showNewEvent = false
    @State private var showHistory = false
    @State private var showNewJournal = false
    @State private var newName = ""
    @State private var selectedEvent: FieldEvent?
    @State private var selectedPhoto: CameraPhotoReference?
    @State private var guidanceSession: FieldSession?
    @State private var exportURL: URL?
    @State private var exporting = false
    @State private var eventFilter = "Ocorrências"
    private let accent = Color(red: 0.85, green: 0.06, blue: 0.08)

    private var session: FieldSession? { journal.displayedSession }
    private var isCurrent: Bool { journal.isViewingCurrent }
    private var displayedEvents: [FieldEvent] {
        let source = session?.events ?? []
        let filtered = eventFilter == "Fotos" ? source.filter { $0.kind == .photo } : source.filter { $0.kind != .photo }
        return Array(filtered.suffix(150).reversed())
    }
    // Limit map drawing work, not stored or exported records.
    private var mapEvents: [FieldEvent] {
        let source = session?.events.filter { $0.coordinate != nil } ?? []
        let photos = source.filter { $0.kind == .photo }.suffix(200)
        let occurrences = source.filter { $0.kind != .photo }.suffix(200)
        return Array(photos) + Array(occurrences)
    }
    private var segments: [FieldMapSegment] {
        guard let points = session?.points, !points.isEmpty else { return [] }
        var result: [FieldMapSegment] = []
        let strideSize = max(1, Int(ceil(Double(points.count) / 2_000)))
        for (index, point) in points.enumerated() {
            if result.last?.id != point.segmentID {
                result.append(FieldMapSegment(id: point.segmentID, coordinates: [point.coordinate.mapCoordinate]))
            } else if index % strideSize == 0 || index == points.count - 1 {
                result[result.count - 1].coordinates.append(point.coordinate.mapCoordinate)
            }
        }
        return result
    }

    var body: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    if guidance.isGuiding, let reference = guidance.sourceSession {
                        Button { guidanceSession = reference } label: {
                            HStack {
                                Image(systemName: "location.north.line.fill")
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Retomar orientação").font(.headline)
                                    Text(reference.name).font(.caption).lineLimit(2)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                            }.fieldCard()
                        }.buttonStyle(.plain)
                    }
                    trailControls
                    mapPanel
                    eventList
                    exports
                }.padding(18)
            }
            .background(Color.black)
            .navigationTitle("Campo")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showHistory = true } label: { Image(systemName: "clock.arrow.circlepath") }
                        .accessibilityLabel("Histórico de saídas")
                }
            }
            .tint(accent)
            .sheet(isPresented: $showNewEvent) { FieldEventForm(journal: journal) }
            .sheet(isPresented: $showHistory) { historySheet }
            .sheet(item: $selectedEvent) { event in FieldEventDetails(event: event) }
            .sheet(item: $selectedPhoto) { reference in CameraPhotoViewer(reference: reference) }
            .sheet(item: $guidanceSession) { session in TrailGuidanceView(session: session) }
            .alert("Nova saída", isPresented: $showNewJournal) {
                TextField("Nome da saída", text: $newName)
                Button("Cancelar", role: .cancel) { }
                Button("Criar") {
                    Task {
                        if await journal.newJournal(name: newName) { newName = ""; position = .automatic }
                    }
                }
            } message: { Text("A saída atual fica preservada no histórico.") }
            .onChange(of: session?.id) { _, _ in position = .automatic; exportURL = nil }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(session?.name ?? "Seu diário de campo").font(.title3.bold())
            if let date = session?.startedAt { Text(date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary) }
            if !isCurrent {
                Label("Visualizando uma saída do histórico", systemImage: "clock").font(.caption).foregroundStyle(.orange)
                Button("Voltar à saída atual") { journal.showCurrent() }
            }
            HStack(spacing: 22) {
                fieldMetric("Percurso", String(format: "%.2f km", (session?.distanceMeters ?? 0) / 1_000))
                fieldMetric("Fotos", "\(session?.events.filter { $0.kind == .photo }.count ?? 0)")
                fieldMetric("Ocorrências", "\(session?.events.filter { $0.kind != .photo }.count ?? 0)")
            }.padding(.top, 4)
            if session?.interruptionRecovered == true {
                Text("Os dados anteriores foram recuperados após uma interrupção. Ao retomar o GPS, será criado outro trecho do percurso.")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
    }

    private var trailControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Circle().fill(journal.isRecording ? Color.green : Color.gray).frame(width: 8, height: 8)
                Text(journal.locationStatus).font(.subheadline)
            }
            if journal.hasReducedAccuracy {
                Text("A localização está aproximada. Ative Localização Precisa nos Ajustes do Wildlife para desenhar melhor a trilha.")
                    .font(.caption).foregroundStyle(.orange)
            }
            HStack(spacing: 12) {
                Button {
                    if journal.isRecording { Task { await journal.stopTrail() } }
                    else { journal.startTrail() }
                } label: {
                    Label(journal.isRecording ? "Parar trilha" : "Iniciar trilha", systemImage: journal.isRecording ? "stop.fill" : "location.fill")
                        .frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent).disabled(!journal.isReady || journal.isChangingJournal)
                Button { showNewEvent = true } label: { Label("Registrar", systemImage: "plus") }
                    .buttonStyle(.bordered).disabled(!journal.isReady || journal.isChangingJournal)
            }
            Text(journal.isRecording ? "O GPS registra o percurso inclusive com a tela bloqueada enquanto o iOS permitir a sessão. Pare a trilha ao terminar." : "Inicie o GPS para registrar o percurso e associar as próximas fotos à posição do iPhone.")
                .font(.caption).foregroundStyle(.secondary)
            Text("Fotos usam o horário de recebimento da notificação. A posição pode diferir do local exato da exposição.")
                .font(.caption).foregroundStyle(.secondary)
            if !journal.isReady { Button("Tentar abrir diário novamente") { journal.retryOpening() } }
        }.fieldCard()
    }

    private var mapPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Map(position: $position) {
                ForEach(segments) { segment in
                    if segment.coordinates.count > 1 {
                        MapPolyline(coordinates: segment.coordinates).stroke(accent, lineWidth: 4)
                    }
                }
                ForEach(mapEvents) { event in
                    if let coordinate = event.coordinate {
                        if event.kind == .risk, let radius = event.radiusMeters, radius > 0 {
                            MapCircle(center: coordinate.mapCoordinate, radius: radius)
                                .foregroundStyle(event.markerColor.opacity(0.18))
                        }
                        Annotation(event.kind.title, coordinate: coordinate.mapCoordinate) {
                            Button { openEvent(event) } label: {
                                Image(systemName: event.kind.symbol)
                                    .font(.caption.bold())
                                    .foregroundStyle(Color.black)
                                    .padding(8)
                                    .background(event.markerColor, in: Circle())
                            }.buttonStyle(.plain)
                                .accessibilityLabel(event.photoPath.map { "Abrir foto " + ($0 as NSString).lastPathComponent } ?? event.kind.title)
                                .contextMenu {
                                    Button("Detalhes do registro") { selectedEvent = event }
                                }
                        }
                    }
                }
                if isCurrent, let location = journal.lastLocation, location.isFresh(at: Date()) {
                    Marker("Posição do iPhone", systemImage: "location.fill", coordinate: location.mapCoordinate).tint(.blue)
                }
            }
            .mapStyle(.standard(elevation: .flat))
            .mapControls { MapCompass(); MapScaleView() }
            .frame(height: 310)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            HStack {
                Button { position = .automatic } label: { Label("Ver percurso", systemImage: "map") }
                Spacer()
                Button {
                    if let location = journal.lastLocation, location.isFresh(at: Date()) {
                        position = .region(MKCoordinateRegion(center: location.mapCoordinate,
                            span: MKCoordinateSpan(latitudeDelta: 0.006, longitudeDelta: 0.006)))
                    } else { journal.requestPosition() }
                } label: { Label("Minha posição", systemImage: "location") }
            }.font(.caption)
            if let session, session.points.count > 1 {
                Button { guidanceSession = session } label: {
                    Label("Refazer esta trilha", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                        .frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent)
                    .disabled(isCurrent && journal.isRecording)
                if isCurrent && journal.isRecording {
                    Text("Pare a gravação desta trilha para usá-la como percurso de referência.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Text("Trilhas e registros ficam no iPhone. O mapa de fundo pode precisar de internet. O mapa exibe os marcadores mais recentes; a exportação inclui todos os registros.")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    private var eventList: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Registros").font(.headline)
                Spacer()
                Picker("Mostrar", selection: $eventFilter) {
                    Text("Ocorrências").tag("Ocorrências")
                    Text("Fotos").tag("Fotos")
                }.pickerStyle(.segmented).frame(maxWidth: 235)
            }
            if displayedEvents.isEmpty {
                Text(eventFilter == "Fotos" ? "As novas fotos detectadas pela câmera aparecerão aqui, com GPS quando houver uma posição recente." : "Registre avistamentos, pontos de apoio e ocorrências de segurança no local.")
                    .font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 10)
            }
            ForEach(displayedEvents) { event in
                Button { openEvent(event) } label: {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: event.kind.symbol).foregroundStyle(event.markerColor).frame(width: 25)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(event.kind.title).font(.subheadline.weight(.semibold))
                                if event.severity != .information { Text(event.severity.title).font(.caption2).foregroundStyle(event.markerColor) }
                            }
                            if let species = event.speciesName { Text(species).font(.subheadline.italic()) }
                            if !event.note.isEmpty { Text(event.note).font(.caption).lineLimit(2).foregroundStyle(.secondary) }
                            if let path = event.photoPath { Text((path as NSString).lastPathComponent).font(.caption.monospaced()).foregroundStyle(.secondary) }
                            if let attachments = event.attachments, !attachments.isEmpty {
                                Label("\(attachments.count) anexo(s)", systemImage: "paperclip")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Text(event.coordinate.map { "GPS ±\(Int($0.horizontalAccuracy.rounded())) m" } ?? "Sem posição GPS recente")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 5)
                        Text(event.timestamp.formatted(date: .omitted, time: .shortened)).font(.caption.monospaced()).foregroundStyle(.secondary)
                    }.padding(.vertical, 5)
                }.buttonStyle(.plain)
                    .contextMenu { Button("Detalhes do registro") { selectedEvent = event } }
            }
            if (session?.events.count ?? 0) > 150 { Text("Lista com até 150 registros recentes por categoria. Exporte o diário para acessar o conjunto completo.").font(.caption2).foregroundStyle(.secondary) }
        }.fieldCard()
    }

    private var exports: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Diário e percurso").font(.headline)
            HStack {
                Button("Exportar GPX") { export(gpx: true) }
                Spacer()
                Button("Exportar JSON") { export(gpx: false) }
            }.disabled(session == nil || exporting)
            if exporting { ProgressView("Preparando arquivo…").font(.caption) }
            if let exportURL { ShareLink(item: exportURL) { Label("Compartilhar arquivo", systemImage: "square.and.arrow.up") } }
            Text(journal.storageStatus).font(.caption2).foregroundStyle(.secondary)
            Button("Criar nova saída") { showNewJournal = true }
                .disabled(journal.isRecording || !journal.isReady || journal.isChangingJournal)
        }.fieldCard()
    }

    private var historySheet: some View {
        NavigationStack {
            List {
                Button("Mostrar saída atual") { journal.showCurrent(); showHistory = false }
                ForEach(journal.history) { item in
                    Button {
                        Task { await journal.selectSession(item.id); showHistory = false }
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(item.name).font(.headline)
                            Text(item.startedAt.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                            Text(String(format: "%.2f km · %d fotos · %d ocorrências", item.distanceMeters / 1_000, item.photos, item.occurrences))
                                .font(.caption).foregroundStyle(.secondary)
                        }.padding(.vertical, 4)
                    }.buttonStyle(.plain)
                }
            }.navigationTitle("Saídas de campo")
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Fechar") { showHistory = false } } }
        }.tint(accent)
    }

    private func export(gpx: Bool) {
        exporting = true
        Task {
            exportURL = gpx ? await journal.exportSelectedGPX() : await journal.exportSelectedJSON()
            exporting = false
        }
    }
    private func openEvent(_ event: FieldEvent) {
        if event.kind == .photo, let path = event.photoPath {
            selectedPhoto = CameraPhotoReference(path: path, origin: event.photoOrigin, recordedAt: event.timestamp)
        } else {
            selectedEvent = event
        }
    }
    private func fieldMetric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.title3.weight(.semibold)).monospacedDigit()
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct FieldEventForm: View {
    @ObservedObject var journal: FieldJournal
    @Environment(\.dismiss) private var dismiss
    @State private var kind = FieldEventKind.sighting
    @State private var severity = FieldSeverity.information
    @State private var note = ""
    @State private var species = ""
    @State private var radius = 50.0
    @State private var attachPhoto = false
    @State private var eventID = UUID()
    @State private var isSaving = false
    @State private var saveError: String?
    @StateObject private var media = FieldMediaDraft()

    var body: some View {
        NavigationStack {
            Form {
                Section("Registro") {
                    Picker("Tipo", selection: $kind) {
                        ForEach(FieldEventKind.manualCases) { value in Label(value.title, systemImage: value.symbol).tag(value) }
                    }
                    if kind == .risk || kind == .safety {
                        Picker("Atenção", selection: $severity) {
                            ForEach(FieldSeverity.allCases) { value in Text(value.title).tag(value) }
                        }
                    }
                    if kind == .risk {
                        Picker("Raio aproximado", selection: $radius) {
                            Text("Somente o ponto").tag(0.0)
                            Text("25 m").tag(25.0)
                            Text("50 m").tag(50.0)
                            Text("100 m").tag(100.0)
                            Text("250 m").tag(250.0)
                            Text("500 m").tag(500.0)
                            Text("1.000 m").tag(1_000.0)
                        }
                    }
                    if kind == .sighting { TextField("Espécie, se identificada por você", text: $species) }
                    TextField("O que você observou?", text: $note, axis: .vertical).lineLimit(3...6)
                }
                Section("Local e foto") {
                    if let fix = journal.lastLocation, fix.isFresh(at: Date()) {
                        Label(fix.coordinateText, systemImage: "location.fill")
                        Text("Precisão ±\(Int(fix.horizontalAccuracy.rounded())) m · GPS \(fix.sampledAt.formatted(date: .omitted, time: .standard))")
                            .font(.caption).foregroundStyle(.secondary)
                    } else { Text("Sem posição GPS recente. É possível salvar sem coordenadas.").font(.caption).foregroundStyle(.secondary) }
                    Button("Atualizar posição GPS") { journal.requestPosition() }
                    if let path = journal.latestPhotoPath {
                        Toggle("Associar à última foto", isOn: $attachPhoto)
                        if attachPhoto { Text((path as NSString).lastPathComponent).font(.caption.monospaced()) }
                    }
                }
                FieldAttachmentPickerSection(model: media)
                if let saveError {
                    Section {
                        Text(saveError).font(.caption).foregroundStyle(.orange)
                    }
                }
                if kind == .safety || kind == .risk {
                    Section {
                        Text("Este registro fica no seu diário. Não envia um pedido de socorro nem alerta outras pessoas.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .disabled(isSaving)
            .navigationTitle("Registrar no campo")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }.disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar") {
                        isSaving = true
                        saveError = nil
                        Task {
                            guard await media.prepareForSave() else { isSaving = false; return }
                            let saved = await journal.addEvent(id: eventID, kind: kind,
                                severity: (kind == .risk || kind == .safety) ? severity : .information,
                                note: note, radiusMeters: radius, speciesName: kind == .sighting ? species : nil,
                                photoPath: attachPhoto ? journal.latestPhotoPath : nil,
                                photoOrigin: attachPhoto ? journal.latestPhotoOrigin : nil,
                                attachments: media.attachments)
                            isSaving = false
                            if saved { media.markCommitted(); dismiss() }
                            else {
                                saveError = "O registro está retido no diário, mas não foi possível confirmar a gravação no disco. Os anexos foram conservados. Tente Salvar novamente. " + journal.storageStatus
                            }
                        }
                    }.disabled(!journal.isReady || journal.isChangingJournal || isSaving || media.isBusy || media.isRecording)
                }
            }
            .interactiveDismissDisabled(isSaving || media.isRecording || media.isBusy)
            .onDisappear { media.cancelDraft() }
        }.tint(Color(red: 0.85, green: 0.06, blue: 0.08))
    }
}

private struct FieldEventDetails: View {
    let event: FieldEvent
    @Environment(\.dismiss) private var dismiss
    @State private var selectedPhoto: CameraPhotoReference?
    var body: some View {
        NavigationStack {
            List {
                Section(event.kind.title) {
                    Label(event.severity.title, systemImage: event.kind.symbol).foregroundStyle(event.markerColor)
                    Text(event.timestamp.formatted(date: .abbreviated, time: .standard))
                    if !event.note.isEmpty { Text(event.note).textSelection(.enabled) }
                    if let species = event.speciesName { Text("Identificação informada: " + species).italic() }
                    if let path = event.photoPath {
                        Text((path as NSString).lastPathComponent).font(.body.monospaced()).textSelection(.enabled)
                        Button {
                            selectedPhoto = CameraPhotoReference(path: path, origin: event.photoOrigin, recordedAt: event.timestamp)
                        } label: { Label("Abrir fotografia", systemImage: "photo") }
                    }
                }
                Section("Localização") {
                    if let fix = event.coordinate {
                        Text(fix.coordinateText).monospacedDigit().textSelection(.enabled)
                        Text("Precisão horizontal: ±\(Int(fix.horizontalAccuracy.rounded())) m")
                        Text("Posição recebida em \(fix.sampledAt.formatted(date: .abbreviated, time: .standard))")
                        if let radius = event.radiusMeters, radius > 0 { Text("Raio de atenção informado: \(Int(radius)) m") }
                    } else { Text("Não havia uma posição GPS recente e com precisão suficiente neste registro.") }
                    Text(event.locationBasis).font(.caption).foregroundStyle(.secondary)
                }
                FieldAttachmentsView(attachments: event.attachments ?? [])
            }.navigationTitle("Detalhes")
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Fechar") { dismiss() } } }
        }
        .sheet(item: $selectedPhoto) { reference in CameraPhotoViewer(reference: reference) }
    }
}

private extension View {
    func fieldCard() -> some View {
        padding(15).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(white: 0.09), in: RoundedRectangle(cornerRadius: 16))
    }
}
