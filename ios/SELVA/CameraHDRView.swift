import SwiftUI
import UIKit

private struct PreparedHDR {
    var base: URL
    var tvPath: String
    var shutterPath: String
    var plan: HDRShutterPlan
}

@MainActor private final class CameraHDRRunner: ObservableObject {
    @Published private(set) var prepared: HDRShutterPlan?
    @Published private(set) var status = "Prepare a sequência com a R5 em M, ISO fixo e AEB desligado."
    @Published private(set) var working = false
    @Published private(set) var accepted = 0
    private var preparation: PreparedHDR?
    private var task: Task<Void, Never>?
    private var connectionToken = UUID()

    private func safeBase() throws -> URL {
        guard UIApplication.shared.applicationState == .active,
              !CameraSession.shared.active, !CameraControl.shared.busy,
              !CameraRemoteStudio.shared.intervalRunning,
              !CameraRemoteStudio.shared.liveActive,
              !CameraRemoteStudio.shared.isRecording,
              let base = localCameraURL(CameraSession.shared.address) else {
            throw CameraAPIError.unavailable("Pare o som, vídeo, Live View e intervalômetro. Revise o endereço local da câmera.")
        }
        return base
    }

    func prepare() async {
        guard !working else { return }
        working = true; prepared = nil; preparation = nil; accepted = 0
        defer { working = false }
        do {
            let base = try safeBase()
            let transport = CameraTransport(base: base); defer { transport.close() }
            let routes = CameraRemoteRoutes(announced: cameraCapabilities(try await transport.json("/ccapi"), base: base))
            guard let shutter = routes.still,
                  let tv = routes.endpoint("/shooting/settings/tv", method: .get),
                  let version = routes.versionOf(tv),
                  routes.endpoint("/shooting/settings/tv", method: .put, sameVersion: version) != nil,
                  let iso = routes.endpoint("/shooting/settings/iso", method: .get),
                  let dial = routes.endpoint("/shooting/settings/shootingmodedial", method: .get) else {
                throw CameraAPIError.unavailable("A câmera não anunciou o disparo e os ajustes necessários para HDR manual.")
            }
            let mode = try await transport.json(dial.path)
            guard (mode["value"] as? String)?.lowercased() == "m" else {
                throw CameraAPIError.unavailable("Para HDR manual selecione M no dial da câmera.")
            }
            let isoValue = try await transport.json(iso.path)
            guard let fixedISO = isoValue["value"] as? String, !fixedISO.lowercased().contains("auto"), !fixedISO.isEmpty else {
                throw CameraAPIError.unavailable("Selecione ISO fixo na Canon, não Auto ISO.")
            }
            if let aeb = routes.endpoint("/shooting/settings/aeb", method: .get) {
                let data = try await transport.json(aeb.path)
                if let value = data["value"] as? String {
                    guard ["off", "0", "0.0", "disable", "disabled", "none"].contains(value.lowercased()) else {
                        throw CameraAPIError.unavailable("Desligue o bracketing AEB nativo antes do HDR manual.")
                    }
                } else {
                    throw CameraAPIError.unavailable("Não foi possível confirmar se o AEB está desligado. Revise esse ajuste na R5.")
                }
            }
            let settings = try await transport.json(tv.path)
            guard let value = settings["value"] as? String,
                  let ability = settings["ability"] as? [String],
                  let plan = CameraHDRMath.plan(base: value, abilities: ability, stops: 1) else {
                throw CameraAPIError.unavailable("Não há três velocidades anunciadas pela câmera com diferença de ±1 EV.")
            }
            preparation = PreparedHDR(base: base, tvPath: tv.path, shutterPath: shutter.path, plan: plan)
            prepared = plan
            status = "Pronto: exposição escura, normal e clara (±1 EV). A R5 restaurará a velocidade original no final."
        } catch { status = "HDR indisponível: \(error.localizedDescription)" }
    }

