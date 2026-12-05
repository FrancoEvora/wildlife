import SwiftUI
import AVFoundation

private struct SoundArchiveEntry: Identifiable {
    let id: String
    let title: String
    let date: Date
    let attachment: FieldAttachment
    let note: String
}

struct SoundArchiveView: View {
    @ObservedObject private var journal = FieldJournal.shared
    @ObservedObject private var species = TaxonomyLookup.shared
    @State private var entries: [SoundArchiveEntry] = []
    @State private var query = ""
    @State private var loading = false
    @StateObject private var playback = FieldAudioPlayback()
    private var filtered: [SoundArchiveEntry] {
        entries.filter { query.isEmpty || ($0.title + " " + $0.note).localizedStandardContains(query) }
    }
    var body: some View {
        List {
            Section {
                Text("Gravações vinculadas às suas trilhas e observações. O espectrograma mostra frequência e intensidade relativa ao longo da gravação.").font(.subheadline).foregroundStyle(.secondary)
                if loading { ProgressView("Consultando registros…") }
                if !playback.status.isEmpty { Text(playback.status).font(.caption).foregroundStyle(.orange) }
            }
            Section("\(filtered.count) gravações") {
                if filtered.isEmpty && !loading { Text("Anexe um som a uma ocorrência de campo ou a uma observação no caderno de espécies.").foregroundStyle(.secondary) }
                ForEach(filtered.prefix(500)) { entry in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(entry.title).font(.headline)
                        Text(entry.date.formatted(date: .abbreviated, time: .shortened) + " · " + entry.attachment.durationText).font(.caption).foregroundStyle(.secondary)
                        if !entry.note.isEmpty { Text(entry.note).font(.caption).lineLimit(2) }
                        if let url = FieldMediaStore.fileURL(for: entry.attachment) {
                            NavigationLink { AudioSpectrumView(url: url, title: entry.title) } label: { Label("Espectrograma e frequência", systemImage: "waveform.path") }
                            HStack {
                                Button { playback.toggle(entry.attachment, url: url) } label: {
                                    Label(playback.playingID == entry.attachment.id ? "Parar" : "Ouvir", systemImage: playback.playingID == entry.attachment.id ? "stop.fill" : "play.fill")
                                }.buttonStyle(.borderless)
                                Spacer()
                                ShareLink(item: url) { Label("Compartilhar", systemImage: "square.and.arrow.up") }
                            }.font(.caption)
                        }
                        if let labels = entry.attachment.soundLabels, !labels.isEmpty { Text(labels.map(\.title).joined(separator: " · ")).font(.caption).foregroundStyle(.secondary) }
                    }.padding(.vertical, 5)
                }
                if filtered.count > 500 { Text("Mostrando 500 gravações. Refine a busca para encontrar as demais.").font(.caption) }
            }
            Section("Pesquisa de espécie") {
                Text("A classificação de sons distingue categorias, como aves e insetos. Para uma hipótese de espécie pelo canto, abra o BirdNET e importe uma gravação compartilhada em Arquivos; registre o resultado no caderno após revisão.").font(.caption).foregroundStyle(.secondary)
                Link("Abrir BirdNET", destination: URL(string: "https://birdnet.cornell.edu/demo/")!)
                NavigationLink("Caderno de espécies") { SpeciesNotebookView() }
            }
        }.navigationTitle("Biblioteca de sons")
            .searchable(text: $query, prompt: "Trilha, espécie ou anotação")
            .task { await reload() }
            .refreshable { await reload() }
            .onChange(of: species.ready) { _, ready in if ready { Task { await reload() } } }
            .onChange(of: journal.isReady) { _, ready in if ready { Task { await reload() } } }
            .onDisappear { playback.stop() }
    }
    private func reload() async {
        guard !loading else { return }; loading = true
        defer { loading = false }
        let sessions = await journal.sessionsSnapshot()
        var result: [SoundArchiveEntry] = []
        var seen = Set<UUID>()
        for session in sessions {
            for event in session.events {
                for clip in event.attachments ?? [] where clip.kind == .audio && seen.insert(clip.id).inserted {
                    result.append(SoundArchiveEntry(id: clip.id.uuidString, title: (event.speciesName?.isEmpty == false ? event.speciesName! : session.name), date: event.timestamp, attachment: clip, note: event.note))
                }
            }
        }
        for item in species.identifications {
            for clip in item.attachments ?? [] where clip.kind == .audio && seen.insert(clip.id).inserted {
                result.append(SoundArchiveEntry(id: clip.id.uuidString, title: item.title, date: item.observationDate, attachment: clip, note: item.note))
            }
        }
        guard !Task.isCancelled else { return }
        entries = result.sorted { $0.date > $1.date }
    }
}

