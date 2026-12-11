import SwiftUI
import Translation

struct PeopleFields: View {
    @Binding var brief: PeopleBrief
    @Binding var message: String?
    @FocusState private var editing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Pessoas em cena").font(.title2.weight(.medium))
            LabeledContent("Quem aparece") {
                Picker("Quem aparece", selection: $brief.cast) {
                    ForEach(Cast.allCases) { Text($0.rawValue).tag($0) }
                }.labelsHidden()
            }
            input("Aparência e roupa", placeholder: "Ex.: cabelos cacheados, blazer de linho", text: $brief.appearance)
            LabeledContent("Ambiente") {
                Picker("Ambiente", selection: $brief.setting) {
                    ForEach(Setting.allCases) { Text($0.rawValue).tag($0) }
                }.labelsHidden()
            }
            if brief.setting == .custom {
                input("Onde acontece?", placeholder: "Ex.: estação de trem ao amanhecer", text: $brief.customSetting)
            }
            input("Ação ou situação", placeholder: "Ex.: conversando à mesa", text: $brief.action)
            HStack {
                Picker("Enquadramento", selection: $brief.framing) {
                    ForEach(Framing.allCases) { Text($0.rawValue).tag($0) }
                }.accessibilityLabel("Enquadramento")
                Spacer()
                Picker("Estilo", selection: $brief.direction) {
                    ForEach(ArtDirection.allCases) { Text($0.rawValue).tag($0) }
                }.accessibilityLabel("Estilo visual")
            }
            if #available(iOS 18.0, *), brief.usesCustomText {
                TranslateDetails(brief: $brief, message: $message)
            }
        }
    }

    private func input(_ title: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.subheadline.weight(.medium))
            TextField(placeholder, text: text, axis: .vertical).lineLimit(1...3).focused($editing)
                .padding(10).background(.white.opacity(0.82), in: RoundedRectangle(cornerRadius: 8))
        }
    }
}

@available(iOS 18.0, *)
private struct TranslateDetails: View {
    @Binding var brief: PeopleBrief
    @Binding var message: String?
    @State private var configuration: TranslationSession.Configuration?
    @State private var pending = false

    var body: some View {
        Button(pending ? "Traduzindo…" : "Traduzir campos de português para inglês") {
            pending = true
            if configuration == nil {
                configuration = .init(source: .init(identifier: "pt"), target: .init(identifier: "en"))
            } else { configuration?.invalidate() }
        }
        .font(.footnote).disabled(pending)
        .translationTask(configuration) { session in
            let original = brief
            do {
                var translated = original
                if !original.appearance.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    translated.appearance = try await session.translate(original.appearance).targetText
                }
                if original.setting == .custom && !original.customSetting.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    translated.customSetting = try await session.translate(original.customSetting).targetText
                }
                if !original.action.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    translated.action = try await session.translate(original.action).targetText
                }
                if brief == original { brief = translated }
            } catch {
                if !Task.isCancelled { message = "A tradução local não terminou. Os campos originais continuam disponíveis." }
            }
            pending = false
        }
    }
}
