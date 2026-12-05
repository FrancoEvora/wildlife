import Foundation
import Combine
import SwiftUI
import UIKit

struct BurstMeasuredFrame: Identifiable, @unchecked Sendable {
    var id: UUID { transfer.id }
    let transfer: CameraTransfer
    let image: UIImage
    let result: ImageAnalysisResult
}

@MainActor final class BurstReviewStore: ObservableObject {
    @Published private(set) var frames: [BurstMeasuredFrame] = []
    @Published private(set) var running = false
    @Published private(set) var status = "Selecione fotos já transferidas para comparar."
    @Published private(set) var progress = 0
    @Published private(set) var failures: [String] = []
    private var task: Task<Void, Never>?
    private var worker: Task<AnalysisOutput, Error>?
    private var generation = UUID()

    func cancel() {
        generation = UUID(); task?.cancel(); worker?.cancel(); task = nil; worker = nil; running = false
        status = "Comparação interrompida. As medições concluídas permanecem visíveis."
    }
    func analyze(_ records: [CameraTransfer]) {
        cancel()
        guard !CameraSession.shared.active else { status = "Pause a sessão de som antes de comparar as fotos."; return }
        let token = UUID(); generation = token
        let selected = Array(records.prefix(24))
        let sources = selected.compactMap { record -> (CameraTransfer, URL)? in
            guard let url = CameraPhotoLibrary.shared.localURL(for: record) else { return nil }; return (record, url)
        }
        guard !sources.isEmpty else { status = "Não há cópias locais disponíveis."; return }
        frames = []; failures = []; progress = 0; running = true
        task = Task {
            for (record, url) in sources {
                guard !Task.isCancelled, generation == token else { return }
                status = "Medindo \(progress + 1) de \(sources.count)…"
                let job = Task.detached(priority: .utility) {
                    try ImageAnalysisWorker.run(.file(url), name: record.path, isPreview: record.format == .previewJPEG, classify: false)
                }
                worker = job
                do {
                    let output = try await job.value
                    guard !Task.isCancelled, generation == token else { return }
                    // Keep only a small rendered thumbnail per frame; metrics use the same 1024-px pipeline.
                    let source = output.preview
                    let longest = max(source.size.width, source.size.height)
                    let scale = min(1, 320 / max(1, longest))
                    let size = CGSize(width: source.size.width * scale, height: source.size.height * scale)
                    let format = UIGraphicsImageRendererFormat(); format.scale = 1
                    let thumbnail = UIGraphicsImageRenderer(size: size, format: format).image { _ in source.draw(in: CGRect(origin: .zero, size: size)) }
                    frames.append(BurstMeasuredFrame(transfer: record, image: thumbnail, result: output.result))
                } catch {
                    guard !Task.isCancelled, generation == token else { return }
                    failures.append("\(record.name): \(error.localizedDescription)")
                }
                progress += 1
                worker = nil
            }
            guard generation == token else { return }
            running = false; task = nil
            status = "\(frames.count) fotos medidas. \(failures.count) não puderam ser abertas."
        }
    }
    var groups: [[BurstMeasuredFrame]] {
        let keys = frames.map { frame in
            BurstFrameKey(id: frame.id, origin: frame.transfer.origin,
                directory: (frame.transfer.path as NSString).deletingLastPathComponent,
                capturedAt: frame.result.metadata.capturedAt)
        }
        let byID = Dictionary(uniqueKeysWithValues: frames.map { ($0.id, $0) })
        return BurstGrouping.groups(keys).map { ids in ids.compactMap { byID[$0] } }
    }
}

