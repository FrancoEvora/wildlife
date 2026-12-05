import SwiftUI
import UIKit
import AVFoundation
import Combine

struct IPhoneMeterReading: Sendable {
    var aperture: Double
    var seconds: Double
    var iso: Double
    var adjusting: Bool
    var timestamp: Date
    var ev100: Double? { LightMeterMath.ev100(aperture: aperture, seconds: seconds, iso: iso) }
}

/// All capture configuration and start/stop operations are confined to one queue.
/// There is no microphone input and this session does not configure AVAudioSession.
private final class IPhoneMeterCapture: @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "Wildlife.LightMeter.Capture", qos: .userInitiated)
    private var device: AVCaptureDevice?
    private var timer: DispatchSourceTimer?
    private var configured = false
    func start(reading: @escaping @Sendable (IPhoneMeterReading) -> Void,
               state: @escaping @Sendable (Bool, String) -> Void) {
        queue.async { [self] in
            do {
                if !configured {
                    session.beginConfiguration()
                    session.automaticallyConfiguresApplicationAudioSession = false
                    session.sessionPreset = .photo
                    guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
                        session.commitConfiguration(); state(false, "A câmera traseira não está disponível."); return
                    }
                    let input: AVCaptureDeviceInput
                    do { input = try AVCaptureDeviceInput(device: camera) }
                    catch { session.commitConfiguration(); throw error }
                    guard session.canAddInput(input) else { session.commitConfiguration(); state(false, "Não foi possível abrir a câmera."); return }
                    session.addInput(input)
                    session.commitConfiguration()
                    device = camera; configured = true
                }
                guard let device else { return }
                try device.lockForConfiguration()
                if device.isExposurePointOfInterestSupported { device.exposurePointOfInterest = CGPoint(x: 0.5, y: 0.5) }
                if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
                if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
                if device.minExposureTargetBias <= 0 && device.maxExposureTargetBias >= 0 { device.setExposureTargetBias(0, completionHandler: nil) }
                device.unlockForConfiguration()
                if !session.isRunning { session.startRunning() }
                guard session.isRunning else { state(false, "A câmera não iniciou. Feche outros aplicativos que estejam usando a câmera e tente novamente."); return }
                timer?.cancel()
                let source = DispatchSource.makeTimerSource(queue: queue)
                source.schedule(deadline: .now(), repeating: .milliseconds(250))
                source.setEventHandler { [weak self] in
                    guard let self, self.session.isRunning, let camera = self.device else { return }
                    let result = IPhoneMeterReading(aperture: Double(camera.lensAperture), seconds: CMTimeGetSeconds(camera.exposureDuration),
                                                   iso: Double(camera.iso), adjusting: camera.isAdjustingExposure, timestamp: Date())
                    if result.ev100 != nil { reading(result) }
                }
                timer = source; source.resume()
                state(true, "Medição refletida pelo enquadramento da câmera do iPhone.")
            } catch { state(false, "Não foi possível iniciar o fotômetro: \(error.localizedDescription)") }
        }
    }
    func stop() {
        queue.async { [self] in
            timer?.cancel(); timer = nil
            if session.isRunning { session.stopRunning() }
        }
    }
}

@MainActor final class IPhoneLightMeterModel: ObservableObject {
    @Published private(set) var reading: IPhoneMeterReading?
    @Published private(set) var running = false
    @Published private(set) var starting = false
    @Published private(set) var status = "Abra o fotômetro para medir a luz refletida da cena."
    private let capture = IPhoneMeterCapture()
    private var generation = UUID()
    var captureSession: AVCaptureSession { capture.session }
    func start() async {
        guard !running, !starting else { return }
        let token = UUID(); generation = token; starting = true
        let allowed: Bool
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: allowed = true
        case .notDetermined: allowed = await AVCaptureDevice.requestAccess(for: .video)
        default: allowed = false
        }
        guard token == generation else { return }
        guard allowed else { starting = false; status = "Permita o uso da câmera em Ajustes › Wildlife › Câmera."; return }
        capture.start(reading: { [weak self] value in
            Task { @MainActor in guard let self, self.generation == token else { return }; self.reading = value }
        }, state: { [weak self] running, message in
            Task { @MainActor in
                guard let self, self.generation == token else { return }
                self.starting = false; self.running = running; self.status = message
            }
        })
    }
    func stop() {
        generation = UUID(); capture.stop(); running = false; starting = false
        reading = nil; status = "Fotômetro parado."
    }
}

