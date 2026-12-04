import Foundation
import SwiftUI
import Combine
import AVFoundation
import SoundAnalysis
import ImageIO
import UniformTypeIdentifiers
import UIKit
import PhotosUI

enum FieldMediaError: LocalizedError {
    case invalidFile, tooLarge, cannotReadImage, unavailable, recordingFailed, canceled
    var errorDescription: String? {
        switch self {
        case .invalidFile: return "O anexo não está disponível ou seu nome é inválido."
        case .tooLarge: return "Escolha uma fotografia com até 40 MB."
        case .cannotReadImage: return "Não foi possível abrir esta fotografia. Escolha uma imagem JPEG, HEIF ou PNG."
        case .unavailable: return "Pause a sessão e aguarde a prévia do obturador antes de usar o áudio de campo."
        case .recordingFailed: return "Não foi possível concluir a gravação. Confira a permissão do microfone."
        case .canceled: return "Operação cancelada."
        }
    }
}

actor FieldMediaStore {
    static let shared = FieldMediaStore()
    static let maximumImageBytes = 40 * 1_024 * 1_024

    private static var mediaRoot: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Wildlife/FieldMedia", isDirectory: true)
    }
    private static var draftsRoot: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WildlifeFieldDrafts", isDirectory: true)
    }
    nonisolated static func fileURL(for attachment: FieldAttachment, draftID: UUID? = nil) -> URL? {
        guard attachment.hasSafeFilename else { return nil }
        let root = draftID.map { draftsRoot.appendingPathComponent($0.uuidString, isDirectory: true) } ?? mediaRoot
        return root.appendingPathComponent(attachment.relativeFilename, isDirectory: false)
    }
    private func draftDirectory(_ draftID: UUID) throws -> URL {
        let directory = Self.draftsRoot.appendingPathComponent(draftID.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
    func importImage(_ data: Data, draftID: UUID) throws -> FieldAttachment {
        guard data.count <= Self.maximumImageBytes else { throw FieldMediaError.tooLarge }
        guard !data.isEmpty,
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 2_048,
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary) else { throw FieldMediaError.cannotReadImage }
        _ = try draftDirectory(draftID)
        let attachment = FieldAttachment(kind: .image)
        guard let destinationURL = Self.fileURL(for: attachment, draftID: draftID),
              let destination = CGImageDestinationCreateWithURL(destinationURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw FieldMediaError.cannotReadImage
        }
        // A local, bounded JPEG copy. Source EXIF/GPS is not copied into the attachment.
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw FieldMediaError.cannotReadImage }
        return attachment
    }
    func recordingDestination(draftID: UUID) throws -> (FieldAttachment, URL) {
        _ = try draftDirectory(draftID)
        let attachment = FieldAttachment(kind: .audio)
        guard let url = Self.fileURL(for: attachment, draftID: draftID) else { throw FieldMediaError.invalidFile }
        return (attachment, url)
    }
    func prepare(_ attachments: [FieldAttachment], draftID: UUID) throws {
        try FileManager.default.createDirectory(at: Self.mediaRoot, withIntermediateDirectories: true)
        for attachment in attachments {
            guard let source = Self.fileURL(for: attachment, draftID: draftID),
                  let destination = Self.fileURL(for: attachment) else { throw FieldMediaError.invalidFile }
            if FileManager.default.fileExists(atPath: destination.path) { continue }
            let attributes = try FileManager.default.attributesOfItem(atPath: source.path)
            guard let size = attributes[.size] as? NSNumber, size.intValue > 0,
                  size.intValue <= Self.maximumImageBytes else { throw FieldMediaError.invalidFile }
            try FileManager.default.copyItem(at: source, to: destination)
        }
    }
    func removeDraftAttachment(_ attachment: FieldAttachment, draftID: UUID) {
        guard let url = Self.fileURL(for: attachment, draftID: draftID) else { return }
        try? FileManager.default.removeItem(at: url)
    }
    func removeDraft(_ draftID: UUID) {
        try? FileManager.default.removeItem(at: Self.draftsRoot.appendingPathComponent(draftID.uuidString, isDirectory: true))
    }
    func cleanOldDrafts() {
        let fm = FileManager.default
        guard let children = try? fm.contentsOfDirectory(at: Self.draftsRoot,
            includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey], options: [.skipsHiddenFiles]) else { return }
        let cutoff = Date().addingTimeInterval(-7 * 24 * 60 * 60)
        for child in children where UUID(uuidString: child.lastPathComponent) != nil {
            guard let values = try? child.resourceValues(forKeys: [.contentModificationDateKey, .isDirectoryKey]),
                  values.isDirectory == true, let date = values.contentModificationDate, date < cutoff else { continue }
            try? fm.removeItem(at: child)
        }
    }
}

