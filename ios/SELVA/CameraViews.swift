import SwiftUI
import UIKit

struct CameraControlsView: View {
    let address: String
    let profile: String
    var meterSuggestion: MeterExposureSuggestion? = nil
    @ObservedObject private var control = CameraControl.shared
    @ObservedObject private var session = CameraSession.shared
    @State private var addressError: String?
    @State private var confirmingApply = false
    @State private var reviewedChanges: [CameraProfileChange] = []

    var body: some View {
        List {
            Section {
                Label("AJUSTES DA CÂMERA", systemImage: "camera.aperture")
                    .font(.caption.weight(.bold)).foregroundStyle(.red)
                Text(control.status).font(.subheadline)
                if session.active {
                    Text("Pause a sessão para consultar e aplicar ajustes. Depois, reinicie o monitoramento.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if let addressError { Text(addressError).font(.footnote).foregroundStyle(.orange) }
                Button { Task { if configure() { await control.refresh() } } } label: {
                    Label(control.busy ? "Consultando…" : "Consultar câmera", systemImage: "arrow.clockwise")
                }.disabled(control.busy || session.active)
            }

            if let suggestion = meterSuggestion {
                Section("Exposição sugerida pelo fotômetro") {
                    Text(String(format: "%@ · f/%.1f · ISO %.0f", LightMeterMath.shutterLabel(suggestion.seconds), suggestion.aperture, suggestion.iso))
                        .font(.title3.bold()).monospacedDigit()
                    Text("A medição do iPhone é aproximada. Consulte primeiro a Canon e revise os controles disponíveis; o Wildlife não altera a câmera sem sua confirmação.")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("Preparar esta exposição") { control.stageMeterExposure(suggestion) }
                        .buttonStyle(.borderedProminent)
                        .disabled(control.settings.isEmpty || control.busy || session.active)
                }
            }
            if !control.settings.isEmpty {
                Section("Valores disponíveis") {
                    ForEach(control.settings) { setting in
                        VStack(alignment: .leading, spacing: 5) {
                            if setting.writable {
                                Picker(setting.title, selection: Binding(
                                    get: { control.selectedValues[setting.id] ?? setting.value },
                                    set: { control.selectedValues[setting.id] = $0 }
                                )) {
                                    if !setting.choices.contains(setting.value) {
                                        Text(setting.value.isEmpty ? "Indisponível" : setting.value).tag(setting.value)
                                    }
                                    ForEach(setting.choices, id: \.self) { value in
                                        Text(display(value, for: setting.id)).tag(value)
                                    }
                                }.disabled(control.busy || session.active)
                                if control.selectedValues[setting.id] != setting.value {
                                    Text("Na câmera: \(display(setting.value, for: setting.id))")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            } else {
                                LabeledContent(setting.title, value: display(setting.value, for: setting.id))
                                Text(setting.note).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Section("Aplicar ajustes") {
                    Text(profile).font(.headline)
                    Text(cameraProfileSummary(profile)).font(.subheadline)
                    Text(cameraProfileGuidance(profile)).font(.footnote).foregroundStyle(.secondary)
                    Button("Preparar perfil: \(profile)") { control.stageProfile(name: profile) }
                        .disabled(control.busy || session.active)
                    Text("O perfil preenche apenas valores aceitos pela câmera. Revise os ajustes e aplique abaixo.")
                        .font(.footnote).foregroundStyle(.secondary)
                    ForEach(control.pendingChanges) { change in
                        LabeledContent(change.title,
                            value: display(change.from, for: change.id) + " → " + display(change.to, for: change.id))
                            .font(.caption)
                    }
                    Button {
                        reviewedChanges = control.pendingChanges
                        confirmingApply = !reviewedChanges.isEmpty
                    } label: {
                        Label("Aplicar na câmera (\(control.pendingCount))", systemImage: "checkmark.circle.fill")
                            .frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent)
                        .disabled(control.pendingCount == 0 || control.busy || session.active)
                }
            }
            if !control.results.isEmpty {
                Section("Resultado") {
                    ForEach(Array(control.results.enumerated()), id: \.offset) { _, result in
                        Text(result).font(.footnote)
                    }
                }
            }
            Section {
                Text("Os ajustes dependem do modo de fotografia, lente e funções que a câmera disponibiliza. Cada alteração é conferida com uma nova leitura.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .scrollContentBackground(.hidden).background(Color.black)
        .task { _ = configure() }
        .onChange(of: address) { _, _ in _ = configure() }
        .confirmationDialog("Aplicar os ajustes na câmera?", isPresented: $confirmingApply, titleVisibility: .visible) {
            Button("Aplicar \(reviewedChanges.count) ajuste(s)") {
                Task { await control.applySelection(reviewed: reviewedChanges) }
            }
            Button("Cancelar", role: .cancel) { }
        } message: {
            Text(reviewedChanges.map { $0.title + ": " + display($0.from, for: $0.id) + " → " + display($0.to, for: $0.id) }.joined(separator: "\n"))
        }
    }

    private func configure() -> Bool {
        guard let base = localCameraURL(address) else { addressError = "Defina um IP local e uma porta válidos na aba Sessão."; return false }
        addressError = nil; control.configure(base: base); return true
    }
    private func display(_ value: String, for id: String) -> String {
        if value.isEmpty { return "Indisponível" }
        if value == "auto" { return "Automático" }
        if id == "av" { return "f/" + value }
        if id == "tv", value.contains("/") { return value + " s" }
        return value.replacingOccurrences(of: "_", with: " ")
    }
}

struct CameraGalleryView: View {
    let address: String
    var onAnalyze: ((UIImage, String, Bool) -> Void)? = nil
    var onAnalyzeOriginal: ((URL, String) -> Void)? = nil
    @ObservedObject private var library = CameraPhotoLibrary.shared
    @State private var scope = 0
    @State private var addressError: String?
    @State private var selectedPhoto: CameraPhotoReference?

    private var shownFiles: [CameraFile] { scope == 0 ? library.entries : library.recent }

    var body: some View {
        List {
            Section {
                Label("CÂMERA → IPHONE", systemImage: "arrow.down.circle")
                    .font(.caption.weight(.bold)).foregroundStyle(.red)
                Text(library.status).font(.subheadline)
                if let addressError { Text(addressError).font(.footnote).foregroundStyle(.orange) }
                if library.loading || library.transferring { ProgressView().controlSize(.small) }
            }
            Section("Transferência") {
                Toggle("Transferir novas fotos automaticamente", isOn: $library.automaticTransfer)
                Picker("Conteúdo", selection: $library.transferFormat) {
                    ForEach(CameraTransferFormat.allCases) { Text($0.title).tag($0) }
                }
                Picker("Salvar em", selection: $library.transferDestination) {
                    ForEach(CameraTransferDestination.allCases) { Text($0.title).tag($0) }
                }
                Stepper(value: $library.quietSeconds, in: 2...15, step: 1) {
                    Text("Aguardar \(Int(library.quietSeconds)) s após a rajada")
                }
                Text("A transferência automática acompanha somente fotos anunciadas durante a sessão. Os downloads aguardam uma pausa e são interrompidos quando uma nova rajada é detectada.")
                    .font(.footnote).foregroundStyle(.secondary)
                if library.transferFormat == .previewJPEG {
                    Text("O JPEG de visualização é uma cópia reduzida fornecida pela câmera. O RAW original permanece no cartão.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if library.queuedCount > 0 {
                    HStack {
                        Text("\(library.queuedCount) na fila").monospacedDigit()
                        Spacer()
                        Button(library.paused ? "Retomar" : "Pausar") {
                            if library.paused { library.resumeTransfers() } else { library.pauseTransfers() }
                        }
                        Button("Cancelar", role: .destructive) { library.cancelQueued() }
                    }.font(.subheadline)
                }
            }

            Section {
                Text("Toque no olho para abrir a imagem e ampliar antes de transferir o original.")
                    .font(.footnote).foregroundStyle(.secondary)
                Picker("Origem", selection: $scope) {
                    Text("Cartão").tag(0)
                    Text("Recentes").tag(1)
                    Text("No iPhone").tag(2)
                }.pickerStyle(.segmented)
                if scope == 0 {
                    HStack {
                        Button { Task { if configure() { await library.browseRoot() } } } label: {
                            Label("Cartões", systemImage: "sdcard")
                        }
                        Spacer()
                        if !library.folder.isEmpty {
                            Button { Task { await library.browseParent() } } label: {
                                Label("Voltar", systemImage: "arrow.up")
                            }
                        }
                    }.disabled(library.loading)
                    if !library.folder.isEmpty {
                        Text(library.folder.replacingOccurrences(of: "/ccapi/", with: ""))
                            .font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                if scope != 2 {
                    if shownFiles.isEmpty {
                        Text(scope == 0 ? "Consulte os cartões para abrir uma pasta." : "As novas fotos da sessão aparecerão aqui.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    ForEach(shownFiles) { file in fileRow(file) }
                    if scope == 0 && library.canLoadMore {
                        Button("Carregar próxima página") { Task { await library.browse(path: library.folder, nextPage: true) } }
                            .disabled(library.loading)
                    }
                    if shownFiles.contains(where: { !$0.isFolder }) {
                        Button("Selecionar fotos desta lista") {
                            library.selection.formUnion(shownFiles.filter { !$0.isFolder }.map(\.path))
                        }
                    }
                    if !library.selection.isEmpty {
                        Button {
                            if configure() {
                                library.enqueueOriginal(paths: library.selection.sorted())
                                library.selection = []
                            }
                        } label: {
                            Label("Baixar originais selecionados (\(library.selection.count))", systemImage: "square.and.arrow.down")
                        }.buttonStyle(.borderedProminent)
                        Button { if configure() { library.enqueueSelected() } } label: {
                            Label("Transferir conforme opções", systemImage: "slider.horizontal.3")
                        }.buttonStyle(.bordered)
                        Button("Limpar seleção") { library.selection = [] }
                    }
                }
                if scope == 2 {
                    if library.transfers.isEmpty { Text("As transferências ficam disponíveis aqui.").foregroundStyle(.secondary) }
                    ForEach(library.transfers) { record in transferRow(record) }
                }
            }
            Section {
                Text("Os arquivos locais ficam em Arquivos → No Meu iPhone → Wildlife → WildlifePhotos. RAW é preservado sem conversão ao transferir Original; a prévia e a importação no Fotos dependem do suporte do iPhone ao formato.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .scrollContentBackground(.hidden).background(Color.black)
        .task { _ = configure() }
        .onChange(of: address) { _, _ in _ = configure() }
        .sheet(item: $selectedPhoto) { reference in CameraPhotoViewer(reference: reference) }
    }

    @ViewBuilder private func fileRow(_ file: CameraFile) -> some View {
        if file.isFolder {
            Button { Task { await library.browse(path: file.path) } } label: {
                HStack { Label(file.name, systemImage: "folder"); Spacer(); Image(systemName: "chevron.right") }
            }.disabled(library.loading)
        } else {
            HStack(spacing: 12) {
                Button {
                    if library.selection.contains(file.path) { library.selection.remove(file.path) }
                    else { library.selection.insert(file.path) }
                } label: {
                    Image(systemName: library.selection.contains(file.path) ? "checkmark.circle.fill" : "circle")
                        .font(.title3).frame(width: 28, height: 36)
                }.buttonStyle(.borderless).accessibilityLabel("Selecionar " + file.name)
                VStack(alignment: .leading, spacing: 3) {
                    Text(file.name).font(.subheadline.monospaced()).lineLimit(1)
                    Text(file.isRAW ? "RAW · original" : file.fileExtension.uppercased())
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    selectedPhoto = CameraPhotoReference(path: file.path, origin: localCameraURL(address)?.absoluteString)
                } label: {
                    Image(systemName: "eye").frame(width: 32, height: 36)
                }.buttonStyle(.borderless).accessibilityLabel("Abrir prévia de " + file.name)
                Button {
                    if configure() { library.enqueueOriginal(paths: [file.path]) }
                } label: {
                    Image(systemName: "square.and.arrow.down.fill").frame(width: 32, height: 36)
                }.buttonStyle(.borderless).accessibilityLabel("Baixar original " + file.name)
            }
        }
    }
    private func transferRow(_ record: CameraTransfer) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(record.name).font(.subheadline.monospaced())
            Text(record.state + " · " + record.format.title).font(.caption).foregroundStyle(.secondary)
            if !record.detail.isEmpty { Text(record.detail).font(.caption).foregroundStyle(.secondary) }
            if let url = library.localURL(for: record) {
                HStack {
                    Button("Visualizar") {
                        selectedPhoto = CameraPhotoReference(path: record.path, origin: record.origin, recordedAt: record.receivedAt)
                    }.buttonStyle(.borderless)
                    Spacer()
                    ShareLink(item: url) { Label("Compartilhar", systemImage: "square.and.arrow.up") }
                        .buttonStyle(.borderless)
                }.font(.subheadline)
                if record.format == .original, !CameraFile(path: record.path).isRAW, let onAnalyzeOriginal {
                    Button { onAnalyzeOriginal(url, record.name) } label: {
                        Label("Analisar original", systemImage: "chart.bar.xaxis")
                    }.buttonStyle(.borderless).font(.subheadline)
                }
            }
        }.padding(.vertical, 3)
    }
    private func configure() -> Bool {
        guard let base = localCameraURL(address) else { addressError = "Defina o endereço da câmera na aba Sessão."; return false }
        addressError = nil; library.configure(base: base); return true
    }
}
