import SwiftUI
import UniformTypeIdentifiers

private let paper = Color(red: 0.96, green: 0.94, blue: 0.90)
private let ink = Color(red: 0.10, green: 0.15, blue: 0.15)
private let accent = Color(red: 0.55, green: 0.24, blue: 0.16)

@main
struct ArisaImagemApp: App {
    init() {
        #if targetEnvironment(simulator)
        // The virtual GPU lacks the SIMD reductions used by the quantized sampler.
        setenv("GGML_METAL_DEVICES", "0", 1)
        #endif
        setenv("GGML_METAL_TENSOR_DISABLE", "1", 1)
        setenv("GGML_METAL_FUSION_DISABLE", "1", 1)
    }
    var body: some Scene { WindowGroup { StudioView() } }
}

struct StudioView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var studio = Studio()
    @State private var filePicker = false
    @State private var advanced = false
    @FocusState private var editing: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 23) {
                Text("Arisa Imagem")
                    .font(.system(size: 38, weight: .medium, design: .serif))
                    .accessibilityAddTraits(.isHeader)
                switch studio.engine {
                case .people:
                    PeopleFields(brief: $studio.people, message: $studio.message).disabled(studio.busy)
                case .free:
                    freeControls
                case .landscape:
                    landscapeControls
                }
                if studio.wantsPhotograph {
                    modelSelection
                }
                if studio.wantsPhotograph && studio.ready != nil {
                    if studio.visualReady {
                        Toggle("Conferir a imagem com a descrição", isOn: $studio.checkDescription)
                            .disabled(studio.busy)
                    } else if !studio.busy {
                        Button("Ativar conferência visual · 305 MB") { studio.installVisual() }
                    }
                }
                if studio.engine != .landscape && studio.ready == nil && !studio.busy { installation }
                if studio.engine == .people && !studio.wantsPhotograph && studio.ready != nil {
                    Text(studio.modelName).font(.footnote).foregroundStyle(.secondary)
                }
                if studio.engine == .landscape || studio.ready != nil {
                    DisclosureGroup("Ajustes de geração", isExpanded: $advanced) {
                        VStack(alignment: .leading, spacing: 12) {
                            TextField("Semente aleatória", text: $studio.seedInput)
                                .textFieldStyle(.roundedBorder).keyboardType(.numberPad).focused($editing)
                            Text("Repita a semente e os ajustes para recriar a composição.")
                                .font(.footnote).foregroundStyle(.secondary)
                            if studio.engine != .landscape && !studio.usesZ {
                                if studio.wantsPhotograph { Toggle("Refinar rostos pequenos", isOn: $studio.refineFaces) }
                                Picker("Passos", selection: $studio.steps) {
                                    ForEach([12, 20, 30], id: \.self) { Text("\($0) passos").tag($0) }
                                }.pickerStyle(.segmented)
                            }
                        }.padding(.top, 8)
                    }.disabled(studio.busy)
                    if !studio.busy {
                        Button {
                            editing = false
                            studio.generate()
                        } label: { Label("Gerar imagem", systemImage: "sparkles") }
                            .buttonStyle(StudioButton()).disabled(!studio.canGenerate)
                            .accessibilityIdentifier("generate")
                    }
                }
                if studio.busy { progress }
                if let art = studio.artwork { result(art) }
            }.padding(.horizontal, 22).padding(.top, 24).padding(.bottom, 36)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            Picker("Gerador", selection: $studio.engine) {
                    ForEach(StudioMode.allCases) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).disabled(studio.busy)
                .padding(.horizontal, 22).padding(.vertical, 6).background(paper)
        }
        .background {
            if #available(iOS 18.0, *), let job = studio.translationJob {
                GenerationTranslation(job: job, studio: studio).id(job.id)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { studio.refreshMemory() }
        }
        .onChange(of: studio.wantsPhotograph) { _, enabled in
            if enabled { studio.refreshMemory() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            studio.refreshMemory()
        }
        .scrollDismissesKeyboard(.interactively)
        .background(paper.ignoresSafeArea())
        .foregroundStyle(ink).tint(accent).preferredColorScheme(.light)
        .fileImporter(isPresented: $filePicker, allowedContentTypes: [.zip]) { selection in
            switch selection {
            case .success(let url): studio.install(from: url)
            case .failure(let error):
                if (error as NSError).code != NSUserCancelledError { studio.message = error.localizedDescription }
            }
        }
        .alert("Arisa Imagem", isPresented: Binding(get: { studio.message != nil }, set: { if !$0 { studio.message = nil } })) {
            Button("OK") { studio.message = nil }
        } message: { Text(studio.message ?? "") }
    }

    private var modelSelection: some View {
        VStack(alignment: .leading, spacing: 10) {
            LabeledContent("Modelo") {
                Picker("Modelo fotográfico", selection: Binding(get: { studio.photoModel }, set: studio.selectPhotoModel)) {
                    ForEach(PhotoModel.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.labelsHidden().pickerStyle(.menu)
            }
            if let limit = studio.zMemoryLimit {
                Text(limit.description).font(.footnote).foregroundStyle(.secondary)
                Text(studio.photoURL == nil ? "Realistic Vision selecionado para download." : "Realistic Vision selecionado e pronto para gerar.")
                    .font(.subheadline.weight(.medium))
                Button("Verificar memória para o Z-Image") { studio.selectPhotoModel(.zTurbo) }
                    .font(.subheadline)
            } else if studio.usesZ {
                Text("Experimental · 9 passos. Fotos de corpo inteiro usam o formato vertical de 512 × 768.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }.disabled(studio.busy)
    }

    private var landscapeControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Paisagens ilustradas").font(.title2.weight(.medium))
            Text("Horizonte · Modelo local · 1024 × 1024")
                .font(.footnote).foregroundStyle(.secondary)
            LabeledContent("Cenário") {
                Picker("Cenário", selection: $studio.scene) {
                    ForEach(Landscape.allCases) { Text($0.title).tag($0) }
                }.labelsHidden()
            }
            Divider()
            LabeledContent("Luz") {
                Picker("Luz", selection: $studio.light) {
                    ForEach(Daylight.allCases) { Text($0.title).tag($0) }
                }.labelsHidden()
            }
        }.disabled(studio.busy)
    }

    private var freeControls: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Texto para imagem").font(.title2.weight(.medium))
            Picker("Estilo", selection: $studio.freeStyle) {
                ForEach(FreeStyle.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).disabled(studio.busy)
            if !studio.wantsPhotograph {
                Text(studio.modelName + " · 512 × 512").font(.footnote).foregroundStyle(.secondary)
            }
            TextField("Descreva a cena…", text: $studio.prompt, axis: .vertical)
                .lineLimit(3...8).padding(14)
                .background(.white.opacity(0.8), in: RoundedRectangle(cornerRadius: 12))
                .focused($editing).disabled(studio.busy)
            Text("Escreva em português ou inglês. O app prepara a descrição no iPhone.")
                .font(.footnote).foregroundStyle(.secondary)
            if studio.prompt.isEmpty {
                Button("Usar exemplo de fotografia") {
                    studio.prompt = "Wildlife photograph of a kingfisher perched on a branch above a quiet lake, soft morning light, detailed feathers"
                }.font(.subheadline).disabled(studio.busy)
            }
        }
    }

    private var installation: some View {
        VStack(alignment: .leading, spacing: 12) {
            Divider()
            Text(studio.usesZ ? "Z-Image-Turbo · 7 GB. Baixe por Wi-Fi. A geração acontece no iPhone." : studio.wantsPhotograph ? "Realistic Vision 5.1 · 917 MB. Baixe uma vez para gerar fotos no iPhone." :
                    "Stable Diffusion 1.5 · 1,57 GB. Reserve 4 GB durante a instalação.")
                .font(.subheadline)
            Button {
                editing = false
                studio.install()
            } label: {
                Label(studio.downloaded > 0 ? "Retomar download" : "Baixar " + studio.modelName, systemImage: "arrow.down.circle")
            }.buttonStyle(StudioButton())
            if !studio.usesZ {
                Button("Importar o ZIP oficial de Arquivos") { filePicker = true }.font(.subheadline)
            }
        }
    }

    private var progress: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let value = studio.fraction { ProgressView(value: value) }
            else { ProgressView() }
            HStack {
                Text(studio.phase)
                Spacer()
                Button("Cancelar") { studio.cancel() }
            }.font(.footnote)
        }.accessibilityElement(children: .combine)
    }

    private func artworkImage(_ art: Artwork) -> some View {
        Image(decorative: art.image, scale: 1)
            .resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 4))
            .accessibilityHidden(false).accessibilityLabel("Imagem gerada: " + art.title)
            .accessibilityIdentifier("resultImage")
    }

    private func result(_ art: Artwork) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if studio.showingPrevious || art.recipe != studio.recipe || art.modelName != studio.modelName {
                Text("Resultado anterior").font(.headline)
            }
            if let reason = art.reviewReason {
                Label("Tentativa a revisar", systemImage: "eye").font(.headline)
                Text("A conferência não confirmou: " + reason + ".").font(.subheadline)
                DisclosureGroup("Ver a tentativa") { artworkImage(art) }
                    .id(art.seed)
            } else {
                artworkImage(art)
            }
            Text(art.title).font(.system(.headline, design: .serif)).lineLimit(3)
            if let text = art.generationPrompt {
                DisclosureGroup("Texto usado na geração") {
                    Text(text).font(.footnote).textSelection(.enabled)
                }
            }
            if let note = art.note { Text(note).font(.footnote).foregroundStyle(.secondary) }
            Text(art.details + "  ·  " + String(format: "%.1f s", art.elapsed))
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary).textSelection(.enabled)
            HStack {
                Button { Task { await studio.savePhoto() } } label: {
                    Label(art.reviewReason == nil ? "Salvar em Fotos" : "Salvar tentativa", systemImage: "square.and.arrow.down")
                }.disabled(studio.saving)
                Spacer()
                if art.recipe == studio.recipe && art.modelName == studio.modelName {
                    Button("Nova variação") { studio.generate(newVariation: true) }
                        .disabled(!studio.canGenerate)
                }
            }.font(.subheadline.weight(.medium))
        }
    }
}

private struct StudioButton: ButtonStyle {
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
            .background(ink, in: RoundedRectangle(cornerRadius: 12))
            .foregroundStyle(paper).opacity(!enabled ? 0.4 : (configuration.isPressed ? 0.75 : 1))
    }
}