    func start() {
        guard !working, let setup = preparation else { return }
        working = true; accepted = 0
        let token = UUID(); connectionToken = token
        task = Task { [weak self] in
            guard let self else { return }
            let client = CameraTransport(base: setup.base)
            var issue: String?
            do {
                _ = try safeBase()
                for (index, shutter) in setup.plan.steps.enumerated() {
                    try Task.checkCancellation()
                    guard token == connectionToken else { throw CancellationError() }
                    let before = try await client.json(setup.tvPath)
                    guard let current = before["value"] as? String,
                          let abilities = before["ability"] as? [String],
                          abilities.contains(shutter), !current.isEmpty else {
                        throw CameraAPIError.unavailable("Os valores de exposição mudaram na câmera.")
                    }
                    if current != shutter {
                        _ = try await client.json(setup.tvPath, method: "PUT", body: ["value": shutter])
                    }
                    let verified = try await client.json(setup.tvPath)
                    guard (verified["value"] as? String) == shutter else {
                        throw CameraAPIError.readback("Velocidade para HDR")
                    }
                    try Task.checkCancellation()
                    _ = try await client.json(setup.shutterPath, method: "POST", body: CameraRemotePayload.shutter(autofocus: false))
                    accepted = index + 1
                    status = "HDR: \(accepted) de 3 solicitações de disparo aceitas."
                    if index < 2 { try await Task.sleep(nanoseconds: 900_000_000) }
                }
            } catch {
                issue = error is CancellationError ? "Interrompido pelo usuário." : error.localizedDescription
            }
            status = "Restaurando velocidade original…"
            // Restoration is a separate uncancelled task, even if a capture
            // command was interrupted. No shutter command is retried.
            let recovered = await Task.detached(priority: .userInitiated) { () -> Bool in
                do {
                    let reading = try await client.json(setup.tvPath)
                    if (reading["value"] as? String) != setup.plan.original {
                        _ = try await client.json(setup.tvPath, method: "PUT", body: ["value": setup.plan.original])
                    }
                    let final = try await client.json(setup.tvPath)
                    return (final["value"] as? String) == setup.plan.original
                } catch { return false }
            }.value
            client.close()
            guard token == connectionToken else { return }
            working = false; task = nil; prepared = nil; preparation = nil
            if recovered {
                status = issue == nil ?
                    "Três disparos solicitados. Velocidade original restaurada e confirmada. Confira os 3 arquivos." :
                    "\(issue!) \(accepted) disparo(s) solicitados. Velocidade original restaurada."
            } else {
                status = "ATENÇÃO: não foi possível confirmar a restauração da velocidade! Confira a R5 fisicamente antes de continuar. \(issue ?? "")"
            }
        }
    }
    func stop() {
        task?.cancel()
        if working { status = "Interrompendo e tentando restaurar a velocidade original…" }
    }
}

struct CameraHDRView: View {
    @StateObject private var model = CameraHDRRunner()
    @State private var confirm = false
    var body: some View {
        Form {
            Section("Bracketing HDR · 3 fotografias") {
                Text("Usa o modo M, ISO fixo e três velocidades do obturador que a Canon anuncia como disponíveis. Mantém a abertura. Faz uma exposição escura (−1 EV), uma normal e uma clara (+1 EV).")
                    .font(.subheadline)
                Text("Coloque a câmera no tripé e mantenha o assunto imóvel. Não é indicado para aves em voo ou cenas com movimento.")
                    .font(.caption).foregroundStyle(.secondary)
                Button {
                    Task { await model.prepare() }
                } label: {
                    Label("Consultar e preparar HDR", systemImage: "camera.aperture")
                }.disabled(model.working)
            }
            if let plan = model.prepared {
                Section("Sequência proposta") {
                    LabeledContent("1 · Escura", value: plan.darker)
                    LabeledContent("2 · Normal", value: plan.normal)
                    LabeledContent("3 · Clara", value: plan.brighter)
                    Text("Velocidade original: " + plan.original).font(.caption).foregroundStyle(.secondary)
                    Button("Confirmar 3 disparos HDR") { confirm = true }
                        .buttonStyle(.borderedProminent).disabled(model.working)
                }
            }
            Section("Execução") {
                if model.working { ProgressView() }
                Text(model.status).font(.subheadline)
                LabeledContent("Comandos de disparo aceitos", value: "\(model.accepted) / 3")
                if model.working {
                    Button("Interromper e restaurar", role: .destructive) { model.stop() }
                }
                Text("Uma confirmação HTTP não garante que o obturador produziu um arquivo. Confira os arquivos no cartão. Se a restauração falhar, confira a velocidade fisicamente antes de fotografar.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.navigationTitle("HDR manual")
            .confirmationDialog("Executar 3 disparos e alterar temporariamente a velocidade?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Executar HDR") { model.start() }
                Button("Cancelar", role: .cancel) { }
            } message: {
                Text("A câmera deve estar em M, com ISO fixo e AEB desligado. A velocidade original será restaurada e verificada ao concluir.")
            }
            .onDisappear { model.stop() }
    }
}
