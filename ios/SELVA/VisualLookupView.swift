import SwiftUI
import UIKit
import VisionKit

/// Opened only after the user explicitly chooses Visual Look Up. This is kept
/// separate from the offline histogram/classification pipeline. Apple's UI owns
/// its results; Wildlife does not claim to extract a species from that interface.
struct VisualLookupView: View {
    let image: UIImage
    let sourceName: String
    @Environment(\.dismiss) private var dismiss
    @State private var state = VisualLookupState.loading
    @State private var speciesName = ""
    @State private var showEntry = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("Busca Visual da Apple")
                    .font(.headline)
                Text("Pode sugerir informações sobre aves, animais e plantas. A disponibilidade varia com aparelho, idioma e região; a consulta pode usar internet.")
                    .font(.subheadline).foregroundStyle(.secondary)
                VisualLookupImageView(image: image) { state = $0 }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay {
                        if case .loading = state {
                            ProgressView("Preparando Busca Visual…")
                                .padding(18).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                Label(state.message, systemImage: state.icon)
                    .font(.subheadline).fixedSize(horizontal: false, vertical: true)
                Text("As sugestões aparecem na interface da Apple. Confira as características da espécie antes de registrar uma hipótese ou identificação no caderno.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    TextField("Nome identificado (popular ou científico)", text: $speciesName)
                        .textInputAutocapitalization(.words)
                        .textFieldStyle(.roundedBorder)
                    Button("Colar") {
                        if let name = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
                            speciesName = String(name.prefix(120))
                        }
                    }.buttonStyle(.bordered)
                }
                Button { showEntry = true } label: {
                    Label("Usar identificação no caderno", systemImage: "leaf").frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent).tint(Color(red: 0.8, green: 0.02, blue: 0.08))
                Text("Após ver o resultado da Apple, informe o nome uma vez aqui. O iOS não permite ao Wildlife ler automaticamente a espécie escolhida no painel da Apple. A foto será vinculada ao formulário.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            .padding(18)
            .background(Color.black)
            .navigationTitle(sourceName.hasPrefix("photos:") ? "Imagem da fototeca" : (sourceName as NSString).lastPathComponent)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button("Fechar") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showEntry) {
            NavigationStack { SpeciesEntryForm(photoPath: sourceName, suggestedName: speciesName.trimmingCharacters(in: .whitespacesAndNewlines)) }
        }
    }
}

private enum VisualLookupState {
    case loading, ready, unrecognized, unsupported
    case failed(String)

    var message: String {
        switch self {
        case .loading: return "Analisando a imagem escolhida…"
        case .ready: return "Toque no botão de informação que a Apple apresenta no canto inferior da imagem."
        case .unrecognized: return "A Busca Visual não ofereceu informações para esta imagem. Você pode registrar a espécie manualmente."
        case .unsupported: return "A Busca Visual não está disponível neste aparelho. O caderno de espécies continua disponível."
        case .failed(let message): return "Não foi possível concluir a Busca Visual: \(message)"
        }
    }
    var icon: String {
        switch self {
        case .loading: return "hourglass"
        case .ready: return "sparkle.magnifyingglass"
        case .unrecognized, .unsupported: return "info.circle"
        case .failed: return "exclamationmark.triangle"
        }
    }
}

private struct VisualLookupImageView: UIViewControllerRepresentable {
    let image: UIImage
    let onState: (VisualLookupState) -> Void

    func makeUIViewController(context: Context) -> VisualLookupController {
        VisualLookupController(image: image, onState: onState)
    }
    func updateUIViewController(_ uiViewController: VisualLookupController, context: Context) {}
    static func dismantleUIViewController(_ uiViewController: VisualLookupController, coordinator: ()) {
        uiViewController.cancelAnalysis()
    }
}

@MainActor private final class VisualLookupController: UIViewController, ImageAnalysisInteractionDelegate {
    private let chosenImage: UIImage
    private let onState: (VisualLookupState) -> Void
    private let imageView = UIImageView()
    private let analyzer = ImageAnalyzer()
    private let interaction = ImageAnalysisInteraction()
    private var analysisTask: Task<Void, Never>?
    private var started = false

    init(image: UIImage, onState: @escaping (VisualLookupState) -> Void) {
        chosenImage = image
        self.onState = onState
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        imageView.image = chosenImage
        imageView.contentMode = .scaleAspectFit
        imageView.isUserInteractionEnabled = true
        imageView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            imageView.topAnchor.constraint(equalTo: view.topAnchor),
            imageView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        interaction.delegate = self
        interaction.preferredInteractionTypes = [.visualLookUp]
        imageView.addInteraction(interaction)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !started else { return }
        started = true
        guard ImageAnalyzer.isSupported else { onState(.unsupported); return }
        // The framework's asynchronous API suspends while it analyzes the chosen
        // image. It is never invoked by opening the normal photo zoom or preview.
        let analyzer = self.analyzer
        let image = chosenImage
        analysisTask = Task { [weak self] in
            do {
                let analysis = try await analyzer.analyze(image, configuration: ImageAnalyzer.Configuration([.visualLookUp]))
                try Task.checkCancellation()
                guard let self else { return }
                self.interaction.analysis = analysis
                self.onState(analysis.hasResults(for: .visualLookUp) ? .ready : .unrecognized)
            } catch {
                guard !Task.isCancelled else { return }
                self?.onState(.failed(error.localizedDescription))
            }
        }
    }

    func cancelAnalysis() {
        analysisTask?.cancel()
        analysisTask = nil
        interaction.analysis = nil
    }

    func presentingViewController(for interaction: ImageAnalysisInteraction) -> UIViewController? { self }
}
