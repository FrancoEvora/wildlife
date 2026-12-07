import SwiftUI

struct CameraRemoteView: View {
    @ObservedObject private var remote = CameraRemoteStudio.shared
    @ObservedObject private var session = CameraSession.shared
    @State private var autofocus = false
    @State private var driveSize = 1
    @State private var intervalCount = 12
    @State private var intervalSeconds = 5.0
    @State private var intervalAutofocus = false
    @State private var confirmMotion = false
    @State private var showAboutRemote = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        List {
            Section {
                Label(remote.connected ? "R5 conectada" : "Central remota desconectada",
                      systemImage: remote.connected ? "checkmark.circle.fill" : "wifi")
                    .font(.headline).foregroundStyle(remote.connected ? Color.green : Color.secondary)
                Text(remote.status).font(.subheadline)
                if session.active {
                    Label("Pause primeiro o monitor de obturador na aba Sessão. A central remota usa a mesma conexão Wi-Fi.",
                          systemImage: "pause.circle").font(.caption).foregroundStyle(.orange)
                }
                Button {
                    Task { await remote.connect(address: session.address) }
                } label: {
                    Label(remote.connected ? "Atualizar recursos da câmera" : "Conectar à Canon R5",
                          systemImage: "arrow.triangle.2.circlepath")
                        .frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent).disabled(remote.busy || session.active || remote.intervalRunning)
                Text("Endereço configurado: " + session.address).font(.caption.monospaced()).foregroundStyle(.secondary)
            }

            Section("Live View no iPhone") {
                RemoteLiveViewPanel(remote: remote)
                if !remote.previewHistogram.isEmpty {
                    RemoteHistogramView(buckets: remote.previewHistogram)
                    Text("Histograma aproximado da luminosidade da prévia JPEG, não do RAW nem dos dados internos do sensor.")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                HStack {
                    Button {
                        Task { if remote.liveActive { await remote.stopLiveView() } else { await remote.startLiveView() } }
                    } label: {
                        Label(remote.liveActive ? "Encerrar Live View" : "Abrir Live View",
                              systemImage: remote.liveActive ? "stop.circle" : "viewfinder").frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent).disabled(!remote.canLiveView || remote.busy || session.active || remote.intervalRunning)
                }
                if !remote.canLiveView {
                    Text("Disponível apenas quando a CCAPI anunciar início, imagem JPEG e parada segura na mesma versão.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if remote.liveActive {
                    Toggle(isOn: Binding(
                        get: { remote.motionArmed },
                        set: { newValue in if newValue { confirmMotion = true } else { remote.motionArmed = false } }
                    )) {
                        Label("Disparo por movimento da cena", systemImage: "figure.walk.motion")
                    }.disabled(remote.busy || !remote.canShoot)
                    if remote.motionArmed {
                        Text(String(format: "Movimento: %.0f%% · %d acionamentos", 100 * (remote.motionScore ?? 0), remote.motionShots))
                            .font(.caption.monospaced()).foregroundStyle(.secondary)
                    }
                    Text("Detecta mudança de imagem, não identifica aves. Pode disparar com folhas, nuvens e tremor; máximo de 20 ações e intervalo mínimo de 8 s. Desarma ao sair da tela.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if remote.canZoomPreview {
                    NavigationLink("Ampliar a visualização pela R5") {
                        CameraControlsView(address: session.address, profile: session.profile)
                    }
                }
            }

            Section("Fotografar e focar") {
                Toggle("Autofoco ao disparar", isOn: $autofocus)
                Button {
                    Task { _ = await remote.shoot(autofocus: autofocus) }
                } label: {
                    Label("FOTOGRAFAR AGORA", systemImage: "camera.shutter.button.fill")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8)
                }.buttonStyle(.borderedProminent).tint(.red)
                    .disabled(!remote.canShoot || remote.busy || session.active || remote.intervalRunning || remote.isRecording)
                Button {
                    Task { await remote.focusOnce() }
                } label: {
                    Label("Acionar AF uma vez", systemImage: "viewfinder.circle")
                        .frame(maxWidth: .infinity)
                }.buttonStyle(.bordered).disabled(!remote.canFocus || remote.busy || session.active || remote.intervalRunning)
                if remote.canDrive {
                    Picker("Passo de foco", selection: $driveSize) {
                        Text("Pequeno").tag(1)
                        Text("Médio").tag(2)
                        Text("Maior").tag(3)
                    }
                    HStack {
                        Button {
                            Task { await remote.driveFocus(direction: "near", magnitude: driveSize) }
                        } label: {
                            Label("Mais perto", systemImage: "arrow.left")
                                .frame(maxWidth: .infinity)
                        }.buttonStyle(.bordered)
                        Button {
                            Task { await remote.driveFocus(direction: "far", magnitude: driveSize) }
                        } label: {
                            Label("Mais longe", systemImage: "arrow.right")
                                .frame(maxWidth: .infinity)
                        }.buttonStyle(.bordered)
                    }.disabled(remote.busy || session.active || remote.intervalRunning)
                }
                Text("Disparos solicitados nesta conexão: \(remote.remoteShots). Resposta HTTP não garante foco adquirido nem confirma uma foto gravada no cartão.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Gravação de vídeo") {
                LabeledContent("Modo foto/vídeo", value: remote.movieState)
                if remote.canMovieMode {
                    HStack {
                        Button("Modo Foto") { Task { await remote.setMovieMode(false) } }
                        Spacer()
                        Button("Modo Vídeo") { Task { await remote.setMovieMode(true) } }
                    }.buttonStyle(.bordered).disabled(remote.busy || remote.isRecording || session.active || remote.intervalRunning)
                }
                Button {
                    Task { await remote.record(!remote.isRecording) }
                } label: {
                    Label(remote.isRecording ? "Solicitar parada do vídeo" : "Iniciar gravação",
                          systemImage: remote.isRecording ? "stop.fill" : "record.circle")
                        .frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent).tint(remote.isRecording ? .orange : .red)
                    .disabled(!remote.canRecord || remote.busy || session.active || remote.intervalRunning)
                Text(remote.recordingState).font(.caption).foregroundStyle(.secondary)
                if remote.canRecord && !remote.isRecording {
                    Button(role: .destructive) {
                        Task { await remote.record(false) }
                    } label: { Label("Solicitar PARADA do vídeo (se estado incerto)", systemImage: "stop.circle") }
                        .disabled(remote.busy || session.active || remote.intervalRunning)
                }
                LabeledContent("Temperatura/status", value: remote.temperature)
                Button("Consultar estado da câmera") { Task { await remote.refreshReadOnlyStatus() } }
                    .disabled(!remote.connected || remote.busy)
                Text("O controle REC confirma a resposta do comando; confira o indicador físico de gravação na R5.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Intervalômetro e timelapse") {
                Stepper("Número de fotos: \(intervalCount)", value: $intervalCount, in: 2...120)
                Stepper("Intervalo: \(Int(intervalSeconds)) segundos", value: $intervalSeconds, in: 2...3600, step: intervalSeconds < 30 ? 1 : 10)
                Toggle("Acionar AF em cada foto", isOn: $intervalAutofocus)
                let plan = IntervalCapturePlan(count: intervalCount, intervalSeconds: intervalSeconds, autofocus: intervalAutofocus)
                Text("Duração programada: " + String(format: "%.0f min", plan.scheduledDuration / 60))
                    .font(.caption).foregroundStyle(.secondary)
                if remote.intervalRunning {
                    ProgressView(value: Double(remote.intervalDone), total: Double(max(1, remote.intervalTarget)))
                    HStack {
                        Text("\(remote.intervalDone) de \(remote.intervalTarget) disparos solicitados")
                        Spacer()
                        Button("Parar", role: .destructive) { remote.stopAutomation() }
                    }.font(.caption)
                } else {
                    if !plan.isValid {
                        Text("A duração ultrapassa 8 horas. Reduza a quantidade ou o intervalo.")
                            .font(.caption).foregroundStyle(.orange)
                    }
                    Button {
                        remote.startInterval(plan: plan)
                    } label: {
                        Label("Iniciar captura programada", systemImage: "clock.arrow.circlepath")
                            .frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent).disabled(!plan.isValid || !remote.canShoot || remote.busy || remote.liveActive || remote.isRecording || session.active)
                }
                Text("Intervalômetro em primeiro plano, sem fila de disparos acumulados após atraso. A câmera mantém seu próprio tempo de exposição. Para longa exposição, amplie o intervalo.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Exposição, qualidade e HDR") {
                NavigationLink {
                    CameraControlsView(address: session.address, profile: session.profile)
                        .navigationTitle("Ajustes da R5")
                } label: {
                    Label("Ajustes avançados da Canon", systemImage: "slider.horizontal.3")
                }
                NavigationLink {
                    StillImageQualityView()
                } label: {
                    Label("Formato RAW e JPEG", systemImage: "photo.stack")
                }
                NavigationLink {
                    CameraLensPresetsView()
                } label: {
                    Label("Presets por lente", systemImage: "camera.filters")
                }
                NavigationLink {
                    CameraHDRView()
                } label: {
                    Label("Bracketing HDR de 3 exposições", systemImage: "square.3.layers.3d")
                }
                Text("Inclui Kelvin, fotometria, AEB, proporção, qualidade de vídeo, Picture Style, espaço de cor e outras opções anunciadas pela câmera. Ajustes requerem revisão e confirmação.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Diagnóstico CCAPI") {
                ForEach(Array(remote.discovered.enumerated()), id: \.offset) { _, item in
                    HStack {
                        Text(item.0)
                        Spacer()
                        Label(item.1 ? "Anunciado" : "Não anunciado",
                              systemImage: item.1 ? "checkmark.circle" : "minus.circle")
                            .foregroundStyle(item.1 ? Color.green : Color.secondary)
                            .font(.caption)
                    }
                }
                Text("Os comandos são consultados na R5. Se o endpoint não aparecer, a função fica indisponível. Não modifica C1/C2/C3 nem tenta controlar o zoom mecânico das teleobjetivas.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Controle remoto R5")
        .confirmationDialog("Armar disparo automático por movimento?", isPresented: $confirmMotion,
                            titleVisibility: .visible) {
            Button("Armar (máximo 20 disparos)") { remote.motionArmed = true }
            Button("Cancelar", role: .cancel) { remote.motionArmed = false }
        } message: {
            Text("Mudanças na cena podem acionar o obturador mesmo sem animais. Use com a câmera posicionada em segurança e confira se o disparo remoto está liberado.")
        }
        .onDisappear {
            remote.stopAutomation()
            Task { await remote.stopLiveView() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                remote.stopAutomation()
                Task { await remote.stopLiveView() }
            }
        }
    }
}

private struct RemoteLiveViewPanel: View {
    @ObservedObject var remote: CameraRemoteStudio
    var body: some View {
        ZStack {
            Rectangle().fill(Color(white: 0.07))
            if let image = remote.liveFrame {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "viewfinder").font(.system(size: 48)).foregroundStyle(.secondary)
                    Text("Prévia da câmera").font(.headline).foregroundStyle(.secondary)
                    Text("Conecte a R5 e toque em Abrir Live View.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            RemoteLiveGrid().allowsHitTesting(false)
        }.frame(maxWidth: .infinity).aspectRatio(3.0 / 2.0, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(alignment: .bottomTrailing) {
                if let date = remote.liveFrameDate, remote.liveActive {
                    Text(date.formatted(date: .omitted, time: .standard))
                        .font(.caption2.monospaced()).padding(5)
                        .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 5))
                        .padding(8)
                }
            }
            .accessibilityLabel("Prévia JPEG do Live View da Canon; grade de terços")
    }
}

private struct RemoteLiveGrid: View {
    var body: some View {
        GeometryReader { proxy in
            Path { path in
                for step in [CGFloat(1.0 / 3), CGFloat(2.0 / 3)] {
                    let x = proxy.size.width * step, y = proxy.size.height * step
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: proxy.size.height))
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: proxy.size.width, y: y))
                }
            }.stroke(Color.white.opacity(0.38), lineWidth: 0.7)
        }
    }
}

private struct RemoteHistogramView: View {
    let buckets: [Int]
    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(buckets.indices, id: \.self) { index in
                Rectangle().fill(Color.white.opacity(index > 12 ? 0.9 : 0.65))
                    .frame(maxWidth: .infinity)
                    .frame(height: CGFloat(buckets[index]) / CGFloat(max(1, buckets.max() ?? 1)) * 52 + 2)
            }
        }.frame(height: 56)
            .accessibilityLabel("Histograma de luminosidade aproximado do JPEG ao vivo.")
    }
}