/// Exclusive audio access for field recordings, playback and classification.
/// CameraSession checks this before starting a session or a shutter preview.
@MainActor final class FieldAudioAccess: ObservableObject {
    static let shared = FieldAudioAccess()
    @Published private(set) var isBusy = false
    private var owner: UUID?
    private var previous: (AVAudioSession.Category, AVAudioSession.Mode, AVAudioSession.CategoryOptions)?

    func acquire(_ id: UUID) -> Bool {
        guard !CameraSession.shared.active, !CameraSession.shared.isPreviewing,
              owner == nil || owner == id else { return false }
        owner = id; isBusy = true
        return true
    }
    func configure(_ id: UUID, recording: Bool) throws {
        guard owner == id else { throw FieldMediaError.unavailable }
        let session = AVAudioSession.sharedInstance()
        if previous == nil { previous = (session.category, session.mode, session.categoryOptions) }
        if recording { try session.setCategory(.record, mode: .measurement, options: []) }
        else { try session.setCategory(.playback, mode: .default, options: [.mixWithOthers]) }
        try session.setActive(true)
    }
    func release(_ id: UUID) {
        guard owner == id else { return }
        if let previous {
            let session = AVAudioSession.sharedInstance()
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            try? session.setCategory(previous.0, mode: previous.1, options: previous.2)
        }
        previous = nil; owner = nil; isBusy = false
    }
}

private final class FieldSoundObserver: NSObject, SNResultsObserving, @unchecked Sendable {
    private let lock = NSLock()
    private var highest: [String: FieldSoundLabel] = [:]
    private var failure: String?
    func request(_ request: SNRequest, didProduce result: SNResult) {
        guard let result = result as? SNClassificationResult else { return }
        lock.lock(); defer { lock.unlock() }
        for item in result.classifications.prefix(5) where item.confidence.isFinite && item.confidence >= 0.15 {
            if item.confidence > (highest[item.identifier]?.confidence ?? -1) {
                highest[item.identifier] = FieldSoundLabel(identifier: item.identifier, confidence: item.confidence,
                    offsetSeconds: max(0, CMTimeGetSeconds(result.timeRange.start)),
                    durationSeconds: max(0, CMTimeGetSeconds(result.timeRange.duration)))
            }
        }
    }
    func request(_ request: SNRequest, didFailWithError error: Error) {
        lock.lock(); failure = error.localizedDescription; lock.unlock()
    }
    func requestDidComplete(_ request: SNRequest) { }
    func snapshot() throws -> [FieldSoundLabel] {
        lock.lock(); defer { lock.unlock() }
        if let failure { throw NSError(domain: "Wildlife.SoundAnalysis", code: 1, userInfo: [NSLocalizedDescriptionKey: failure]) }
        return Array(highest.values.sorted { $0.confidence > $1.confidence }.prefix(5))
    }
}

private final class FieldSoundAnalysisJob: @unchecked Sendable {
    private let lock = NSLock()
    private var analyzer: SNAudioFileAnalyzer?
    private var canceled = false
    func cancel() {
        lock.lock(); canceled = true; let running = analyzer; lock.unlock()
        running?.cancelAnalysis()
    }
    func run(url: URL) async throws -> [FieldSoundLabel] {
        let file = try AVAudioFile(forReading: url)
        let seconds = Double(file.length) / file.processingFormat.sampleRate
        guard seconds.isFinite, seconds >= 0.5, seconds <= 121 else { throw FieldMediaError.invalidFile }
        let analyzer = try SNAudioFileAnalyzer(url: url)
        let observer = FieldSoundObserver()
        let request = try SNClassifySoundRequest(classifierIdentifier: .version1)
        request.overlapFactor = 0.5
        try analyzer.add(request, withObserver: observer)
        let wasCanceled = lock.withLock {
            self.analyzer = analyzer
            return canceled
        }
        guard !wasCanceled else { throw FieldMediaError.canceled }
        let finished: Bool = await withCheckedContinuation { continuation in
            analyzer.analyze { complete in continuation.resume(returning: complete) }
        }
        let wasCanceledAfter = lock.withLock {
            self.analyzer = nil
            return canceled
        }
        guard finished, !wasCanceledAfter else { throw FieldMediaError.canceled }
        return try observer.snapshot()
    }
}

@MainActor final class FieldMediaDraft: NSObject, ObservableObject, AVAudioRecorderDelegate {
    @Published private(set) var attachments: [FieldAttachment] = []
    @Published private(set) var isBusy = false
    @Published private(set) var isRecording = false
    @Published private(set) var elapsed = 0.0
    @Published private(set) var status = ""
    @Published private(set) var analyzingID: UUID?
    let draftID = UUID()
    private let audioOwner = UUID()
    private var recorder: AVAudioRecorder?
    private var recordingAttachment: FieldAttachment?
    private var clock: Task<Void, Never>?
    private var generation = UUID()
    private var canceled = false
    private var committed = false
    private var analysisJob: FieldSoundAnalysisJob?
    private var observers: [NSObjectProtocol] = []

