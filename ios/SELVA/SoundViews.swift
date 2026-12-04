import SwiftUI

struct SoundSettingsView: View {
    @ObservedObject private var preferences = SoundPreferences.shared
    @ObservedObject private var session = CameraSession.shared
    private let accent = Color(red: 0.80, green: 0.02, blue: 0.08)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Som do disparo").font(.headline)
            ForEach(ShutterSound.allCases) { sound in
                Button {
                    preferences.selected = sound
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: sound.icon).font(.title3).frame(width: 26)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(sound.title).font(.subheadline.weight(.semibold))
                            Text(sound.detail).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: preferences.selected == sound ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(preferences.selected == sound ? accent : Color.secondary)
                    }
                    .padding(12)
                    .background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(preferences.selected == sound ? .isSelected : [])
            }
            HStack {
                Button { session.preview() } label: {
                    Label("Três disparos", systemImage: "speaker.wave.2.fill")
                }
                Button { session.preview(burst: true) } label: {
                    Label("Ouvir rajada", systemImage: "waveform.path")
                }
            }
            .buttonStyle(.bordered)
            .disabled(session.active)
            Text("A prévia de rajada reproduz oito sons na cadência selecionada. Pause a sessão para ouvir as prévias.")
                .font(.caption).foregroundStyle(.secondary)
            Text("O ritmo acompanha a estimativa do contador da câmera. A opção mecânica usa um disparo gravado, sobreposto em rajadas; não altera o obturador da sua R5.")
                .font(.caption).foregroundStyle(.secondary)
            Text("A rajada esportiva tem timbre próprio sintetizado, inspirado na resposta curta de um obturador eletrônico. Não é uma gravação oficial da Canon R1.")
                .font(.caption).foregroundStyle(.secondary)
            Link("Gravação: chrisvink / Freesound · CC0", destination: URL(string: "https://freesound.org/people/chrisvink/sounds/270435/")!)
                .font(.caption2)
        }
    }
}