struct BurstReviewView: View {
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var session = CameraSession.shared
    @ObservedObject private var library = CameraPhotoLibrary.shared
    @StateObject private var store = BurstReviewStore()
    @State private var selected = Set<UUID>()
    @State private var search = ""
    @State private var sort = "Centro"
    @State private var grouping = false
    @State private var showing: CameraPhotoReference?
    @State private var onlyOriginals = false
    @State private var manualPickerExpanded = false
    private var available: [CameraTransfer] {
        var identities = Set<String>()
        return library.transfers.filter { record in
            guard library.localURL(for: record) != nil, (!onlyOriginals || record.format == .original),
                  search.isEmpty || record.name.localizedCaseInsensitiveContains(search) else { return false }
            return identities.insert(record.origin + "|" + record.path + "|" + record.format.rawValue).inserted
        }.sorted { $0.receivedAt > $1.receivedAt }.prefix(150).map { $0 }
    }
    var body: some View {
        List {
            Section {
                if session.active { Label("Pause a sessão de som para iniciar a comparação.", systemImage: "pause.circle").foregroundStyle(.orange) }
                Text("Triagem local de até 24 fotos por comparação. Nenhuma fotografia é excluída automaticamente.").font(.subheadline)
                Text("A ordem usa a quantidade de bordas e textura na imagem reduzida. Ruído e o fundo também elevam esse índice. Confira olhos, pose e intenção da imagem no visualizador.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Comparar agora") {
                Text("Escolha uma sequência recente com um toque. O Wildlife analisa as cópias já salvas neste iPhone; nenhuma imagem é excluída.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Button { store.analyze(Array(available.prefix(12))) } label: {
                    Label("Comparar as 12 últimas fotos", systemImage: "square.stack.3d.up.fill")
                        .frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent).disabled(available.isEmpty || store.running || session.active)
                Button { store.analyze(Array(available.prefix(24))) } label: {
                    Label("Comparar até 24 fotos recentes", systemImage: "rectangle.stack")
                        .frame(maxWidth: .infinity)
                }.buttonStyle(.bordered).disabled(available.isEmpty || store.running || session.active)
                Text("\(available.count) fotos locais disponíveis. A lista usa os downloads; arquivos ainda no cartão precisam ser transferidos primeiro.")
                    .font(.caption).foregroundStyle(.secondary)
                if store.running {
                    HStack { ProgressView(); Text(store.status); Spacer(); Button("Cancelar") { store.cancel() } }
                } else {
                    Text(store.status).font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Seleção personalizada") {
                DisclosureGroup("Escolher arquivos manualmente (até 24)", isExpanded: $manualPickerExpanded) {
                    Toggle("Somente originais transferidos", isOn: $onlyOriginals).disabled(store.running)
                    if available.isEmpty { Text("Use a aba Fotos para baixar originais ou JPEGs de visualização. RAW sem prévia pode não ser decodificado pelo iPhone.").font(.caption).foregroundStyle(.secondary) }
                    ForEach(available) { item in
                        Button { toggle(item.id) } label: {
                            HStack {
                                Image(systemName: selected.contains(item.id) ? "checkmark.circle.fill" : "circle")
                                VStack(alignment: .leading) {
                                    Text(item.name).foregroundStyle(.primary)
                                    Text(item.format == .original ? "Original" : "Prévia JPEG").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                        }.disabled(store.running)
                    }
                    HStack {
                        Button("Selecionar 12 recentes") { selected = Set(available.prefix(12).map(\.id)) }.disabled(store.running)
                        Spacer()
                        Button("Limpar") { selected = [] }.disabled(store.running)
                    }.font(.caption)
                }
                Button {
                    store.analyze(available.filter { selected.contains($0.id) })
                } label: {
                    Label("Comparar \(selected.count) selecionadas", systemImage: "chart.bar.xaxis")
                        .frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent).disabled(selected.isEmpty || store.running || session.active)
            }
            if !store.frames.isEmpty { results }
            if !store.failures.isEmpty {
                Section("Arquivos não analisados") { ForEach(Array(store.failures.enumerated()), id: \.offset) { _, failure in Text(failure).font(.caption).foregroundStyle(.secondary) } }
            }
        }.navigationTitle("Comparar rajada")
            .searchable(text: $search, prompt: "Nome do arquivo")
            .onChange(of: onlyOriginals) { _, _ in selected = [] }
            .onChange(of: search) { _, _ in selected = selected.intersection(Set(available.map(\.id))) }
            .sheet(item: $showing) { reference in CameraPhotoViewer(reference: reference) }
            .onChange(of: session.active) { _, active in if active && store.running { store.cancel() } }
            .onChange(of: scenePhase) { _, phase in if phase != .active && store.running { store.cancel() } }
            .onDisappear { if store.running { store.cancel() } }
    }
    private var results: some View {
        Section("Comparação visual") {
            Text("A primeira foto é a líder apenas pelo critério de ordenação escolhido. Confira olhos, postura e movimento ampliando cada imagem.")
                .font(.caption).foregroundStyle(.secondary)
            Picker("Ordenar", selection: $sort) { Text("Centro").tag("Centro"); Text("Imagem inteira").tag("Imagem inteira"); Text("Menos brancos saturados").tag("Menos brancos saturados") }
            Toggle("Agrupar por horário EXIF", isOn: $grouping)
            if grouping {
                Text("Grupos por câmera/endereço, pasta e intervalo EXIF de até 2 segundos entre fotos. Horários ausentes ficam separados. O agrupamento é uma ajuda de seleção e não identifica com certeza uma rajada física.").font(.caption).foregroundStyle(.secondary)
                ForEach(Array(store.groups.enumerated()), id: \.offset) { index, group in
                    Text("Sequência \(index + 1) · \(group.count) fotos").font(.headline)
                    ForEach(ordered(group)) { frame in frameRow(frame) }
                }
            } else {
                ForEach(ordered(store.frames)) { frame in frameRow(frame) }
            }
            Text("As fotos podem ter dimensões e processamento diferentes. Evite comparar prévias comprimidas com originais ou cenas distintas. Horário EXIF sem fuso usa o fuso do iPhone apenas para ordenar.").font(.caption).foregroundStyle(.secondary)
        }
    }
    private func toggle(_ id: UUID) {
        if selected.contains(id) { selected.remove(id) }
        else if selected.count < 24 { selected.insert(id) }
    }
    private func ordered(_ values: [BurstMeasuredFrame]) -> [BurstMeasuredFrame] {
        values.sorted {
            if sort == "Menos brancos saturados" { return $0.result.metrics.highlightClippingPercent < $1.result.metrics.highlightClippingPercent }
            if sort == "Imagem inteira" { return $0.result.metrics.laplacianVariance > $1.result.metrics.laplacianVariance }
            return $0.result.metrics.centerLaplacianVariance > $1.result.metrics.centerLaplacianVariance
        }
    }
    private func frameRow(_ frame: BurstMeasuredFrame) -> some View {
        Button {
            showing = CameraPhotoReference(path: frame.transfer.path, origin: frame.transfer.origin, recordedAt: frame.result.metadata.capturedAt)
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(uiImage: frame.image).resizable().scaledToFit().frame(width: 90, height: 75).clipShape(RoundedRectangle(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 4) {
                    Text(frame.transfer.name).font(.subheadline).foregroundStyle(.primary)
                    Text(String(format: "Centro %.1f · total %.1f", frame.result.metrics.centerLaplacianVariance, frame.result.metrics.laplacianVariance)).font(.caption.monospacedDigit())
                    Text(String(format: "Brancos %.2f%% · pretos %.2f%%", frame.result.metrics.highlightClippingPercent, frame.result.metrics.shadowClippingPercent)).font(.caption)
                    if !frame.result.exposureMetadata.isEmpty { Text(frame.result.exposureMetadata.joined(separator: " · ")).font(.caption2) }
                }.foregroundStyle(.secondary)
            }
        }.buttonStyle(.plain)
    }
}