    override init() {
        super.init()
        Task { await FieldMediaStore.shared.cleanOldDrafts() }
        observers.append(NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification,
            object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    if self?.isRecording == true { self?.stopRecording(reason: "Gravação encerrada ao sair do aplicativo.") }
                    self?.cancelAnalysis()
                }
            })
        observers.append(NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification,
            object: nil, queue: .main) { [weak self] notification in
                guard (notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue else { return }
                Task { @MainActor in self?.stopRecording(reason: "Gravação interrompida pelo iPhone.") }
            })
    }
    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    var canAdd: Bool { !canceled && !isBusy && !isRecording && attachments.count < 4 }
    func fileURL(for attachment: FieldAttachment) -> URL? { FieldMediaStore.fileURL(for: attachment, draftID: draftID) }

    func importPhoto(_ selection: PhotosPickerItem) async {
        guard canAdd else { return }
        isBusy = true; status = "Preparando foto…"
        let token = generation
        do {
            guard let data = try await selection.loadTransferable(type: Data.self) else { throw FieldMediaError.cannotReadImage }
            guard !canceled, generation == token else { return }
            let item = try await FieldMediaStore.shared.importImage(data, draftID: draftID)
            guard !canceled, generation == token else {
                await FieldMediaStore.shared.removeDraftAttachment(item, draftID: draftID); return
            }
            attachments.append(item); status = "Foto anexada como cópia JPEG."
        } catch { if !canceled { status = error.localizedDescription } }
        if generation == token { isBusy = false }
    }
    func setImportError(_ message: String) { if !canceled { status = message } }
    func remove(_ attachment: FieldAttachment) {
        guard !isBusy, !isRecording else { return }
        attachments.removeAll { $0.id == attachment.id }
        Task { await FieldMediaStore.shared.removeDraftAttachment(attachment, draftID: draftID) }
    }
    func startRecording() async {
        guard canAdd else { return }
        guard FieldAudioAccess.shared.acquire(audioOwner) else { status = FieldMediaError.unavailable.localizedDescription; return }
        isBusy = true; status = "Aguardando permissão do microfone…"
        let token = generation
        let granted = await AVAudioApplication.requestRecordPermission()
        guard !canceled, generation == token else { FieldAudioAccess.shared.release(audioOwner); return }
        guard granted else {
            status = "Microfone não autorizado. Você pode permitir o acesso nos Ajustes do iPhone."
            isBusy = false; FieldAudioAccess.shared.release(audioOwner); return
        }
        do {
            guard !CameraSession.shared.active, !CameraSession.shared.isPreviewing,
                  UIApplication.shared.applicationState == .active else { throw FieldMediaError.unavailable }
            let (attachment, url) = try await FieldMediaStore.shared.recordingDestination(draftID: draftID)
            guard !canceled, generation == token else { throw FieldMediaError.canceled }
            try FieldAudioAccess.shared.configure(audioOwner, recording: true)
            let value = try AVAudioRecorder(url: url, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 128_000,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
            ])
            value.delegate = self
            guard value.prepareToRecord(), value.record(forDuration: 120) else { throw FieldMediaError.recordingFailed }
            recorder = value; recordingAttachment = attachment; elapsed = 0
            isRecording = true; isBusy = false; status = "Gravando o ambiente…"
            clock = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 200_000_000)
                    guard !Task.isCancelled, let self, self.isRecording else { return }
                    self.elapsed = self.recorder?.currentTime ?? self.elapsed
                }
            }
        } catch {
            recorder = nil; recordingAttachment = nil; isBusy = false
            status = error.localizedDescription; FieldAudioAccess.shared.release(audioOwner)
        }
    }
    func stopRecording(reason: String = "Gravação anexada. Você pode ouvi-la e identificar os sons.") {
        guard let recorder, let item = recordingAttachment else { return }
        let measuredDuration = max(recorder.currentTime, elapsed)
        self.recorder = nil; recordingAttachment = nil
        recorder.delegate = nil; recorder.stop(); clock?.cancel(); clock = nil
        // Validate the finalized container as well as elapsed time. Automatic completion
        // may reset currentTime, and an encoder error can leave an empty M4A.
        let audioFile = try? AVAudioFile(forReading: recorder.url)
        let fileDuration = audioFile.map { Double($0.length) / $0.processingFormat.sampleRate } ?? 0
        let validFile = fileDuration.isFinite && fileDuration >= 0.5 && fileDuration <= 121
        let duration = validFile ? fileDuration : measuredDuration
        isRecording = false; elapsed = duration
        FieldAudioAccess.shared.release(audioOwner)
        if validFile, !canceled {
            var completed = item; completed.durationSeconds = min(120, duration)
            attachments.append(completed); status = reason
        } else {
            Task { await FieldMediaStore.shared.removeDraftAttachment(item, draftID: draftID) }
            if !canceled { status = "Não foi possível conservar este áudio. Grave pelo menos meio segundo e tente novamente." }
        }
    }
    nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        let url = recorder.url
        Task { @MainActor in
            guard self.recorder?.url == url else { return }
            if flag { self.stopRecording(reason: "Gravação de até dois minutos concluída.") }
            else { self.stopRecording(reason: "O iPhone interrompeu a gravação; confira o trecho salvo.") }
        }
    }
    nonisolated func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) {
        let url = recorder.url
        Task { @MainActor in
            guard self.recorder?.url == url else { return }
            self.stopRecording(reason: "Houve um erro de áudio; confira o trecho salvo.")
        }
    }
    func identify(_ attachment: FieldAttachment) async {
        guard !isBusy, !isRecording, !canceled, attachment.kind == .audio,
              let url = fileURL(for: attachment) else { return }
        guard FieldAudioAccess.shared.acquire(audioOwner) else { status = FieldMediaError.unavailable.localizedDescription; return }
        isBusy = true; analyzingID = attachment.id; status = "Identificando tipos de som no iPhone…"
        let token = generation
        let job = FieldSoundAnalysisJob(); analysisJob = job
        do {
            let labels = try await Task.detached(priority: .utility) { try await job.run(url: url) }.value
            guard generation == token, !canceled else { return }
            if let index = attachments.firstIndex(where: { $0.id == attachment.id }) { attachments[index].soundLabels = labels }
            status = labels.isEmpty ? "Nenhum tipo de som se destacou nesta gravação." : "Sugestões gerais salvas no anexo. Elas não confirmam a espécie."
        } catch { if generation == token, !canceled { status = error.localizedDescription } }
        if generation == token {
            isBusy = false; analyzingID = nil; analysisJob = nil
            FieldAudioAccess.shared.release(audioOwner)
        }
    }
    private func cancelAnalysis() {
        guard analysisJob != nil else { return }
        analysisJob?.cancel()
        // Retain the busy lease until the analyzer finishes cancellation.
    }
    func prepareForSave() async -> Bool {
        guard !isBusy, !isRecording, !canceled else { return false }
        isBusy = true
        defer { isBusy = false }
        do {
            try await FieldMediaStore.shared.prepare(attachments, draftID: draftID)
            return true
        } catch { status = "Não foi possível salvar os anexos: \(error.localizedDescription)"; return false }
    }
    func markCommitted() { committed = true }
    func cancelDraft() {
        guard !canceled else { return }
        canceled = true; generation = UUID()
        stopRecording(); analysisJob?.cancel(); analysisJob = nil
        clock?.cancel(); clock = nil
        FieldAudioAccess.shared.release(audioOwner)
        isBusy = false; analyzingID = nil
        // Prepared copies remain available to a journal save that may be retried later.
        // Only cache drafts are removed; committed attachments are never removed here.
        let id = draftID
        Task { await FieldMediaStore.shared.removeDraft(id) }
    }
}