private struct AudioSpectrogram: Sendable {
    let columns: [[Double]]
    let duration: Double
    let maximumHz: Double
    let peaks: [Double]
    let sampleRate: Double
    let sampledRMS: Double
}

private enum SpectrumError: LocalizedError {
    case unsupported
    var errorDescription: String? { "Não foi possível analisar este áudio. Use uma gravação de campo válida de até dois minutos." }
}

private enum AudioSpectrumWorker {
    static func analyze(_ url: URL) throws -> AudioSpectrogram {
        guard url.isFileURL,
              let size = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
              size.isRegularFile == true, let bytes = size.fileSize, bytes > 0, bytes <= 40 * 1024 * 1024 else { throw SpectrumError.unsupported }
        let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        let rate = file.processingFormat.sampleRate
        let channelCount = Int(file.processingFormat.channelCount)
        let duration = Double(file.length) / rate
        guard rate.isFinite, rate >= 8000, rate <= 192000, channelCount > 0, channelCount <= 8,
              duration.isFinite, duration >= 0.05, duration <= 121 else { throw SpectrumError.unsupported }
        let fftSize = 2048, rowCount = 160
        let windows = min(240, max(2, Int((duration * 15).rounded())))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(fftSize)) else { throw SpectrumError.unsupported }
        let maximumHz = min(12000, rate / 2)
        let binHz = rate / Double(fftSize)
        var columns: [[Double]] = [], peaks: [Double] = [], rms: [Double] = []
        for i in 0..<windows {
            try Task.checkCancellation()
            // Bounded preview: evenly distributed windows, preserving time order.
            file.framePosition = AVAudioFramePosition(Double(max(0, file.length - Int64(fftSize))) * Double(i) / Double(max(1, windows - 1)))
            try file.read(into: buffer, frameCount: AVAudioFrameCount(fftSize))
            guard let channels = buffer.floatChannelData else { throw SpectrumError.unsupported }
            let count = Int(buffer.frameLength)
            var mono = [Double](repeating: 0, count: fftSize)
            for index in 0..<count {
                var value = 0.0
                for channel in 0..<channelCount { value += Double(channels[channel][index]) }
                mono[index] = value / Double(channelCount)
            }
            guard let frame = WildlifeSpectrum.frame(mono, sampleRate: rate) else { throw SpectrumError.unsupported }
            var column = [Double](repeating: -120, count: rowCount)
            for row in 0..<rowCount {
                let low = min(frame.decibels.count - 1, Int(Double(row) * maximumHz / Double(rowCount) / binHz))
                let high = min(frame.decibels.count - 1, max(low, Int(Double(row + 1) * maximumHz / Double(rowCount) / binHz)))
                column[row] = frame.decibels[low...high].max() ?? -120
            }
            columns.append(column); rms.append(frame.rmsDBFS)
            if let peak = frame.peakFrequency { peaks.append(peak) }
        }
        let linearPower = rms.map { pow(10, $0 / 10) }.reduce(0, +) / Double(max(1, rms.count))
        return AudioSpectrogram(columns: columns, duration: duration, maximumHz: maximumHz, peaks: peaks,
            sampleRate: rate, sampledRMS: max(-120, 10 * log10(max(1e-12, linearPower))))
    }
}

