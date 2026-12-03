import AVFoundation
import Foundation

@MainActor final class BeepAudio {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!
    private var connected = false
    private var generation = 0
    private let speech = AVSpeechSynthesizer()
    var volume: Float = 0.85 { didSet { player.volume = volume } }

    func prepare() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try session.setActive(true)
        if !connected {
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            connected = true
        }
        if !engine.isRunning { try engine.start() }
        player.volume = volume
        if !player.isPlaying { player.play() }
    }
    private func buffer() -> AVAudioPCMBuffer? {
        let n = Int(48000 * 0.024)
        guard let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)), let samples = b.floatChannelData?[0] else { return nil }
        b.frameLength = AVAudioFrameCount(n)
        for i in 0..<n {
            let t = Double(i) / 48000
            let attack = min(1, Double(i)/96), release = min(1, Double(n-1-i)/144)
            samples[i] = Float(0.65 * attack * release * sin(2 * .pi * 1500 * t))
        }
        return b
    }
    func schedule(_ times: [Double]) {
        let token = generation
        for at in times {
            let delay = max(0, at - ProcessInfo.processInfo.systemUptime)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.generation == token, ProcessInfo.processInfo.systemUptime-at < 0.15 else { return }
                do { try self.prepareIfNeeded(); if let b = self.buffer() { self.player.scheduleBuffer(b, completionHandler: nil) } }
                catch { print("Áudio: \(error)") }
            }
        }
    }
    private func prepareIfNeeded() throws { if !engine.isRunning || !player.isPlaying { try prepare() } }
    func cancel() { generation += 1; player.stop(); if engine.isRunning { player.play() } }
    func speak(_ message: String) {
        let u = AVSpeechUtterance(string: message); u.voice = AVSpeechSynthesisVoice(language: "pt-BR"); u.volume = volume
        speech.speak(u)
    }
    func stop() { cancel(); speech.stopSpeaking(at: .immediate); player.stop(); engine.stop(); try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
}
