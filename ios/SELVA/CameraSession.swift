import Foundation
import SwiftUI
import UIKit
import AVFoundation
import BackgroundTasks
import CoreLocation

@MainActor final class CameraSession: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = CameraSession()
    static let defaultAddress = "192.168.1.2:8080"
    @Published var address = UserDefaults.standard.string(forKey: "cameraAddress") ?? "192.168.1.2:8080"
    @Published var volume = 0.85
    @Published var fps = 20
    @Published var mode = "Acompanhar rajada"
    @Published var minutes = 30
    @Published var background = true
    @Published var voice = false
    @Published var profile = "Aves em voo"
    @Published var active = false
    @Published var status = "Desconectado"
    @Published var backgroundStatus = "Não solicitado"
    @Published var audioStatus = "Pronto"
    @Published var photos = 0
    @Published var beeps = 0
    @Published var estimates = 0
    @Published var dropped = 0
    @Published var remaining: Int?
    @Published var tv = "—"
    @Published var iso = "—"
    @Published var av = "—"
    @Published var battery = "—"
    @Published var exposure = "—"
    @Published var lens = "—"
    @Published var free: Double?
    @Published var httpMs = 0
    @Published var gaps = 0
    @Published var lastPhoto: String?
    @Published var thumbnail: UIImage?
    @Published var note = ""
    @Published var gpsText = "Não registrado"
    @Published var elapsed = 0
    @Published var log: [String] = []
    private var records: [[String: Any]] = []
    private var worker: Task<Void, Never>?
    private var audio = BeepAudio()
    private var bgTask: BGContinuedProcessingTask?
    private var bgIdentifier: String?
    private var sessionID = UUID()
    private var startAt = 0.0
    private var duration = 1800
    private let location = CLLocationManager()
    private var position: CLLocation?
    private var alertTimes: [String: Double] = [:]
    private var wasIdleDisabled = false
    private var lastDrop = 0.0
    private var lastBase: URL?
    private var interruption: NSObjectProtocol?
    private var session: URLSession = {
        let c = URLSessionConfiguration.ephemeral; c.timeoutIntervalForRequest = 3; c.timeoutIntervalForResource = 5; c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()
    let profiles: [String: String] = ["Aves em voo":"1/1600–1/2500 s · Servo AF", "Aves pousadas":"1/640–1/1000 s", "Macro":"1/250 s ou mais rápido · f/5.6–f/11", "Paisagem":"ISO baixo · f/5.6–f/11", "Noturna":"Tripé · exposição manual", "Lentes manuais":"Ajuste à focal equivalente e movimento"]

    private override init() {
        super.init(); location.delegate = self
        interruption = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            let began = (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue
            Task { @MainActor in self?.audio.cancel(); self?.audioStatus = began ? "Áudio interrompido" : "Áudio disponível; próximo beep reativa" }
        }
    }
    private func stamp(_ message: String, details: [String: Any] = [:]) {
        let now = Date().timeIntervalSince1970
        log.append("\(Date().formatted(date: .omitted, time: .standard)) · \(message)")
        if log.count > 100 { log.removeFirst(log.count-100) }
        var entry = details; entry["event"] = message; entry["timestamp"] = now
        records.append(entry)
        if records.count > 20000 { records.removeFirst(records.count-20000) }
    }
    func preview() {
        do { audio.volume = Float(volume); try audio.prepare(); let t = ProcessInfo.processInfo.systemUptime; audio.schedule([t,t+0.26,t+0.52]); audioStatus = "Prévia agendada"; if !active { let id = sessionID; DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { if !self.active && self.sessionID == id { self.audio.stop() } } } }
        catch { audioStatus = error.localizedDescription }
    }
    func start() {
        guard !active else { return }
        guard !CameraControl.shared.busy else { status = "Aguarde a conclusão dos ajustes da câmera"; return }
        guard let base = localCameraURL(address) else { status = "Informe IP local e porta válidos"; return }
        CameraControl.shared.configure(base: base)
        CameraPhotoLibrary.shared.beginSession(base: base)
        lastBase = base; UserDefaults.standard.set(address, forKey: "cameraAddress")
        sessionID = UUID(); let id = sessionID
        photos = 0; beeps = 0; estimates = 0; dropped = 0; gaps = 0; elapsed = 0; remaining = nil; lastPhoto = nil; thumbnail = nil
        tv = "—"; iso = "—"; av = "—"; battery = "—"; exposure = "—"; lens = "—"; free = nil
        log = []; records = []; alertTimes = [:]; lastDrop = 0; startAt = ProcessInfo.processInfo.systemUptime; duration = minutes*60
        audio.cancel(); audio.volume = Float(volume)
        do { try audio.prepare(); audioStatus = "Áudio ativo" } catch { audioStatus = error.localizedDescription }
        active = true; status = "Conectando…"; wasIdleDisabled = UIApplication.shared.isIdleTimerDisabled; UIApplication.shared.isIdleTimerDisabled = true
        stamp("Início da sessão")
        backgroundStatus = "Desativado"
        if background { requestBackground(id: id) }
        worker = Task { await self.monitor(base: base, id: id) }
    }
    private func requestBackground(id: UUID) {
        let identifier = (Bundle.main.bundleIdentifier ?? "br.com.selva.pro") + ".field." + id.uuidString
        bgIdentifier = identifier
        let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
            guard let task = task as? BGContinuedProcessingTask else { task.setTaskCompleted(success: false); return }
            Task { @MainActor in
                guard self.active, self.sessionID == id else { task.setTaskCompleted(success: false); return }
                self.bgTask = task; task.progress.totalUnitCount = Int64(self.duration); task.progress.completedUnitCount = Int64(self.elapsed)
                task.expirationHandler = { Task { @MainActor in if self.sessionID == id { self.stop(reason: "Segundo plano interrompido pelo iOS", success: false) } } }
                self.backgroundStatus = "Sessão contínua concedida pelo iOS"
                self.stamp("Segundo plano concedido")
            }
        }
        guard registered else { bgIdentifier = nil; backgroundStatus = "Registro recusado; use tela ligada"; return }
        let request = BGContinuedProcessingTaskRequest(identifier: identifier, title: "Wildlife", subtitle: "Monitoramento fotográfico · \(minutes) min")
        request.strategy = .fail
        do { try BGTaskScheduler.shared.submit(request); backgroundStatus = "Solicitado ao iOS" }
        catch { bgIdentifier = nil; backgroundStatus = "Não concedido: \(error.localizedDescription)" }
    }
    func stop(reason: String = "Sessão encerrada", success: Bool = true) {
        guard active else { return }
        active = false; sessionID = UUID(); worker?.cancel(); worker = nil
        CameraPhotoLibrary.shared.pauseTransfers()
        audio.stop(); UIApplication.shared.isIdleTimerDisabled = wasIdleDisabled
        if let task = bgTask { task.expirationHandler = nil; task.setTaskCompleted(success: success); bgTask = nil }
        if let identifier = bgIdentifier { BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier); bgIdentifier = nil }
        backgroundStatus = "Encerrado"; status = reason; stamp(reason)
        _ = export()
    }
    private func json(_ base: URL, _ path: String) async throws -> [String: Any] {
        guard let url = URL(string: base.absoluteString + path) else { throw URLError(.badURL) }
        let (data, response) = try await session.data(from: url)
        guard let r = response as? HTTPURLResponse, (200...299).contains(r.statusCode) else { throw URLError(.badServerResponse) }
        if data.isEmpty { return [:] }
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw URLError(.cannotParseResponse) }
        return obj
    }
    private func monitor(base: URL, id: UUID) async {
        var counter = ShotSignal(), tracker = PhotoTracker(), cadence = Cadence()
        var baseline = true, lastPoll = 0.0, lastActivity = startAt, nextTelemetry = startAt, index = 0
        let paths = ["/devicestatus/battery", "/devicestatus/lens", "/shooting/settings/tv", "/shooting/settings/av", "/shooting/settings/iso", "/devicestatus/storage"]
        while active && sessionID == id && !Task.isCancelled {
            let now = ProcessInfo.processInfo.systemUptime
            elapsed = min(duration, Int(now-startAt)); bgTask?.progress.completedUnitCount = Int64(elapsed)
            if elapsed >= duration { stop(reason: "Tempo da sessão concluído"); return }
            do {
                let before = ProcessInfo.processInfo.systemUptime
                let data = try await json(base, "/ccapi/ver100/event/polling?continue=off")
                guard active, sessionID == id, !Task.isCancelled else { return }
                let t = ProcessInfo.processInfo.systemUptime
                httpMs = Int((t-before)*1000)
                if (lastPoll > 0 && t-lastPoll > 3) || t-before > 3 {
                    gaps += 1; counter.reset(); cadence.reset(); audio.cancel(); baseline = true; lastDrop = 0
                    stamp("Lacuna de monitoramento", details: ["seconds":max(t-lastPoll,t-before)])
                }
                lastPoll = t
                let d = counter.ingest(data); remaining = counter.remaining
                if !baseline && d > 0 {
                    CameraPhotoLibrary.shared.noteCaptureActivity(at: t)
                    estimates += d; var planned: [Double] = []
                    if mode == "Acompanhar rajada" { planned = cadence.plan(now: t, count: d, fps: fps); dropped += d-planned.count }
                    else if mode == "Três beeps no início" && t-lastDrop > 0.55 { planned = [t,t+0.26,t+0.52] }
                    else if mode == "Um beep por atualização" { planned = cadence.plan(now: t, count: 1, fps: fps) }
                    lastDrop = t; audio.volume = Float(volume); audio.schedule(planned); beeps += planned.count
                    stamp("Gatilho", details: ["delta":d,"beepsScheduled":planned.count,"httpMs":httpMs])
                }
                let fresh = tracker.ingest(data, baseline: baseline)
                for path in fresh {
                    photos += 1; lastPhoto = path
                    FieldJournal.shared.recordPhoto(path: path, receivedAt: Date())
                    var info: [String: Any] = ["path":path]
                    if let position, abs(position.timestamp.timeIntervalSinceNow) < 120 { info["gps"] = ["lat":position.coordinate.latitude,"lon":position.coordinate.longitude] }
                    stamp("Arquivo", details: info)
                }
                CameraPhotoLibrary.shared.receive(paths: data["addedcontents"] as? [String] ?? [], baseline: baseline)
                baseline = false; ingest(data); status = "Conectado · monitorando"
                if !data.isEmpty { lastActivity = t }
                if t-lastActivity > 1.0 && t >= nextTelemetry {
                    let path = paths[index % paths.count]; index += 1; nextTelemetry = t+3
                    if let extra = try? await json(base, "/ccapi/ver100"+path), active, sessionID == id { ingest(extra, path: path) }
                    if active, sessionID == id { checkAlerts() }
                }
                try await Task.sleep(nanoseconds: 30_000_000)
            } catch {
                guard active, sessionID == id, !Task.isCancelled else { return }
                if status != "Reconectando…" { stamp("Conexão interrompida", details: ["error":error.localizedDescription]); alert("connection", "Conexão com a câmera interrompida") }
                status = "Reconectando…"; baseline = true; counter.reset(); cadence.reset(); audio.cancel(); lastDrop = 0
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }
    private func value(_ object: Any?) -> String? {
        guard let v = (object as? [String: Any])?["value"] else { return nil }; let s = String(describing: v); return s.isEmpty ? nil : s
    }
    private func ingest(_ d: [String: Any], path: String = "") {
        if let v = value(path.hasSuffix("/tv") ? d : d["tv"]) ?? value(d["effective_value_tv"]) { tv = v }
        if let v = value(path.hasSuffix("/av") ? d : d["av"]) { av = v }
        if let v = value(path.hasSuffix("/iso") ? d : d["iso"]) { iso = v }
        if d["effective_value_exposure"] != nil { exposure = value(d["effective_value_exposure"]) ?? "—" }
        let storage = (d["storage"] as? [String: Any])?["storagelist"] as? [[String: Any]] ?? d["storagelist"] as? [[String: Any]] ?? []
        let sizes = storage.compactMap { ($0["spacesize"] as? NSNumber)?.doubleValue }; if !sizes.isEmpty { free = sizes.reduce(0,+) }
        let b = (d["batterylist"] as? [[String: Any]])?.first ?? d["battery"] as? [String: Any] ?? (path.hasSuffix("/battery") ? d : [:])
        if let n = (b["percent"] ?? b["percentage"]) as? NSNumber { battery = "\(n)%" }
        else if let v = b["level"] ?? b["value"] ?? b["remaining"] { battery = String(describing:v) }
        let l = d["lens"] as? [String: Any] ?? (path.hasSuffix("/lens") ? d : [:]); if let v = (l["name"] ?? l["lensname"] ?? l["value"]) as? String { lens = v }
    }
    private func alert(_ key: String, _ text: String) {
        let t = ProcessInfo.processInfo.systemUptime
        guard t-(alertTimes[key] ?? -10000) > 120 else { return }
        alertTimes[key] = t; stamp(text); if voice { audio.speak(text) }
    }
    private func checkAlerts() {
        if let free, free < 2e9 { alert("storage", "Cartão com menos de dois gigabytes livres") }
        if battery.hasSuffix("%"), let n = Double(battery.dropLast()), n <= 20 { alert("battery", "Bateria da câmera baixa") }
        if let remaining, remaining <= 50 { alert("remaining", "Capacidade estimada abaixo de cinquenta fotos") }
        let threshold = ["Aves em voo":1600,"Aves pousadas":640,"Macro":250][profile] ?? 0
        if tv.hasPrefix("1/"), let n = Int(tv.dropFirst(2)), n < threshold { alert("speed", "Velocidade abaixo da referência do perfil") }
    }
    func getGPS() {
        switch location.authorizationStatus {
        case .notDetermined: location.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse: location.requestLocation()
        default: gpsText = "Localização não autorizada"
        }
    }
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in if self.location.authorizationStatus == .authorizedWhenInUse || self.location.authorizationStatus == .authorizedAlways { self.location.requestLocation() } }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in if let p = locations.last { self.position = p; self.gpsText = String(format:"%.5f, %.5f",p.coordinate.latitude,p.coordinate.longitude); self.stamp("GPS registrado", details:["lat":p.coordinate.latitude,"lon":p.coordinate.longitude,"accuracy":p.horizontalAccuracy]) } }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) { Task { @MainActor in self.gpsText = error.localizedDescription } }
    func addNote() { let n = note.trimmingCharacters(in: .whitespacesAndNewlines); guard !n.isEmpty else { return }; stamp("Diário", details:["note":n,"gps":gpsText,"photo":lastPhoto ?? ""]); note = "" }
    func loadThumbnail() async {
        guard let lastPhoto, let base = lastBase, let url = URL(string:base.absoluteString+lastPhoto+"?kind=thumbnail") else { return }
        do { let (data, response) = try await session.data(from:url); guard let r = response as? HTTPURLResponse, (200...299).contains(r.statusCode), let img = UIImage(data:data) else { throw URLError(.cannotDecodeContentData) }; thumbnail = img }
        catch { stamp("Miniatura indisponível",details:["error":error.localizedDescription]) }
    }
    func export() -> URL? {
        let payload: [String: Any] = ["camera":address,"photos":photos,"estimatedDecreases":estimates,"scheduledBeeps":beeps,"dropped":dropped,"gaps":gaps,"elapsed":elapsed,"records":records]
        guard let data = try? JSONSerialization.data(withJSONObject:payload,options:[.prettyPrinted,.sortedKeys]) else { return nil }
        guard let dir = FileManager.default.urls(for:.documentDirectory,in:.userDomainMask).first else { return nil }
        let url = dir.appendingPathComponent("Wildlife-\(Int(Date().timeIntervalSince1970)).json")
        do { try data.write(to:url, options:.atomic); return url } catch { return nil }
    }
}