private struct MeterCameraPreview: UIViewRepresentable {
    var session: AVCaptureSession
    final class Preview: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
    func makeUIView(context: Context) -> Preview {
        let view = Preview(); view.previewLayer.session = session; view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }
    func updateUIView(_ uiView: Preview, context: Context) { uiView.previewLayer.session = session }
    static func dismantleUIView(_ uiView: Preview, coordinator: ()) { uiView.previewLayer.session = nil }
}

struct IPhoneLightMeterView: View {
    @StateObject private var model = IPhoneLightMeterModel()
    @AppStorage("wildlife.lightMeterCalibration") private var calibration = 0.0
    @State private var aperture = 5.6
    @State private var subject = PhotographySubject.flight
    @State private var selectedSuggestion: MeterExposureSuggestion?
    @State private var targetISO = 400.0
    @State private var frozen: IPhoneMeterReading?
    @Environment(\.scenePhase) private var scenePhase
    private var value: IPhoneMeterReading? { frozen ?? model.reading }
    private var ev: Double? { value.flatMap { LightMeterMath.ev100(aperture: $0.aperture, seconds: $0.seconds, iso: $0.iso, calibration: calibration) } }
    private var suggestedSeconds: Double {
        switch subject {
        case .flight: return 1.0 / 2000
        case .perched: return 1.0 / 800
        case .macro: return 1.0 / 250
        case .landscape: return 1.0 / 125
        case .night: return 1.0
        case .manual: return 1.0 / 800
        }
    }
    private var recommendation: MeterExposureSuggestion? {
        ev.flatMap { MeterExposureAdvisor.recommend(ev100: $0, aperture: aperture, seconds: suggestedSeconds) }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ZStack {
                    MeterCameraPreview(session: model.captureSession)
                    Image(systemName: "viewfinder").font(.system(size: 52, weight: .ultraLight)).foregroundStyle(.white.opacity(0.7))
                }.frame(height: 270).clipShape(RoundedRectangle(cornerRadius: 18))
                    .accessibilityLabel("Enquadramento usado para a medição refletida")
                HStack {
                    VStack(alignment: .leading) {
                        Text(ev.map { String(format: "%.1f EV₁₀₀", $0) } ?? "— EV₁₀₀").font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
                        Text(frozen != nil ? "Leitura congelada" : (model.reading?.adjusting == true ? "Exposição se ajustando…" : "Leitura do iPhone"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(frozen == nil ? "Congelar" : "Retomar") { frozen = frozen == nil ? model.reading : nil }
                        .buttonStyle(.bordered).disabled(model.reading == nil)
                }
                Text(model.status).font(.footnote).foregroundStyle(.secondary)
                if let value {
                    Text(String(format: "Sensor: f/%.1f · %@ · ISO %.0f", value.aperture, LightMeterMath.shutterLabel(value.seconds), value.iso))
                        .font(.caption.monospaced()).foregroundStyle(.secondary)
                    Text("Leitura de \(value.timestamp.formatted(date: .omitted, time: .standard)).").font(.caption).foregroundStyle(.secondary)
                }
                if !model.running {
                    Button { Task { await model.start() } } label: { Label(model.starting ? "Abrindo câmera…" : "Iniciar fotômetro", systemImage: "camera.metering.center.weighted") }
                        .buttonStyle(.borderedProminent).disabled(model.starting)
                }
                GroupBox("Sugestão de configuração para a Canon R5") {
                    VStack(alignment: .leading, spacing: 12) {
                        Picker("Assunto", selection: $subject) {
                            ForEach(PhotographySubject.allCases) { Text($0.rawValue).tag($0) }
                        }
                        Text("Escolha abaixo a abertura que sua lente realmente permite. A velocidade sugerida é uma referência do tipo de assunto.").font(.caption).foregroundStyle(.secondary)
                        if let proposal = recommendation {
                            Text(String(format: "%@ · f/%.1f · ISO %.0f", LightMeterMath.shutterLabel(proposal.seconds), proposal.aperture, proposal.iso))
                                .font(.title3.bold()).monospacedDigit()
                            Text(String(format: "ISO estimado: %.0f · arredondamento: %+.2f EV", proposal.requiredISO, proposal.differenceEV))
                                .font(.caption).foregroundStyle(.secondary)
                            if let warning = proposal.warning { Label(warning, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).font(.caption) }
                            Button {
                                selectedSuggestion = proposal
                            } label: {
                                Label("Revisar estes ajustes na R5", systemImage: "camera.aperture").frame(maxWidth: .infinity)
                            }.buttonStyle(.borderedProminent).disabled(CameraSession.shared.active || value?.adjusting == true)
                            Text("Os valores serão preparados apenas se a R5 permitir a escrita. Você confirma tudo antes de aplicar. A câmera pode estar em um modo que bloqueie velocidade, abertura ou ISO.")
                                .font(.caption).foregroundStyle(.secondary)
                        } else {
                            Text("Inicie o fotômetro para receber uma sugestão.").foregroundStyle(.secondary)
                        }
                    }
                }
                GroupBox("Exposição equivalente para a câmera") {
                    VStack(alignment: .leading, spacing: 12) {
                        Picker("Abertura", selection: $aperture) {
                            ForEach([1.4, 2, 2.8, 4, 5.6, 8, 11, 16, 22], id: \.self) { Text(String(format: "f/%.1f", $0)).tag($0) }
                        }
                        Picker("ISO", selection: $targetISO) {
                            ForEach([100.0, 200, 400, 800, 1600, 3200, 6400, 12800], id: \.self) { Text(String(format: "%.0f", $0)).tag($0) }
                        }
                        Text(ev.flatMap { LightMeterMath.seconds(ev100: $0, aperture: aperture, iso: targetISO) }.map(LightMeterMath.shutterLabel) ?? "Aguardando leitura")
                            .font(.title2.bold()).monospacedDigit()
                        Text("Valor calculado. Escolha a velocidade disponível mais próxima e confira o histograma da Canon. Nenhum ajuste é enviado automaticamente.")
                            .font(.caption).foregroundStyle(.secondary)
                    }.padding(.top, 6)
                }
                GroupBox("Calibração") {
                    VStack(alignment: .leading) {
                        HStack { Text("Correção"); Spacer(); Text(String(format: "%+.1f EV", calibration)).monospacedDigit() }
                        Slider(value: $calibration, in: -4...4, step: 0.1)
                        Button("Zerar correção") { calibration = 0 }
                        Text("Compare com a câmera medindo o mesmo cartão cinza sob luz estável. Ajuste a correção para igualar o EV₁₀₀ de referência. Uma correção positiva reduz a exposição sugerida.")
                            .font(.caption).foregroundStyle(.secondary)
                    }.padding(.top, 6)
                }
                Text("O fotômetro usa abertura, ISO e tempo de exposição automáticos do iPhone. É uma estimativa de luz refletida; não mede lux, CRI ou temperatura de cor. Enquadramento, luz piscante, limites de exposição e processamento do iPhone podem alterar a leitura. Preencha o enquadramento com a área de interesse e aguarde a exposição estabilizar.")
                    .font(.footnote).foregroundStyle(.secondary)
            }.padding()
        }.navigationTitle("Fotômetro do iPhone")
            .sheet(item: $selectedSuggestion) { suggestion in
                NavigationStack {
                    CameraControlsView(address: CameraSession.shared.address, profile: subject.rawValue, meterSuggestion: suggestion)
                        .navigationTitle("Revisar na R5")
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button("Concluir") { selectedSuggestion = nil }
                            }
                        }
                }
            }
            .onDisappear { model.stop(); frozen = nil }
            .onChange(of: scenePhase) { _, phase in if phase != .active { model.stop(); frozen = nil } }
    }
}
