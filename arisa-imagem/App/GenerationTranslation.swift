import SwiftUI
import Translation

struct TranslationJob: Identifiable {
    let id: UUID
    let texts: [String]
}

@available(iOS 18.0, *)
struct GenerationTranslation: View {
    let job: TranslationJob
    @ObservedObject var studio: Studio

    var body: some View {
        Color.clear.frame(width: 0, height: 0)
            .translationTask(source: .init(identifier: "pt"), target: .init(identifier: "en")) { session in
                do {
                    var values = [String: String]()
                    for source in job.texts {
                        let text = try await session.translate(source).targetText
                        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                            throw StudioError.message("A tradução ficou vazia.")
                        }
                        values[source] = text
                    }
                    studio.completeTranslation(job.id, values: values)
                } catch { studio.translationFailed(job.id) }
            }
    }
}
