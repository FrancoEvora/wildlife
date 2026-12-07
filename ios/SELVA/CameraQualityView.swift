import SwiftUI

private struct StillQualitySchema {
    let path: String
    let values: [String: String]
    let options: [String: [String]]
}

/// Structured still-image quality uses a full nested value object. Never
/// writes speculative tokens or discards unedited camera-provided leaves.
struct StillImageQualityView: View {
    @ObservedObject private var session = CameraSession.shared
    @ObservedObject private var remote = CameraRemoteStudio.shared
    @State private var schema: StillQualitySchema?
    @State private var edited: [String: String] = [:]
    @State private var status = "Consulte as opções RAW/JPEG anunciadas pela Canon."
    @State private var busy = false
    @State private var confirmSave = false

    var body: some View {
        Form {
            Section {
                Button { Task { await refresh() } } label: {
                    Label("Consultar formatos RAW / JPEG", systemImage: "arrow.clockwise")
                }.disabled(busy || session.active || remote.intervalRunning || remote.liveActive)
                Text(status).font(.subheadline).foregroundStyle(.secondary)
            }
            if let schema {
                Section("Qualidade informada pela câmera") {
                    ForEach(schema.options.keys.sorted(), id: \.self) { key in
                        Picker(key.uppercased(), selection: Binding<String>(
                            get: { edited[key] ?? schema.values[key] ?? "" },
                            set: { edited[key] = $0 }
                        )) {
                            ForEach(schema.options[key] ?? [], id: \.self) { Text($0).tag($0) }
                        }.disabled(busy)
                    }
                    Button("Revisar e salvar qualidade") { confirmSave = true }
                        .buttonStyle(.borderedProminent)
                        .disabled(busy || edited == schema.values)
                    Text("O aplicativo conserva todos os outros campos da qualidade atual e confirma o resultado após gravar.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section {
                Text("RAW/JPEG pode aparecer em uma estrutura dependente do firmware. Se a R5 não anunciar opções editáveis, o Wildlife não envia comandos de qualidade.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("RAW e JPEG")
        .confirmationDialog("Modificar a qualidade da câmera?", isPresented: $confirmSave, titleVisibility: .visible) {
            Button("Aplicar e verificar") { Task { await save() } }
        } message: {
            Text(edited.keys.sorted().map { "\($0): \(schema?.values[$0] ?? "—") → \(edited[$0] ?? "—")" }.joined(separator: "\n"))
        }
    }

    private func availability() throws -> URL {
        guard let base = localCameraURL(session.address), !session.active,
              !remote.intervalRunning, !remote.liveActive,
              UIApplication.shared.applicationState == .active else {
            throw CameraAPIError.unavailable("Pause o monitor e o Live View para revisar a qualidade da R5.")
        }
        return base
    }

    private func parse(_ payload: [String: Any], path: String) -> StillQualitySchema? {
        guard let rawValues = payload["value"] as? [String: Any],
              let rawOptions = payload["ability"] as? [String: Any] else { return nil }
        var values: [String: String] = [:], options: [String: [String]] = [:]
        for key in ["raw", "jpeg", "heif"] {
            guard let current = rawValues[key] as? String, current.count < 128,
                  let advertised = rawOptions[key] as? [String], !advertised.isEmpty,
                  advertised.count <= 128, advertised.allSatisfy({ !$0.isEmpty && $0.count <= 128 }),
                  Set(advertised).count == advertised.count, advertised.contains(current) else { continue }
            values[key] = current
            options[key] = advertised
        }
        guard !options.isEmpty else { return nil }
        return StillQualitySchema(path: path, values: values, options: options)
    }

    private func refresh() async {
        guard !busy else { return }
        busy = true; defer { busy = false }
        do {
            let base = try availability()
            let transport = CameraTransport(base: base); defer { transport.close() }
            let caps = cameraCapabilities(try await transport.json("/ccapi"), base: base)
            let routes = CameraRemoteRoutes(announced: caps)
            guard let get = routes.endpoint("/shooting/settings/stillimagequality", method: .get),
                  let v = routes.versionOf(get),
                  routes.endpoint("/shooting/settings/stillimagequality", method: .put, sameVersion: v) != nil else {
                throw CameraAPIError.unavailable("RAW/JPEG não está disponível para escrita no modo atual.")
            }
            let payload = try await transport.json(get.path)
            guard let parsed = parse(payload, path: get.path) else {
                throw CameraAPIError.unavailable("A R5 anunciou um formato estruturado diferente; alteração desabilitada por segurança.")
            }
            schema = parsed; edited = parsed.values
            status = "Formatos consultados. Selecione somente opções oferecidas pela câmera."
        } catch {
            status = error.localizedDescription
            schema = nil
        }
    }

    private func save() async {
        guard !busy, let schema, edited != schema.values else { return }
        busy = true; defer { busy = false }
        do {
            let base = try availability()
            let transport = CameraTransport(base: base); defer { transport.close() }
            let caps = cameraCapabilities(try await transport.json("/ccapi"), base: base)
            let routes = CameraRemoteRoutes(announced: caps)
            guard let get = routes.endpoint("/shooting/settings/stillimagequality", method: .get),
                  let v = routes.versionOf(get),
                  routes.endpoint("/shooting/settings/stillimagequality", method: .put, sameVersion: v) != nil,
                  get.path == schema.path else {
                throw CameraAPIError.unavailable("As capacidades mudaram. Consulte a câmera novamente.")
            }
            let latest = try await transport.json(get.path)
            guard let latestSchema = parse(latest, path: get.path),
                  let full = latest["value"] as? [String: Any] else {
                throw CameraAPIError.invalidResponse
            }
            var payload = full
            for key in latestSchema.options.keys {
                guard let desired = edited[key], latestSchema.options[key]?.contains(desired) == true,
                      latestSchema.values[key] == schema.values[key] else {
                    throw CameraAPIError.unavailable("A qualidade mudou na câmera. Consulte novamente.")
                }
                payload[key] = desired
            }
            _ = try await transport.json(get.path, method: "PUT", body: ["value": payload])
            let verified = try await transport.json(get.path)
            guard let after = verified["value"] as? [String: Any],
                  latestSchema.options.keys.allSatisfy({ (after[$0] as? String) == edited[$0] }) else {
                throw CameraAPIError.readback("Qualidade RAW/JPEG")
            }
            if let parsed = parse(verified, path: get.path) {
                self.schema = parsed; self.edited = parsed.values
            }
            status = "Qualidade alterada e confirmada pela R5."
        } catch { status = "Ajuste não confirmado: " + error.localizedDescription }
    }
}
