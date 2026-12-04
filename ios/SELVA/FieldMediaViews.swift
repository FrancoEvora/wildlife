import SwiftUI
import PhotosUI
import UIKit

struct FieldAttachmentPickerSection: View {
    @ObservedObject var model: FieldMediaDraft
    @ObservedObject private var audioAccess = FieldAudioAccess.shared
    @ObservedObject private var camera = CameraSession.shared
    @State private var photoSelection: PhotosPickerItem?
    @StateObject private var playback = FieldAudioPlayback()

    var body: some View {
        Section("Fotos e sons") {
            PhotosPicker(selection: $photoSelection, matching: .images, photoLibrary: .shared()) {
                Label("Anexar foto do iPhone", systemImage: "photo.badge.plus")
            }.disabled(!model.canAdd)

            Button {
                if model.isRecording { model.stopRecording() }
                else { playback.stop(); Task { await model.startRecording() } }
            } label: {
                Label(model.isRecording ? "Parar gravação · \(Int(model.elapsed)) s" : "Gravar som do ambiente",
                    systemImage: model.isRecording ? "stop.circle.fill" : "mic.fill")
                    .foregroundStyle(model.isRecording ? Color.red : Color.accentColor)
            }
            .disabled(!model.isRecording && (!model.canAdd || camera.active || camera.isPreviewing || audioAccess.isBusy))

            if model.isRecording {
                ProgressView(value: model.elapsed, total: 120).tint(.red)
                Text("Microfone ativo. A gravação para em até dois minutos ou ao sair do aplicativo.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if camera.active || camera.isPreviewing {
                Text("Pause a sessão e aguarde a prévia do obturador para gravar ou ouvir o ambiente.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if model.isBusy { ProgressView().accessibilityLabel("Processando anexo") }
            if !model.status.isEmpty { Text(model.status).font(.caption).foregroundStyle(.secondary) }
            if !playback.status.isEmpty { Text(playback.status).font(.caption).foregroundStyle(.orange) }

            ForEach(model.attachments) { attachment in
                VStack(alignment: .leading, spacing: 10) {
                    FieldAttachmentContent(attachment: attachment, url: model.fileURL(for: attachment), playback: playback)
                    HStack {
                        if attachment.kind == .audio {
                            Button {
                                playback.stop()
                                Task { await model.identify(attachment) }
                            } label: { Label("Identificar tipos de som", systemImage: "waveform.badge.magnifyingglass") }
                                .buttonStyle(.borderless)
                                .disabled(model.isBusy || model.isRecording || camera.active || camera.isPreviewing)
                        }
                        Spacer()
                        Button(role: .destructive) {
                            playback.stop(); model.remove(attachment)
                        } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Remover anexo")
                            .disabled(model.isBusy || model.isRecording)
                    }.font(.caption)
                }.padding(.vertical, 6)
            }
            Text("\(model.attachments.count) de 4 anexos. Fotos são cópias JPEG de até 2.048 px; a imagem da Fototeca permanece intacta. Anexos ficam no iPhone.")
                .font(.caption2).foregroundStyle(.secondary)
            if model.attachments.contains(where: { $0.kind == .audio }) {
                FieldBirdNETInstructions()
            }
        }
        .onChange(of: photoSelection) { _, selected in
            guard let selected else { return }
            Task { await model.importPhoto(selected); photoSelection = nil }
        }
        .onDisappear { playback.stop() }
    }
}

struct FieldAttachmentsView: View {
    let attachments: [FieldAttachment]
    @StateObject private var playback = FieldAudioPlayback()
    var body: some View {
        if !attachments.isEmpty {
            Section("Fotos e sons anexados") {
                ForEach(attachments) { attachment in
                    FieldAttachmentContent(attachment: attachment,
                        url: FieldMediaStore.fileURL(for: attachment), playback: playback)
                        .padding(.vertical, 6)
                }
                if !playback.status.isEmpty { Text(playback.status).font(.caption).foregroundStyle(.orange) }
                if attachments.contains(where: { $0.kind == .audio }) { FieldBirdNETInstructions() }
            }
            .onDisappear { playback.stop() }
        }
    }
}

private struct FieldAttachmentContent: View {
    let attachment: FieldAttachment
    let url: URL?
    @ObservedObject var playback: FieldAudioPlayback
    @State private var image: UIImage?
    @State private var unavailable = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(attachment.kind.title + (attachment.durationText.isEmpty ? "" : " · " + attachment.durationText),
                systemImage: attachment.kind == .image ? "photo" : "waveform")
                .font(.subheadline.weight(.semibold))
            if attachment.kind == .image {
                if let image {
                    Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 250)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                } else if unavailable {
                    Text("A cópia da foto não está disponível neste iPhone.").font(.caption).foregroundStyle(.secondary)
                } else { ProgressView() }
            }
            if let url {
                HStack {
                    if attachment.kind == .audio {
                        Button {
                            playback.toggle(attachment, url: url)
                        } label: {
                            Label(playback.playingID == attachment.id ? "Parar áudio" : "Ouvir gravação",
                                systemImage: playback.playingID == attachment.id ? "stop.fill" : "play.fill")
                        }.buttonStyle(.bordered)
                    }
                    ShareLink(item: url) { Label("Compartilhar", systemImage: "square.and.arrow.up") }
                }.font(.caption)
            }
            if let labels = attachment.soundLabels {
                if labels.isEmpty {
                    Text("A análise local não destacou um tipo de som.").font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Tipos de som sugeridos").font(.caption.bold())
                    ForEach(labels) { label in
                        HStack(alignment: .firstTextBaseline) {
                            Text(label.title)
                            Spacer()
                            Text(String(format: "%.0f%% · %.1f s", min(1, max(0, label.confidence)) * 100, label.offsetSeconds))
                                .monospacedDigit().foregroundStyle(.secondary)
                        }.font(.caption)
                    }
                    Text("Maior score do classificador em cada trecho; não é a probabilidade de acerto nem a confirmação de uma espécie.")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .task(id: url) {
            guard attachment.kind == .image, let url else { return }
            let loaded = await Task.detached(priority: .utility) { () -> Data? in
                guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                      size > 0, size <= FieldMediaStore.maximumImageBytes else { return nil }
                return try? Data(contentsOf: url)
            }.value
            guard !Task.isCancelled else { return }
            image = loaded.flatMap { UIImage(data: $0) }; unavailable = image == nil
        }
    }
}

private struct FieldBirdNETInstructions: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Espécies pelo canto").font(.subheadline.weight(.semibold))
            Text("A análise local sugere tipos de som. Para pesquisar espécies, compartilhe a gravação em Salvar em Arquivos e importe esse arquivo no BirdNET. A consulta abre no navegador; o Wildlife não envia a gravação automaticamente nem importa o resultado.")
                .font(.caption).foregroundStyle(.secondary)
            Link(destination: URL(string: "https://birdnet.cornell.edu/demo/")!) {
                Label("Identificar espécies no BirdNET", systemImage: "safari")
            }.font(.caption)
        }
    }
}
