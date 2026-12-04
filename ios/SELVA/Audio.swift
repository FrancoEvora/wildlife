import AVFoundation
import Foundation
import Combine

enum ShutterSound: String, CaseIterable, Identifiable {
    case classicBeep, softBeep, mechanical
    var id: String { rawValue }
    var title: String {
        switch self {
        case .classicBeep: return "Beep original"
        case .softBeep: return "Beep grave"
        case .mechanical: return "Obturador mecânico"
        }
    }
    var detail: String {
        switch self {
        case .classicBeep: return "1500 Hz · 24 ms · som da versão já validada"
        case .softBeep: return "900 Hz · 20 ms · mais grave e curto"
        case .mechanical: return "Gravação real de uma Canon 5D, repetida na cadência estimada"
        }
    }
    var icon: String { self == .mechanical ? "camera.aperture" : "waveform" }
}

@MainActor final class SoundPreferences: ObservableObject {
    static let shared = SoundPreferences()
    @Published var selected: ShutterSound {
        didSet { UserDefaults.standard.set(selected.rawValue, forKey: "wildlife.sound") }
    }
    private init() {
        selected = ShutterSound(rawValue: UserDefaults.standard.string(forKey: "wildlife.sound") ?? "") ?? .classicBeep
    }
}

@MainActor final class BeepAudio {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    // Four voices fit the complete 164 ms recording at the existing 20 events/s maximum.
    // A reused voice is stopped first, preventing accumulation of delayed samples.
    private let mechanicalPlayers = (0..<4).map { _ in AVAudioPlayerNode() }
    private let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!
    private var connected = false
    private var generation = 0
    private var nextMechanicalVoice = 0
    private var renderingSound: ShutterSound?
    private var cachedBuffers: [ShutterSound: AVAudioPCMBuffer] = [:]
    private let speech = AVSpeechSynthesizer()
    var volume: Float = 0.85 { didSet { updateVolumes() } }

    private func updateVolumes() {
        player.volume = min(1, max(0, volume))
        for voice in mechanicalPlayers { voice.volume = min(1, max(0, volume)) * 0.30 }
    }

    func prepare() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try session.setActive(true)
        if !connected {
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            for voice in mechanicalPlayers {
                engine.attach(voice)
                engine.connect(voice, to: engine.mainMixerNode, format: format)
            }
            connected = true
        }
        _ = try buffer(for: SoundPreferences.shared.selected)
        if !engine.isRunning { try engine.start() }
        updateVolumes()
        if !player.isPlaying { player.play() }
    }

    private func buffer(for sound: ShutterSound) throws -> AVAudioPCMBuffer {
        if let cached = cachedBuffers[sound] { return cached }
        let result: AVAudioPCMBuffer
        if sound == .mechanical {
            guard let url = Bundle.main.url(forResource: "mechanical-shutter", withExtension: "wav", subdirectory: "Sounds")
                ?? Bundle.main.url(forResource: "mechanical-shutter", withExtension: "wav") else {
                throw AudioSampleError.missing
            }
            let file = try AVAudioFile(forReading: url)
            guard file.processingFormat.sampleRate == 48000,
                  file.processingFormat.channelCount == 1,
                  file.length > 0, file.length <= 9600,
                  let sample = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)) else {
                throw AudioSampleError.invalid
            }
            try file.read(into: sample)
            result = sample
        } else {
            let hz = sound == .classicBeep ? 1500.0 : 900.0
            let duration = sound == .classicBeep ? 0.024 : 0.020
            let n = Int(48000 * duration)
            guard let sample = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)),
                  let values = sample.floatChannelData?[0] else { throw AudioSampleError.invalid }
            sample.frameLength = AVAudioFrameCount(n)
            for i in 0..<n {
                let t = Double(i) / 48000
                let attack = min(1, Double(i) / 96)
                let release = min(1, Double(n - 1 - i) / 144)
                values[i] = Float(0.65 * attack * release * sin(2 * .pi * hz * t))
            }
            result = sample
        }
        cachedBuffers[sound] = result
        return result
    }

    func schedule(_ times: [Double]) {
        let selected = SoundPreferences.shared.selected
        if renderingSound != selected { cancel(); renderingSound = selected }
        let token = generation
        for at in times {
            let delay = max(0, at - ProcessInfo.processInfo.systemUptime)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.generation == token,
                      SoundPreferences.shared.selected == selected,
                      ProcessInfo.processInfo.systemUptime - at < 0.15 else { return }
                do {
                    try self.prepareIfNeeded()
                    let sample = try self.buffer(for: selected)
                    if selected == .mechanical {
                        let voice = self.mechanicalPlayers[self.nextMechanicalVoice]
                        self.nextMechanicalVoice = (self.nextMechanicalVoice + 1) % self.mechanicalPlayers.count
                        voice.stop()
                        voice.scheduleBuffer(sample, completionHandler: nil)
                        voice.play()
                    } else {
                        self.player.scheduleBuffer(sample, completionHandler: nil)
                    }
                } catch { print("Áudio: \(error.localizedDescription)") }
            }
        }
    }

    private func prepareIfNeeded() throws {
        if !engine.isRunning || !player.isPlaying { try prepare() }
    }
    func cancel() {
        generation += 1
        player.stop()
        for voice in mechanicalPlayers { voice.stop() }
        nextMechanicalVoice = 0
        if engine.isRunning { player.play() }
    }
    func speak(_ message: String) {
        let utterance = AVSpeechUtterance(string: message)
        utterance.voice = AVSpeechSynthesisVoice(language: "pt-BR")
        utterance.volume = volume
        speech.speak(utterance)
    }
    func stop() {
        cancel()
        speech.stopSpeaking(at: .immediate)
        player.stop()
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

private enum AudioSampleError: LocalizedError {
    case missing, invalid
    var errorDescription: String? {
        switch self {
        case .missing: return "A gravação do obturador não foi incluída neste pacote do aplicativo."
        case .invalid: return "Não foi possível preparar a amostra de áudio."
        }
    }
}
