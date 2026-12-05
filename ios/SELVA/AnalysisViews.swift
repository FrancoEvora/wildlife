import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct AnalysisView: View {
    @ObservedObject private var store = ImageAnalysisStore.shared
    @State private var selection: PhotosPickerItem?
    @State private var showFiles = false
    @State private var showZoom = false
    @State private var importing = false
    @State private var importError: String?
    @State private var photoImportTask: Task<Void, Never>?
    @State private var importGeneration = UUID()
    @State private var rgbHistogram = false
    @State private var saveMeasurement = false
    @State private var lookupSelection: LookupSelection?
    @State private var speciesPrefill: SpeciesPrefill?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                importPanel
                if importing || store.isAnalyzing {
                    HStack { ProgressView(); Text(importing ? "Abrindo imagem…" : store.status); Spacer() }
                    if store.isAnalyzing { Button("Cancelar análise") { store.cancel() } }
                } else {
                    Text(store.status).font(.caption).foregroundStyle(.secondary)
                }
                if let image = store.preview {
                    Button { showZoom = true } label: {
                        Image(uiImage: image).resizable().scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                    Text("Toque na imagem para ampliar a prévia analisada.").font(.caption).foregroundStyle(.secondary)
                }
                if let result = store.result {
                    sourcePanel(result)
                    exposurePanel(result)
                    detailPanel(result)
                    Button { saveMeasurement = true } label: { Label("Salvar medição no laboratório de lentes", systemImage: "camera.aperture") }
                        .buttonStyle(.bordered)
                    NavigationLink { EquipmentLabView() } label: { Label("Abrir laboratório de lentes", systemImage: "chart.xyaxis.line") }
                    subjectPanel(result)
                    visualPanel(result)
                    if !result.notices.isEmpty {
                        AnalysisCard {
                            ForEach(Array(result.notices.enumerated()), id: \.offset) { _, notice in
                                Label(notice, systemImage: "info.circle").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .padding(18)
        }
        .background(Color.black)
        .navigationTitle("Análise")
        .onChange(of: selection) { _, newSelection in
            guard let newSelection else { return }
            photoImportTask?.cancel()
            let token = UUID()
            importGeneration = token
            importing = true
            photoImportTask = Task {
                defer { if importGeneration == token { importing = false } }
                do {
                    guard let data = try await newSelection.loadTransferable(type: Data.self) else {
                        if importGeneration == token { importError = "Não foi possível carregar esta foto." }
                        return
                    }
                    try Task.checkCancellation()
                    guard importGeneration == token else { return }
                    store.analyze(data: data, sourceName: "photos:" + (newSelection.itemIdentifier ?? UUID().uuidString))
                } catch {
                    guard !Task.isCancelled, importGeneration == token else { return }
                    importError = error.localizedDescription
                }
            }
        }
        .onDisappear {
            importGeneration = UUID()
            photoImportTask?.cancel()
            photoImportTask = nil
            importing = false
        }
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.image], allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls): if let url = urls.first { importImage(url) }
            case .failure(let error): importError = error.localizedDescription
            }
        }
        .alert("Não foi possível abrir", isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
            Button("OK", role: .cancel) { importError = nil }
        } message: { Text(importError ?? "") }
        .fullScreenCover(isPresented: $showZoom) {
            if let image = store.preview { AnalysisZoomView(image: image) }
        }
        .sheet(isPresented: $saveMeasurement) {
            if let result = store.result { NavigationStack { SaveLensObservationView(result: result) } }
        }
        .sheet(item: $lookupSelection) { selection in
            VisualLookupView(image: selection.image, sourceName: selection.sourceName)
        }
        .sheet(item: $speciesPrefill) { seed in
            NavigationStack { SpeciesEntryForm(photoPath: seed.photo, suggestedName: seed.name) }
        }
    }

    private var importPanel: some View {
        AnalysisCard {
            Text("Exposição, detalhe e assunto").font(.headline)
            Text("Escolha uma foto do iPhone ou envie uma prévia pela aba Fotos. Histograma, detalhe e sugestões de assunto são calculados neste aparelho. A Busca Visual da Apple é opcional.")
                .font(.subheadline).foregroundStyle(.secondary)
            HStack {
                PhotosPicker(selection: $selection, matching: .images, photoLibrary: .shared()) {
                    Label("Fototeca", systemImage: "photo.on.rectangle")
                }
                .buttonStyle(.borderedProminent).tint(Color(red: 0.8, green: 0.02, blue: 0.08))
                Button { showFiles = true } label: { Label("Arquivos", systemImage: "folder") }
                    .buttonStyle(.bordered)
            }
            .disabled(importing || store.isAnalyzing)
        }
    }

    private func sourcePanel(_ result: ImageAnalysisResult) -> some View {
        AnalysisCard {
            Text(result.sourceName.hasPrefix("photos:") ? "Imagem da fototeca" : (result.sourceName as NSString).lastPathComponent)
                .font(.subheadline.weight(.semibold)).textSelection(.enabled)
            Text("Fonte: \(result.sourceWidth) × \(result.sourceHeight) px · amostra: \(result.metrics.width) × \(result.metrics.height) px")
                .font(.caption).foregroundStyle(.secondary)
            if !result.exposureMetadata.isEmpty {
                Text(result.exposureMetadata.joined(separator: " · ")).font(.caption.monospaced())
            }
            if let camera = result.metadata.camera { Text(camera).font(.caption).foregroundStyle(.secondary) }
            if let lens = result.metadata.lens { Text(lens).font(.caption).foregroundStyle(.secondary) }
            if let focal = result.metadata.focalMM { Text(String(format: "%.1f mm", focal)).font(.caption.monospacedDigit()) }
            if result.isPreview {
                Label("Prévia JPEG da câmera", systemImage: "photo.badge.checkmark").font(.caption).foregroundStyle(.orange)
            }
        }
    }

    private func exposurePanel(_ result: ImageAnalysisResult) -> some View {
        AnalysisCard {
            Text("Histograma").font(.headline)
            Picker("Canais", selection: $rgbHistogram) {
                Text("Luminosidade").tag(false)
                Text("RGB").tag(true)
            }.pickerStyle(.segmented)
            HistogramView(metrics: result.metrics, rgb: rgbHistogram).frame(height: 150)
            HStack { Text("0 · preto"); Spacer(); Text("255 · branco") }.font(.caption2).foregroundStyle(.secondary)
            HStack {
                analysisMetric("Preto ≤ 2", String(format: "%.2f%%", result.metrics.shadowClippingPercent))
                analysisMetric("Branco ≥ 253", String(format: "%.2f%%", result.metrics.highlightClippingPercent))
                analysisMetric("Média", String(format: "%.0f/255", result.metrics.meanLuma))
            }
            Text("Percentuais da luminância na imagem renderizada de 8 bits. Não medem a margem de recuperação do RAW nem substituem o fotômetro da câmera.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func detailPanel(_ result: ImageAnalysisResult) -> some View {
        AnalysisCard {
            Text("Detalhe e nitidez aparente").font(.headline)
            HStack {
                analysisMetric("Imagem inteira", String(format: "%.1f", result.metrics.laplacianVariance))
                analysisMetric("Centro (50%)", String(format: "%.1f", result.metrics.centerLaplacianVariance))
                analysisMetric("Periferia", String(format: "%.1f", result.metrics.peripheryLaplacianVariance))
            }
            Text("Índice: variância do Laplaciano da luminância. Valores maiores indicam mais bordas, textura ou ruído. Compare fotos do mesmo assunto e enquadramento; o índice não confirma foco nos olhos ou identifica sozinho uma foto tremida.")
                .font(.caption).foregroundStyle(.secondary)
            Text("Amostra reduzida a até 1024 px no lado maior. Amplie a foto para conferir o detalhe que importa.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func subjectPanel(_ result: ImageAnalysisResult) -> some View {
        AnalysisCard {
            Text("Assunto sugerido").font(.headline)
            ForEach(result.subjects) { candidate in
                HStack {
                    VStack(alignment: .leading) {
                        Text(candidate.displayName)
                        Text(String(format: "%.0f%% · assunto sugerido", candidate.confidence * 100))
                            .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Usar") {
                        speciesPrefill = SpeciesPrefill(name: candidate.displayName, photo: result.sourceName)
                    }.buttonStyle(.bordered).font(.caption)
                }.font(.subheadline)
            }
            Button {
                speciesPrefill = SpeciesPrefill(name: "", photo: result.sourceName)
            } label: { Label("Registrar espécie desta imagem", systemImage: "leaf") }
                .buttonStyle(.bordered)
            Text("Use um assunto sugerido apenas como ponto de partida; confirme o nome da espécie antes de marcá-la como identificada.")
                .font(.caption).foregroundStyle(.secondary)
            Button {
                if let image = store.preview {
                    lookupSelection = LookupSelection(image: image, sourceName: result.sourceName)
                }
            } label: {
                Label("Consultar na Busca Visual", systemImage: "sparkle.magnifyingglass")
            }
            .buttonStyle(.borderedProminent).tint(Color(red: 0.8, green: 0.02, blue: 0.08))
            .disabled(store.preview == nil || store.isAnalyzing)
            Text("Consulta opcional com a interface da Apple. Pode depender de internet, idioma e região. As sugestões precisam da sua avaliação.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func visualPanel(_ result: ImageAnalysisResult) -> some View {
        AnalysisCard {
            Text("Triagem visual").font(.headline)
            if let score = result.aestheticsScore {
                HStack {
                    Text("Avaliação Apple Vision")
                    Spacer()
                    Text(String(format: "%+.2f", score)).monospacedDigit().font(.title3.weight(.semibold))
                }
                Text("Escala de −1 a +1: maior significa que o modelo considera a imagem visualmente mais desejável. É uma opinião automatizada, não uma medida técnica de foco nem uma nota de valor fotográfico.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Avaliação visual indisponível. As medições de exposição e detalhe continuam disponíveis.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func analysisMetric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.subheadline.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func importImage(_ url: URL) {
        store.analyze(fileURL: url, sourceName: url.lastPathComponent)
    }
}

private struct SpeciesPrefill: Identifiable {
    let id = UUID()
    let name: String
    let photo: String
}

private struct LookupSelection: Identifiable {
    let id = UUID()
    let image: UIImage
    let sourceName: String
}

private struct AnalysisCard<Content: View>: View {
    private let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(white: 0.09), in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct HistogramView: View {
    let metrics: ImageMetrics
    let rgb: Bool
    var body: some View {
        Canvas { context, size in
            let series: [([Int], Color)] = rgb
                ? [(metrics.redHistogram, .red), (metrics.greenHistogram, .green), (metrics.blueHistogram, .blue)]
                : [(metrics.lumaHistogram, .white)]
            let peak = Double(max(1, series.flatMap { $0.0 }.max() ?? 1))
            for (histogram, color) in series {
                var line = Path()
                line.move(to: CGPoint(x: 0, y: size.height))
                for (index, count) in histogram.enumerated() {
                    let x = CGFloat(index) / 255 * size.width
                    let y = size.height * (1 - CGFloat(Double(count) / peak))
                    line.addLine(to: CGPoint(x: x, y: y))
                }
                line.addLine(to: CGPoint(x: size.width, y: size.height))
                line.closeSubpath()
                context.fill(line, with: .color(color.opacity(rgb ? 0.15 : 0.20)))
                context.stroke(line, with: .color(color.opacity(0.85)), lineWidth: 1)
            }
        }
        .background(Color.black, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityLabel(rgb ? "Histograma dos canais vermelho, verde e azul" : "Histograma de luminância")
    }
}

private struct AnalysisZoomView: View {
    let image: UIImage
    @Environment(\.dismiss) private var dismiss
    @State private var zoom = 1.0
    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                let fit = min(proxy.size.width / max(1, image.size.width), proxy.size.height / max(1, image.size.height))
                ScrollView([.horizontal, .vertical]) {
                    Image(uiImage: image).resizable()
                        .frame(width: image.size.width * fit * zoom, height: image.size.height * fit * zoom)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Color.black)
            .navigationTitle("Inspecionar a imagem")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Fechar") { dismiss() } }
                ToolbarItem(placement: .bottomBar) {
                    HStack { Text("Zoom"); Slider(value: $zoom, in: 1...8); Text(String(format: "%.1f×", zoom)).monospacedDigit() }
                }
            }
        }.preferredColorScheme(.dark)
    }
}
