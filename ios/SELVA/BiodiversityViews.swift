import SwiftUI
import MapKit

struct SpeciesNotebookView: View {
    @ObservedObject private var model = TaxonomyLookup.shared
    @State private var query = ""
    @State private var confirmedOnly = false
    @State private var create = false
    @State private var includeCoordinates = false
    @State private var exportURL: URL?
    @State private var exportGeneration = UUID()
    @State private var exporting = false

    private var records: [SpeciesIdentification] {
        model.identifications.filter { item in
            (!confirmedOnly || item.confirmedByUser) && (query.isEmpty ||
                [item.scientificName, item.commonName, item.habitat ?? "", item.behavior ?? "", item.note]
                    .joined(separator: " ").localizedStandardContains(query))
        }.sorted { $0.observationDate > $1.observationDate }
    }
    var body: some View {
        List {
            Section {
                HStack {
                    VStack(alignment: .leading) {
                        Text("\(Set(records.map(\.groupingKey)).count)").font(.largeTitle.bold())
                        Text("nomes registrados").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing) {
                        Text("\(records.count)").font(.title.bold())
                        Text("observações").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Toggle("Somente confirmadas por mim", isOn: $confirmedOnly)
                Button { create = true } label: { Label("Registrar espécie", systemImage: "plus.circle.fill") }
                    .disabled(!model.ready)
                Text("Seu caderno é privado neste iPhone. Nomes são agrupados pela grafia registrada; hipóteses precisam de revisão.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Observações") {
                if records.isEmpty { ContentUnavailableView("Nenhum registro", systemImage: "leaf", description: Text("Registre uma observação ou ajuste a busca.")) }
                ForEach(records.prefix(500)) { entry in
                    NavigationLink { SpeciesDetailView(recordID: entry.id) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.title).font(.headline)
                            if !entry.commonName.isEmpty && !entry.scientificName.isEmpty { Text(entry.commonName).font(.subheadline) }
                            HStack {
                                Image(systemName: entry.confirmedByUser ? "checkmark.seal" : "questionmark.circle")
                                Text(entry.confirmedByUser ? "Confirmada por você" : "Hipótese")
                                Spacer()
                                Text(entry.observationDate, style: .date)
                            }.font(.caption).foregroundStyle(.secondary)
                            if let habitat = entry.habitat, !habitat.isEmpty { Text(habitat).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }
                if records.count > 500 { Text("Exibindo 500 registros. Use a busca; a exportação inclui todo o caderno.").font(.caption) }
            }
            Section("Exportar caderno") {
                Toggle("Incluir locais liberados para exportação", isOn: $includeCoordinates)
                Text("Por padrão, as coordenadas não saem do caderno. Registros com local protegido permanecem sem coordenadas na exportação.").font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Preparar CSV") { prepareExport(format: "csv") }
                    Spacer()
                    Button("Preparar JSON") { prepareExport(format: "json") }
                }.disabled(model.identifications.isEmpty || model.saving || exporting)
                if let exportURL { ShareLink("Compartilhar arquivo", item: exportURL) }
                Text(model.message).font(.caption).foregroundStyle(.secondary)
            }
        }.navigationTitle("Caderno de espécies")
            .searchable(text: $query, prompt: "Nome, habitat, comportamento ou nota")
            .sheet(isPresented: $create) { NavigationStack { SpeciesEntryForm() } }
            .onChange(of: includeCoordinates) { _, _ in invalidateExport() }
            .onReceive(model.$identifications) { _ in invalidateExport() }
    }
    private func invalidateExport() { exportGeneration = UUID(); exportURL = nil; exporting = false }
    private func prepareExport(format: String) {
        let token = UUID(); exportGeneration = token; exportURL = nil; exporting = true
        let coordinates = includeCoordinates
        Task {
            let url = await model.export(format: format, includeCoordinates: coordinates)
            guard token == exportGeneration else { return }
            exportURL = url; exporting = false
        }
    }
}

private struct SpeciesDetailView: View {
    let recordID: UUID
    @ObservedObject private var model = TaxonomyLookup.shared
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var deletion = false
    @State private var photo: CameraPhotoReference?
    private var entry: SpeciesIdentification? { model.identifications.first { $0.id == recordID } }
    var body: some View {
        Group {
            if let entry {
                List {
                    Section(entry.title) {
                        if !entry.commonName.isEmpty { Text(entry.commonName) }
                        Text(entry.confirmedByUser ? "Identificação confirmada por você" : "Hipótese de identificação")
                            .foregroundStyle(entry.confirmedByUser ? Color.green : .orange)
                        LabeledContent("Observada em", value: entry.observationDate.formatted(date: .abbreviated, time: .shortened))
                        if let habitat = entry.habitat, !habitat.isEmpty { LabeledContent("Habitat", value: habitat) }
                        if let behavior = entry.behavior, !behavior.isEmpty { Text(behavior) }
                        if !entry.note.isEmpty { Text(entry.note) }
                        if let key = entry.taxonKey { Link("Referência taxonômica no GBIF", destination: URL(string: "https://www.gbif.org/species/\(key)")!) }
                    }
                    if let p = entry.coordinate, p.isValid {
                        Section("Local registrado") {
                            Map {
                                Marker(entry.title, coordinate: CLLocationCoordinate2D(latitude: p.latitude, longitude: p.longitude)).tint(.red)
                            }.frame(height: 220)
                            Text(String(format: "%.6f, %.6f · precisão ±%.0f m", p.latitude, p.longitude, p.horizontalAccuracy)).font(.caption.monospaced())
                            Text(entry.protectsLocation ? "Coordenadas protegidas nas exportações." : "Coordenadas podem ser incluídas ao exportar.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if !entry.photo.isEmpty {
                        Section("Fotografia da câmera") {
                            Text((entry.photo as NSString).lastPathComponent)
                            if CameraPhotoReference(path: entry.photo, origin: entry.photoOrigin).isValid {
                                Button("Abrir fotografia") { photo = CameraPhotoReference(path: entry.photo, origin: entry.photoOrigin, recordedAt: entry.observationDate) }
                            }
                        }
                    }
                    FieldAttachmentsView(attachments: entry.attachments ?? [])
                    ForEach((entry.attachments ?? []).filter { $0.kind == .audio }) { clip in
                        if let url = FieldMediaStore.fileURL(for: clip) {
                            NavigationLink { AudioSpectrumView(url: url, title: entry.title) } label: { Label("Ver espectrograma", systemImage: "waveform.path") }
                        }
                    }
                    Section {
                        Button("Editar registro") { editing = true }
                        Button("Excluir registro", role: .destructive) { deletion = true }
                        Text(model.message).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .sheet(isPresented: $editing) { NavigationStack { SpeciesEntryForm(existing: entry) } }
            } else { ContentUnavailableView("Registro indisponível", systemImage: "leaf") }
        }.navigationTitle("Observação")
            .sheet(item: $photo) { reference in CameraPhotoViewer(reference: reference) }
            .confirmationDialog("Excluir esta observação?", isPresented: $deletion, titleVisibility: .visible) {
                Button("Excluir observação", role: .destructive) { Task { if await model.delete(recordID) { dismiss() } } }
            } message: { Text("O registro será removido do caderno. As fotografias e gravações originais serão preservadas.") }
    }
}

private struct SpeciesPhotoChoice: Identifiable {
    let event: FieldEvent
    let trailName: String
    var id: UUID { event.id }
}

struct SpeciesEntryForm: View {
    let existing: SpeciesIdentification?
    @State private var recordID: UUID
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var model = TaxonomyLookup.shared
    @ObservedObject private var journal = FieldJournal.shared
    @StateObject private var media = FieldMediaDraft()
    @State private var query = ""
    @State private var scientific: String
    @State private var common: String
    @State private var confirmed: Bool
    @State private var observed: Date
    @State private var habitat: String
    @State private var behavior: String
    @State private var note: String
    @State private var coordinate: FieldCoordinate?
    @State private var hideLocation: Bool
    @State private var photo: String
    @State private var photoOrigin: String?
    @State private var knownPhoto: String
    @State private var taxonKey: Int?
    @State private var knownScientific: String
    @State private var kept: [FieldAttachment]
    @State private var choices: [SpeciesPhotoChoice] = []
    @State private var awaitingLocation = false
    @State private var saving = false

    /// Entry directly from a camera photograph or a reviewed visual-identification suggestion.
    /// Neither Vision nor the Apple visual lookup interface silently confirms a species.
    init(existing: SpeciesIdentification? = nil, photoPath: String? = nil,
         photoOrigin: String? = nil, suggestedName: String = "") {
        self.existing = existing; _recordID = State(initialValue: existing?.id ?? UUID())
        _scientific = State(initialValue: existing?.scientificName ?? "")
        _common = State(initialValue: existing?.commonName ?? suggestedName)
        _query = State(initialValue: suggestedName)
        _confirmed = State(initialValue: existing?.confirmedByUser ?? false)
        _observed = State(initialValue: existing?.observationDate ?? Date())
        _habitat = State(initialValue: existing?.habitat ?? "")
        _behavior = State(initialValue: existing?.behavior ?? "")
        _note = State(initialValue: existing?.note ?? "")
        _coordinate = State(initialValue: existing?.coordinate)
        _hideLocation = State(initialValue: existing?.protectsLocation ?? true)
        let initialPhoto = existing?.photo ?? photoPath ?? ImageAnalysisStore.shared.sourceName
        _photo = State(initialValue: initialPhoto); _knownPhoto = State(initialValue: initialPhoto)
        _photoOrigin = State(initialValue: existing?.photoOrigin ?? photoOrigin)
        _taxonKey = State(initialValue: existing?.taxonKey)
        _knownScientific = State(initialValue: existing?.scientificName ?? "")
        _kept = State(initialValue: existing?.attachments ?? [])
    }

    var body: some View {
        Form {
            identificationSection
            occurrenceSection
            cameraPhotoSection
            attachmentSections
            saveSection
        }.navigationTitle(existing == nil ? "Nova observação" : "Editar observação")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { media.cancelDraft(); dismiss() }.disabled(saving) } }
            .interactiveDismissDisabled(saving || media.isRecording)
            .task(id: journal.isReady) { await reloadPhotoChoices() }
            .onReceive(journal.$lastLocation) { p in
                if awaitingLocation, let p, p.isFresh(at: Date()) { coordinate = p; awaitingLocation = false }
            }
            .onDisappear { if !saving { media.cancelDraft() } }
    }

    private var identificationSection: some View {
            Section("Identificação") {
                TextField("Nome popular", text: $common)
                TextField("Nome científico", text: $scientific).textInputAutocapitalization(.never)
                Toggle("Identificação confirmada por mim", isOn: $confirmed)
                Text("A identificação sugerida é apenas uma hipótese até você conferir e ativar a confirmação.").font(.caption).foregroundStyle(.secondary)
                DisclosureGroup("Consultar nome científico") {
                    TextField("Nome para buscar", text: $query)
                    Button("Consultar GBIF") { model.search(query) }.disabled(model.searching || query.count < 2)
                    Text("A consulta envia apenas o nome digitado. Uma correspondência de nome não identifica a espécie na imagem.").font(.caption).foregroundStyle(.secondary)
                    ForEach(model.suggestions) { suggestion in
                        Button {
                            scientific = suggestion.scientificName; common = suggestion.commonName
                            knownScientific = scientific; taxonKey = suggestion.id; confirmed = false
                        } label: { VStack(alignment: .leading) { Text(suggestion.scientificName); Text(suggestion.commonName).font(.caption) } }
                    }
                    Text(model.message).font(.caption)
                }
            }

    }

    private var occurrenceSection: some View {
            Section("Ocorrência") {
                DatePicker("Data e hora", selection: $observed)
                TextField("Habitat · mata, margem, campo…", text: $habitat)
                TextField("Comportamento observado", text: $behavior, axis: .vertical).lineLimit(2...5)
                TextField("Características, dúvidas e notas", text: $note, axis: .vertical).lineLimit(3...6)
                Button { awaitingLocation = true; journal.requestPosition() } label: { Label("Usar minha posição atual", systemImage: "location") }
                if let p = coordinate {
                    Text(String(format: "%.6f, %.6f · ±%.0f m", p.latitude, p.longitude, p.horizontalAccuracy)).font(.caption.monospaced())
                    Button("Remover localização", role: .destructive) { coordinate = nil; awaitingLocation = false }
                } else { Text(awaitingLocation ? journal.locationStatus : "Sem coordenadas associadas.").font(.caption).foregroundStyle(.secondary) }
                Toggle("Proteger local nas exportações", isOn: $hideLocation)
            }

    }

    private var cameraPhotoSection: some View {
            Section("Foto da câmera") {
                TextField("Caminho da foto ou referência", text: $photo).textInputAutocapitalization(.never).autocorrectionDisabled()
                if !choices.isEmpty {
                    Menu("Vincular foto registrada na trilha") {
                        ForEach(choices) { choice in
                            Button("\((choice.event.photoPath! as NSString).lastPathComponent) · \(choice.trailName)") {
                                photo = choice.event.photoPath ?? ""; knownPhoto = photo; photoOrigin = choice.event.photoOrigin
                                coordinate = choice.event.coordinate; observed = choice.event.timestamp
                            }
                        }
                    }
                }
                Text("O local de uma foto da câmera corresponde ao recebimento do evento no iPhone. O Wildlife não altera o EXIF original.").font(.caption).foregroundStyle(.secondary)
            }

    }

    @ViewBuilder private var attachmentSections: some View {
            if !kept.isEmpty {
                FieldAttachmentsView(attachments: kept)
                Section("Gerenciar anexos existentes") {
                    ForEach(kept) { item in
                        Button("Remover vínculo: \(item.kind.title)", role: .destructive) { kept.removeAll { $0.id == item.id } }
                    }
                }
            }
            if kept.count < 8 { FieldAttachmentPickerSection(model: media) }

    }

    private var saveSection: some View {
            Section {
                Button(saving ? "Salvando…" : "Salvar observação") { Task { await save() } }
                    .disabled(saving || model.saving || !model.ready || media.isRecording || media.isBusy ||
                        kept.count + media.attachments.count > 8 || (scientific.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && common.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                Text(model.message).font(.caption).foregroundStyle(.secondary)
            }
    }

    private func reloadPhotoChoices() async {
        let sessions = await journal.sessionsSnapshot()
        var values: [SpeciesPhotoChoice] = []
        for trip in sessions {
            for event in trip.events where event.kind == .photo && event.photoPath != nil {
                values.append(SpeciesPhotoChoice(event: event, trailName: trip.name))
            }
        }
        guard !Task.isCancelled else { return }
        values.sort { $0.event.timestamp > $1.event.timestamp }
        choices = Array(values.prefix(100))
    }

    private func save() async {
        guard !saving else { return }
        saving = true
        defer { saving = false }
        guard await media.prepareForSave() else { return }
        if await model.save(id: recordID, photo: photo, scientificName: scientific, commonName: common,
            taxonKey: scientific == knownScientific ? taxonKey : nil, confirmed: confirmed, note: note,
            observedAt: observed, habitat: habitat, behavior: behavior, coordinate: coordinate,
            photoOrigin: photo == knownPhoto ? photoOrigin : nil, attachments: kept + media.attachments,
            hideLocation: hideLocation) {
            media.markCommitted(); media.cancelDraft(); dismiss()
        }
    }
}