@MainActor final class FieldAudioPlayback: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published private(set) var playingID: UUID?
    @Published private(set) var status = ""
    private var player: AVAudioPlayer?
    private let owner = UUID()
    private var observers: [NSObjectProtocol] = []
    override init() {
        super.init()
        for name in [UIApplication.didEnterBackgroundNotification, AVAudioSession.interruptionNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.stop() }
            })
        }
    }
    deinit { observers.forEach(NotificationCenter.default.removeObserver) }
    func toggle(_ attachment: FieldAttachment, url: URL) {
        if playingID == attachment.id { stop(); return }
        stop()
        guard attachment.kind == .audio, FieldAudioAccess.shared.acquire(owner) else {
            status = FieldMediaError.unavailable.localizedDescription; return
        }
        do {
            try FieldAudioAccess.shared.configure(owner, recording: false)
            let value = try AVAudioPlayer(contentsOf: url)
            value.delegate = self; value.prepareToPlay()
            guard value.play() else { throw FieldMediaError.invalidFile }
            player = value; playingID = attachment.id; status = ""
        } catch { stop(); status = error.localizedDescription }
    }
    func stop() {
        player?.delegate = nil; player?.stop(); player = nil
        playingID = nil; FieldAudioAccess.shared.release(owner)
    }
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let finishedID = ObjectIdentifier(player)
        Task { @MainActor in
            guard let current = self.player, ObjectIdentifier(current) == finishedID else { return }
            self.stop()
        }
    }
}
