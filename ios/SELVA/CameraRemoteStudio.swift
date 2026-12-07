import Foundation
import SwiftUI
import UIKit
import Combine
import CoreGraphics

/// Independent remote operations. Never consumes CCAPI event/polling used by
/// the validated shutter-audio engine. Mutations are opt-in, capability-gated,
/// foreground-only, and never retried after an ambiguous camera response.
@MainActor final class CameraRemoteStudio: ObservableObject {
    static let shared = CameraRemoteStudio()
    @Published private(set) var connected = false
    @Published private(set) var busy = false
    @Published private(set) var status = "Conecte a R5 para consultar os recursos disponíveis."
    @Published private(set) var discovered: [(String, Bool)] = []
    @Published private(set) var liveActive = false
    @Published private(set) var liveFrame: UIImage?
    @Published private(set) var liveFrameDate: Date?
    @Published private(set) var motionScore: Double?
    @Published private(set) var previewHistogram: [Int] = []
    @Published var motionArmed = false {
        didSet {
            if !motionArmed { previousSample = nil; motionConsecutive = 0 }
            lastMotionShot = Date()
        }
    }
    @Published private(set) var motionShots = 0
    @Published private(set) var remoteShots = 0
    @Published private(set) var isRecording = false
    @Published private(set) var movieState = "Desconhecido · consulte a câmera"
    @Published private(set) var recordingState = "Não verificado"
    @Published private(set) var temperature = "Sem leitura"
    @Published private(set) var intervalRunning = false
    @Published private(set) var intervalDone = 0
    @Published private(set) var intervalTarget = 0

    private var client: CameraTransport?
    private var routes: CameraRemoteRoutes?
    private var connectionID = UUID()
    private var frameTask: Task<Void, Never>?
    private var intervalTask: Task<Void, Never>?
    private var activeLiveRoute: CameraRemoteEndpoint?
    private var previousSample: [UInt8]?
    private var motionConsecutive = 0
    private var lastMotionShot = Date()
    private var backgroundObserver: NSObjectProtocol?

