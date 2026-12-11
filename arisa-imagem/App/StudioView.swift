import SwiftUI
import UniformTypeIdentifiers

private let paper = Color(red: 0.96, green: 0.94, blue: 0.90)
private let ink = Color(red: 0.10, green: 0.15, blue: 0.15)
private let accent = Color(red: 0.55, green: 0.24, blue: 0.16)

@main
struct ArisaImagemApp: App {
    var body: some Scene { WindowGroup { StudioView() } }
}

struct StudioView: View {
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
                if studio.engine != .landscape && studio.ready == nil && !studio.busy { installation }
                if studio.engine != .landscape && studio.ready != nil && !studio.photoInstalled && !studio.busy {
                    Button { studio.install(photographic: true) } label: {
                        Label("Ativar modelo fotográfico · 917 MB", systemImage: "camera")
                    }
                }
                if studio.engine != .landscape && studio.photoInstalled {
                    Text("Realistic Vision 5.1 · SG161222 / Core ML por TokForge").font(.caption).foregroundStyle(.secondary)
                }
                if studio.engine == .landscape || studio.ready != nil {
                    DisclosureGroup("Ajustes de geração", isExpanded: $advanced) {
                        VStack(alignment: .leading, spacing: 12) {
                            TextField("Semente aleatória", text: $studio.seedInput)
                                .textFieldStyle(.roundedBorder).keyboardType(.numberPad).focused($editing)
                            Text("Repita a semente e os ajustes para recriar a composição.")
                                .font(.footnote).foregroundStyle(.secondary)
                            if studio.engine != .landscape {
                                Toggle("Refinar rostos pequenos", isOn: $studio.refineFaces)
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
                    ForEach(Engine.allCases) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).disabled(studio.busy)
                .padding(.horizontal, 22).padding(.vertical, 6).background(paper)
        }
        .background {
            if #available(iOS 18.0, *), let job = studio.translationJob {
                GenerationTranslation(job: job, studio: studio).id(job.id)
            }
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
            Text(studio.photoInstalled ? "Fotografia · 512 × 512" : "Stable Diffusion 1.5 · 512 × 512")
                .font(.footnote).foregroundStyle(.secondary)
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
            Text("Baixe o modelo de pessoas e geração livre uma vez. São 1,57 GB. Reserve 4 GB livres durante a instalação.")
                .font(.subheadline)
            Button {
                editing = false
                studio.install()
            } label: {
                Label(studio.downloaded > 0 ? "Retomar download" : "Baixar modelo", systemImage: "arrow.down.circle")
            }.buttonStyle(StudioButton())
            Button("Importar o ZIP oficial de Arquivos") { filePicker = true }
                .font(.subheadline)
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

    private func result(_ art: Artwork) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(decorative: art.image, scale: 1)
                .resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 4))
                .accessibilityHidden(false).accessibilityLabel("Imagem gerada: " + art.title)
                .accessibilityIdentifier("resultImage")
            Text(art.title).font(.system(.headline, design: .serif)).lineLimit(3)
            if let note = art.note { Text(note).font(.footnote).foregroundStyle(.secondary) }
            Text(art.details + "  ·  " + String(format: "%.1f s", art.elapsed))
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary).textSelection(.enabled)
            HStack {
                Button { Task { await studio.savePhoto() } } label: {
                    Label("Salvar em Fotos", systemImage: "square.and.arrow.down")
                }.disabled(studio.saving)
                Spacer()
                if art.recipe == studio.recipe {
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
