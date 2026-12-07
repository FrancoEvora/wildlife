import SwiftUI
import Combine

@MainActor final class CameraLensPresetBook: ObservableObject {
    static let shared = CameraLensPresetBook()
    @Published private(set) var presets: [CameraLensPreset] = []
    private let key = "wildlife.camera.lens-presets.v1"
    private init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([CameraLensPreset].self, from: data) {
            presets = Array(saved.prefix(100))
        }
    }
    private func persist() {
        if let value = try? JSONEncoder().encode(presets) {
            UserDefaults.standard.set(value, forKey: key)
        }
    }
    @discardableResult func save(name: String, lens: String, settings: [CameraSetting]) -> Bool {
        let cleanName = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100))
        let cleanLens = String(lens.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
        guard !cleanName.isEmpty, !cleanLens.isEmpty, presets.count < 100 else { return false }
        let values = Dictionary(uniqueKeysWithValues: settings.filter { setting in
            setting.writable && setting.choices.contains(setting.value)
        }.map { ($0.id, $0.value) })
        guard !values.isEmpty else { return false }
        presets.insert(CameraLensPreset(name: cleanName, lens: cleanLens, values: values), at: 0)
        persist()
        return true
    }
    func remove(_ id: UUID) {
        presets.removeAll { $0.id == id }
        persist()
    }
}

struct CameraLensPresetsView: View {
    @ObservedObject private var controls = CameraControl.shared
    @ObservedObject private var book = CameraLensPresetBook.shared
    @ObservedObject private var camera = CameraSession.shared
    @State private var lensName = ""
    @State private var presetName = ""
    @State private var message = ""
    @State private var showCamera = false
    @State private var deleting: CameraLensPreset?

    var body: some View {
        Form {
            Section("Salvar configurações por lente") {
                TextField("Nome da lente (inclui lentes manuais)", text: $lensName)
                    .textInputAutocapitalization(.words)
                TextField("Nome do preset", text: $presetName)
                Button {
                    Task {
                        guard let base = localCameraURL(camera.address) else {
                            message = "Endereço de câmera inválido."; return
                        }
                        controls.configure(base: base)
                        await controls.refresh()
                        message = controls.status
                        if lensName.isEmpty, camera.lens != "—" { lensName = camera.lens }
                    }
                } label: {
                    Label("Ler ajustes atuais da R5", systemImage: "arrow.clockwise")
                }.disabled(controls.busy || camera.active)
                if !controls.settings.isEmpty {
                    Text("\(controls.settings.filter(\.writable).count) controles editáveis consultados. O preset grava apenas os valores realmente lidos da câmera.")
                        .font(.caption).foregroundStyle(.secondary)
                    Button {
                        if book.save(name: presetName, lens: lensName, settings: controls.settings) {
                            message = "Preset salvo no iPhone. Nada foi aplicado à câmera."
                            presetName = ""
                        } else { message = "Informe lente, nome e consulte ao menos um controle editável." }
                    } label: {
                        Label("Salvar preset desta lente", systemImage: "square.and.arrow.down")
                    }.buttonStyle(.borderedProminent).disabled(controls.busy)
                }
                Text(message).font(.caption).foregroundStyle(.secondary)
            }
            Section("Presets cadastrados") {
                if book.presets.isEmpty {
                    Text("Nenhum preset por lente. Cadastre o primeiro acima.").foregroundStyle(.secondary)
                }
                ForEach(book.presets) { item in
                    VStack(alignment: .leading, spacing: 7) {
                        Text(item.name).font(.headline)
                        Text(item.lens + " · \(item.values.count) referências")
                            .font(.caption).foregroundStyle(.secondary)
                        Button {
                            let result = controls.stageLensPreset(item)
                            message = controls.status
                            if !result.selected.isEmpty { showCamera = true }
                        } label: {
                            Label("Preparar e revisar na R5", systemImage: "checklist")
                        }.buttonStyle(.bordered).disabled(controls.busy || camera.active || controls.settings.isEmpty)
                        Button("Excluir preset", role: .destructive) { deleting = item }
                            .font(.caption)
                    }.padding(.vertical, 5)
                }
            }
            Section {
                Text("A lente detectada pela câmera pode aparecer com nome genérico. Escolha manualmente a lente correta. Presets não são aplicados automaticamente e não alteram C1/C2/C3. Após preparar, revise e confirme cada valor disponível.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Presets por lente")
        .onAppear {
            if lensName.isEmpty && camera.lens != "—" { lensName = camera.lens }
        }
        .sheet(isPresented: $showCamera) {
            NavigationStack {
                CameraControlsView(address: camera.address, profile: camera.profile)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) { Button("Concluir") { showCamera = false } }
                    }
            }
        }
        .confirmationDialog("Excluir este preset?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("Excluir preset", role: .destructive) {
                if let item = deleting { book.remove(item.id) }; deleting = nil
            }
            Button("Cancelar", role: .cancel) { deleting = nil }
        } message: {
            Text("Somente o preset salvo no iPhone será removido. Nenhuma configuração da câmera será modificada.")
        }
    }
}