    private init() {
        backgroundObserver = NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification,
            object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.stopAutomation(); await self?.stopLiveView() }
        }
    }

    var canShoot: Bool { routes?.still != nil && connected }
    var canFocus: Bool { routes?.af != nil && connected }
    var canDrive: Bool { routes?.driveFocus != nil && connected }
    var canRecord: Bool { routes?.record != nil && connected }
    var canMovieMode: Bool { routes?.movieMode != nil && connected }
    var canLiveView: Bool { routes?.canLiveView == true && connected }
    var canZoomPreview: Bool { routes?.lvZoom != nil && connected }

    private func requireReady() throws -> (CameraTransport, CameraRemoteRoutes, UUID) {
        guard connected, let client, let routes else { throw CameraAPIError.disconnected }
        guard UIApplication.shared.applicationState == .active else {
            throw CameraAPIError.unavailable("Abra o Wildlife em primeiro plano para controlar a câmera.")
        }
        guard !CameraSession.shared.active, !CameraControl.shared.busy else {
            throw CameraAPIError.unavailable("Pause o monitoramento sonoro e conclua os ajustes da câmera antes do controle remoto.")
        }
        return (client, routes, connectionID)
    }

    func connect(address: String) async {
        guard !busy, !intervalRunning else { return }
        guard !isRecording else {
            status = "Confirme a parada do vídeo antes de reconectar; a câmera pode continuar gravando."
            return
        }
        guard !CameraSession.shared.active else {
            status = "Pause a sessão sonora antes de conectar a central remota."; return
        }
        guard let base = localCameraURL(address) else {
            status = "Revise o endereço local da câmera na aba Sessão."; return
        }
        if liveActive { await stopLiveView() }
        client?.close()
        connected = false; discovered = []; routes = nil; busy = true
        liveFrame = nil; liveFrameDate = nil; isRecording = false
        movieState = "Desconhecido · consulte a câmera"
        recordingState = "Não verificado"
        let token = UUID(); connectionID = token
        let transport = CameraTransport(base: base); client = transport
        defer { if token == connectionID { busy = false } }
        do {
            let information = try await transport.json("/ccapi")
            var entries = cameraCapabilities(information, base: base)
            if entries.isEmpty, let fallback = try? await transport.json("/ccapi/ver100/topurlfordev") {
                entries = cameraCapabilities(fallback, base: base)
            }
            guard token == connectionID else { return }
            guard !entries.isEmpty else {
                status = "Conectei ao endereço, mas a câmera não anunciou comandos CCAPI. Verifique a ativação e o modo."; return
            }
            let available = CameraRemoteRoutes(announced: entries)
            routes = available; discovered = available.features
            connected = true
            status = "Conectado à CCAPI. Os controles dependem dos comandos anunciados no firmware."
            await refreshReadOnlyStatus()
        } catch {
            if token == connectionID { status = "Conexão falhou: " + error.localizedDescription; client?.close(); client = nil }
        }
    }

    func refreshReadOnlyStatus() async {
        guard let ready = try? requireReady() else { return }
        let (client, routes, token) = ready
        if let endpoint = routes.temperature {
            if let json = try? await client.json(endpoint.path), token == connectionID {
                let raw = (json["warning"] ?? json["status"] ?? json["temperature"] ?? json["value"])
                temperature = raw.map { String(String(describing: $0).prefix(120)) } ?? "Resposta sem valor legível"
            }
        }
        if let endpoint = routes.movieModeStatus, let json = try? await client.json(endpoint.path), token == connectionID {
            let value = (json["status"] as? String ?? "").lowercased()
            movieState = value == "on" ? "Vídeo" : (value == "off" ? "Foto" : "Estado não identificado")
        }
    }

    @discardableResult func shoot(autofocus: Bool) async -> Bool {
        guard !busy, !isRecording else {
            status = "Conclua o comando atual ou pare o vídeo antes de fotografar."; return false
        }
        do {
            let (transport, routes, token) = try requireReady()
            guard let path = routes.still else { throw CameraAPIError.unavailable("A câmera não anunciou disparo remoto.") }
            busy = true; defer { if token == connectionID { busy = false } }
            _ = try await transport.json(path.path, method: "POST", body: CameraRemotePayload.shutter(autofocus: autofocus))
            guard token == connectionID else { return false }
            remoteShots += 1
            status = "Disparo solicitado. Confirme o arquivo na câmera; resposta HTTP não prova exposição física."
            return true
        } catch {
            status = "Disparo não confirmado: \(error.localizedDescription). Não foi repetido automaticamente."
            return false
        }
    }

    func focusOnce() async {
        guard !busy else { return }
        do {
            let (transport, routes, token) = try requireReady()
            guard let path = routes.af else { throw CameraAPIError.unavailable("AF remoto indisponível neste firmware.") }
            busy = true; defer { if token == connectionID { busy = false } }
            // AF start always receives an explicit stop, including after an
            // ambiguous start failure; no held AF is left unattended.
            var startError: Error?
            do {
                _ = try await transport.json(path.path, method: "POST", body: CameraRemotePayload.af(start: true))
                try await Task.sleep(nanoseconds: 350_000_000)
            } catch { startError = error }
            var stopError: Error?
            do { _ = try await transport.json(path.path, method: "POST", body: CameraRemotePayload.af(start: false)) }
            catch { stopError = error }
            guard token == connectionID else { return }
            if let stopError { status = "AF: parada não confirmada. Interrompa o uso e verifique a câmera: \(stopError.localizedDescription)" }
            else if let startError { status = "AF não confirmado: \(startError.localizedDescription)" }
            else { status = "Comando AF enviado e liberado. Confira visualmente se o foco foi alcançado." }
        } catch { status = error.localizedDescription }
    }

    func driveFocus(direction: String, magnitude: Int) async {
        guard !busy, !isRecording else { return }
        do {
            let (transport, routes, token) = try requireReady()
            guard let path = routes.driveFocus,
                  let payload = CameraRemotePayload.focus(direction: direction, magnitude: magnitude)
            else { throw CameraAPIError.unavailable("Avanço de foco não anunciado pela R5.") }
            busy = true; defer { if token == connectionID { busy = false } }
            _ = try await transport.json(path.path, method: "POST", body: payload)
            guard token == connectionID else { return }
            status = "Passo de foco solicitado (\(direction), \(magnitude)). Verifique o resultado no Live View."
        } catch { status = "Foco não confirmado: \(error.localizedDescription)" }
    }

    func setMovieMode(_ enabled: Bool) async {
        guard !busy, !isRecording else { return }
        do {
            let (transport, routes, token) = try requireReady()
            guard let set = routes.movieMode, let read = routes.movieModeStatus else {
                throw CameraAPIError.unavailable("A R5 não anunciou comutação Foto/Vídeo. Use os controles físicos.")
            }
            busy = true; defer { if token == connectionID { busy = false } }
            _ = try await transport.json(set.path, method: "POST", body: CameraRemotePayload.movieMode(enabled: enabled))
            let check = try await transport.json(read.path)
            guard token == connectionID else { return }
            let expected = enabled ? "on" : "off"
            guard (check["status"] as? String)?.lowercased() == expected else { throw CameraAPIError.readback("Modo Foto/Vídeo") }
            movieState = enabled ? "Vídeo" : "Foto"
            status = "Modo confirmado pela câmera."
        } catch { status = error.localizedDescription }
    }

    func record(_ start: Bool) async {
        guard !busy else { return }
        do {
            let (transport, routes, token) = try requireReady()
            guard let endpoint = routes.record else { throw CameraAPIError.unavailable("Gravação de vídeo não anunciada.") }
            // An unverified start never becomes a confirmed recording state.
            busy = true; defer { if token == connectionID { busy = false } }
            _ = try await transport.json(endpoint.path, method: "POST", body: CameraRemotePayload.record(start: start))
            guard token == connectionID else { return }
            isRecording = start
            recordingState = start ? "Início aceito; confira o indicador REC na câmera" : "Parada aceita; confira a câmera"
            status = recordingState
        } catch {
            recordingState = "Estado de gravação não confirmado. Confira a câmera."
            status = "Vídeo: \(error.localizedDescription)"
        }
    }

    func startLiveView() async {
        guard !liveActive, !busy, !intervalRunning else { return }
        do {
            let (transport, routes, token) = try requireReady()
            guard routes.canLiveView, let start = routes.liveStart, let framePath = routes.liveFrame else {
                throw CameraAPIError.unavailable("Live View JPEG e parada segura não foram anunciados na mesma versão da CCAPI.")
            }
            busy = true
            do {
                do {
                    _ = try await transport.json(start.path, method: "POST", body: CameraRemotePayload.liveStart())
                } catch CameraAPIError.rejected(let code, _) where code == 400 {
                    _ = try await transport.json(start.path, method: "POST", body: ["cameradisplay": "on"])
                }
                guard token == connectionID else { busy = false; return }
                activeLiveRoute = start; liveActive = true
                let first = try await transport.jpeg(framePath.path)
                guard token == connectionID else { await stopLiveView(); return }
                guard let image = UIImage(data: first) else { throw CameraAPIError.invalidResponse }
                liveFrame = image; liveFrameDate = Date()
                updateHistogram(image)
                status = "Live View JPEG iniciado. O número de quadros depende da rede."
                busy = false
                frameTask?.cancel()
                frameTask = Task { [weak self] in await self?.pollLive(token: token, transport: transport, frame: framePath.path) }
            } catch {
                busy = false
                if liveActive { await stopLiveView() }
                throw error
            }
        } catch { status = "Live View indisponível: \(error.localizedDescription)" }
    }

    private func pollLive(token: UUID, transport: CameraTransport, frame: String) async {
        var failures = 0
        while !Task.isCancelled && liveActive && connectionID == token &&
                UIApplication.shared.applicationState == .active {
            do {
                if busy {
                    try await Task.sleep(nanoseconds: 220_000_000)
                    continue
                }
                let data = try await transport.jpeg(frame)
                guard !Task.isCancelled, liveActive, connectionID == token else { break }
                if let image = UIImage(data: data) {
                    liveFrame = image
                    liveFrameDate = Date()
                    updateHistogram(image)
                    failures = 0
                    if motionArmed { checkMotion(image) }
                }
                try await Task.sleep(nanoseconds: 350_000_000)
            } catch {
                if Task.isCancelled { break }
                failures += 1
                if failures >= 3 {
                    status = "Live View interrompido: \(error.localizedDescription)"
                    await stopLiveView()
                    break
                }
                try? await Task.sleep(nanoseconds: 550_000_000)
            }
        }
    }

    func stopLiveView() async {
        guard liveActive || activeLiveRoute != nil else { return }
        motionArmed = false
        frameTask?.cancel(); frameTask = nil
        liveActive = false; previousSample = nil; motionConsecutive = 0
        guard let transport = client, let routes else { activeLiveRoute = nil; return }
        // Stop is mandatory even after frame failure. If it fails, the UI reports
        // the uncertainty; it must never claim the camera was definitely stopped.
        let stop = routes.liveStop
        activeLiveRoute = nil
        do {
            guard let stop else { throw CameraAPIError.unavailable("Não há operação anunciada para parar o Live View.") }
            // An independent task must perform stop even if pollLive cancels itself.
            let command = Task.detached(priority: .userInitiated) {
                if stop.method == .delete {
                    _ = try await transport.json(stop.path, method: "DELETE")
                } else {
                    _ = try await transport.json(stop.path, method: "POST", body: CameraRemotePayload.liveStop)
                }
            }
            try await command.value
            status = "Live View encerrado na câmera."
        } catch { status = "Verifique a câmera: não consegui confirmar a parada do Live View. \(error.localizedDescription)" }
    }

    func startInterval(plan: IntervalCapturePlan) {
        guard !intervalRunning, !busy, !isRecording, !liveActive, plan.isValid,
              connected, canShoot, !CameraSession.shared.active,
              UIApplication.shared.applicationState == .active else {
            status = "Intervalômetro requer câmera conectada, Live View desligado e plano válido."; return
        }
        intervalDone = 0; intervalTarget = plan.count; intervalRunning = true
        let token = connectionID
        intervalTask = Task { [weak self] in
            guard let self else { return }
            let start = ProcessInfo.processInfo.systemUptime
            for index in 0..<plan.count {
                guard !Task.isCancelled, self.intervalRunning, self.connectionID == token,
                      UIApplication.shared.applicationState == .active else { break }
                let scheduled = start + Double(index) * plan.intervalSeconds
                let remaining = scheduled - ProcessInfo.processInfo.systemUptime
                if remaining > 0 {
                    do { try await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000)) }
                    catch { break }
                }
                if ProcessInfo.processInfo.systemUptime - scheduled > plan.intervalSeconds {
                    self.status = "A câmera/rede atrasou; sequência interrompida sem disparos acumulados."
                    break
                }
                guard !Task.isCancelled, self.intervalRunning, self.connectionID == token else { break }
                let accepted = await self.shoot(autofocus: plan.autofocus)
                if !accepted { break }
                self.intervalDone += 1
                self.status = "Intervalômetro: \(self.intervalDone) de \(plan.count) solicitações aceitas."
            }
            if self.connectionID == token {
                self.intervalRunning = false; self.intervalTask = nil
            }
        }
    }

    func stopAutomation() {
        intervalRunning = false; intervalTask?.cancel(); intervalTask = nil
        motionArmed = false
        if intervalTarget > 0 { status = "Sequência interrompida: \(intervalDone) / \(intervalTarget). Arquivos da câmera preservados." }
    }

    private func updateHistogram(_ frame: UIImage) {
        guard let samples = Self.sampleGray(frame) else { return }
        var buckets = [Int](repeating: 0, count: 16)
        for sample in samples { buckets[min(15, Int(sample) / 16)] += 1 }
        previewHistogram = buckets
    }

    private func checkMotion(_ frame: UIImage) {
        guard motionArmed, liveActive, !intervalRunning, !isRecording else { return }
        guard let samples = Self.sampleGray(frame) else { return }
        defer { previousSample = samples }
        guard let previousSample, let change = RemoteMotionMath.changedFraction(previousSample, samples) else { return }
        motionScore = change
        if change >= 0.12 { motionConsecutive += 1 } else { motionConsecutive = 0 }
        guard motionConsecutive >= 2,
              RemoteMotionMath.shouldTrigger(fraction: change, sensitivity: 0.12,
                                             elapsed: Date().timeIntervalSince(lastMotionShot)),
              motionShots < 20, !busy else { return }
        motionConsecutive = 0
        lastMotionShot = Date()
        Task { [weak self] in
            guard let self else { return }
            if await self.shoot(autofocus: false) { self.motionShots += 1 }
            if self.motionShots >= 20 {
                self.motionArmed = false
                self.status = "Limite de 20 acionamentos por movimento atingido. Reative manualmente."
            }
        }
    }

    /// 16x12 low-resolution grey sample; no face/animal recognition.
    private static func sampleGray(_ image: UIImage) -> [UInt8]? {
        guard let source = image.cgImage else { return nil }
        let width = 16, height = 12
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let success = pixels.withUnsafeMutableBytes { ptr -> Bool in
            guard let base = ptr.baseAddress, let color = CGColorSpace(name: CGColorSpace.sRGB),
                  let ctx = CGContext(data: base, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: color,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            ctx.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard success else { return nil }
        var gray = [UInt8](repeating: 0, count: width * height)
        for index in gray.indices {
            let offset = index * 4
            let red = Int(pixels[offset])
            let green = Int(pixels[offset + 1])
            let blue = Int(pixels[offset + 2])
            let weighted = red * 77 + green * 150 + blue * 29
            gray[index] = UInt8(weighted / 256)
        }
        return gray
    }
}