struct AudioSpectrumView: View {
    let url: URL
    let title: String
    @State private var result: AudioSpectrogram?
    @State private var status = ""
    @State private var working = false
    @State private var generation = UUID()
    @State private var worker: Task<AudioSpectrogram, Error>?
    @ObservedObject private var camera = CameraSession.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        List {
            Section(title) {
                Text("Análise local de frequência. As cores representam amplitude relativa; o microfone do iPhone não está calibrado como medidor de pressão sonora.").font(.caption).foregroundStyle(.secondary)
                if working { ProgressView("Analisando áudio…") }
                Button(result == nil ? "Gerar espectrograma" : "Atualizar espectrograma") { run() }.disabled(working || camera.active)
                if camera.active { Text("Pause o monitoramento da câmera para analisar a gravação.").font(.caption).foregroundStyle(.secondary) }
                if !status.isEmpty { Text(status).font(.caption).foregroundStyle(.secondary) }
            }
            if let result {
                Section("Tempo × frequência") {
                    SpectrumCanvas(data: result).frame(height: 260)
                    HStack { Text("0 s"); Spacer(); Text(String(format: "%.1f s", result.duration)) }.font(.caption.monospaced())
                    LabeledContent("Faixa exibida", value: String(format: "0–%.1f kHz", result.maximumHz / 1000))
                    LabeledContent("Amostragem", value: String(format: "%.1f kHz", result.sampleRate / 1000))
                    LabeledContent("RMS nas janelas", value: String(format: "%.1f dBFS", result.sampledRMS))
                    if let low = result.peaks.min(), let high = result.peaks.max() {
                        LabeledContent("Picos nas janelas", value: String(format: "%.0f–%.0f Hz", low, high))
                    }
                    Text("Prévia com \(result.columns.count) janelas de 2.048 amostras distribuídas pelo áudio. Trechos entre as janelas podem não aparecer. Azul indica menor amplitude; amarelo, maior. Escala −80 a 0 dBFS. Frequência não confirma uma espécie.").font(.caption).foregroundStyle(.secondary)
                }
                Section { ShareLink("Compartilhar áudio original", item: url) }
            }
        }.navigationTitle("Espectrograma")
            .onDisappear { generation = UUID(); worker?.cancel(); worker = nil; working = false }
            .onChange(of: camera.active) { _, active in if active { worker?.cancel() } }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { generation = UUID(); worker?.cancel(); worker = nil; working = false }
            }
    }
    private func run() {
        guard !working, !camera.active else { return }
        working = true; status = ""
        let token = UUID(); generation = token
        let job = Task.detached(priority: .utility) { try AudioSpectrumWorker.analyze(url) }
        worker = job
        Task {
            do {
                let value = try await job.value
                guard token == generation else { return }
                guard !job.isCancelled else { working = false; return }
                result = value; status = "Análise concluída no iPhone."
            } catch { if !job.isCancelled { status = error.localizedDescription } }
            guard token == generation else { return }
            working = false; worker = nil
        }
    }
}

private struct SpectrumCanvas: View {
    let data: AudioSpectrogram
    var body: some View {
        Canvas { context, size in
            let columns = data.columns
            guard !columns.isEmpty, let first = columns.first, !first.isEmpty else { return }
            let dx = size.width / Double(columns.count), dy = size.height / Double(first.count)
            for x in columns.indices {
                for y in columns[x].indices {
                    let level = min(1, max(0, (columns[x][y] + 80) / 80))
                    let color = Color(hue: 0.68 * (1 - level), saturation: 0.85, brightness: 0.12 + 0.88 * level)
                    let rect = CGRect(x: Double(x) * dx, y: size.height - Double(y + 1) * dy, width: dx + 0.5, height: dy + 0.5)
                    context.fill(Path(rect), with: .color(color))
                }
            }
        }.clipShape(RoundedRectangle(cornerRadius: 10))
            .accessibilityLabel("Espectrograma. Tempo da esquerda para a direita; frequência cresce de baixo para cima.")
    }
}
