import Foundation
import NaturalLanguage

enum PromptLanguage {
    // A closed grammar handles short fashion descriptions even without an installed
    // system language pair. Unmatched text is translated as a whole to retain context.
    static func readyEnglish(_ raw: String) -> String? {
        let input = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if input.isEmpty { return "" }
        let normalized = input.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
        if let compact = fashionEnglish(normalized) { return compact }
        let ptWords = #"\b(uma|mulher|homem|vestido|corpo inteiro|usando|vestindo|com|numa|dois|duas|praia|cabelo|sentada|rua|camisa|preto|roupa|corpo|floresta|noite|pessoas|pessoa|fotografia|montanha|trilha)\b"#
        if normalized.range(of: ptWords, options: .regularExpression) != nil ||
            NLLanguageRecognizer.dominantLanguage(for: input) == .portuguese { return nil }
        return input
    }

    private static func fashionEnglish(_ text: String) -> String? {
        let pattern = #"^\s*(?:uma?\s+)?(mulher|homem|pessoa)\s+(?:de|com|usando|vestindo)\s+(?:uma?\s+)?(vestido|camisa|blusa|casaco|terno|jaqueta)\s+(pret[oa]|branc[oa]|vermelh[oa]|azul|verde|cinza|amarel[oa])(?:[.,;\s]+(?:de\s+)?(corpo inteiro|meio corpo))?[.!\s]*$"#
        guard let rx = try? NSRegularExpression(pattern: pattern),
              let match = rx.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        func group(_ index: Int) -> String {
            guard let range = Range(match.range(at: index), in: text) else { return "" }
            return String(text[range])
        }
        let people = ["mulher":"a woman", "homem":"a man", "pessoa":"a person"]
        let clothes = ["vestido":"dress", "camisa":"shirt", "blusa":"blouse", "casaco":"coat", "terno":"suit", "jaqueta":"jacket"]
        let colors = ["pret":"black", "bran":"white", "verm":"red", "azul":"blue", "verd":"green", "cinz":"gray", "amar":"yellow"]
        guard let who = people[group(1)], let garment = clothes[group(2)], let color = colors[String(group(3).prefix(4))] else { return nil }
        let subject = "\(who) wearing a \(color) \(garment)"
        switch group(4) {
        case "corpo inteiro": return subject + ", full body"
        case "meio corpo": return subject + ", waist-up view"
        default: return subject
        }
    }
}

enum Composition {
    static func fullLength(_ text: String) -> Bool {
        text.range(of: #"\b(full[- ]body|full[- ]length|head[- ]to[- ]toe|head to foot|whole body|entire body)\b"#,
                   options: [.regularExpression, .caseInsensitive]) != nil
    }
    static func instruction(_ text: String) -> String {
        guard fullLength(text) else { return text }
        if text.range(of: #"^a (woman|man|person) wearing a [a-z]+ (dress|shirt|blouse|coat|suit|jacket), full body$"#, options: .regularExpression) != nil {
            let outfit = text.replacingOccurrences(of: ", full body", with: "")
            return "Contemporary fashion catalog photograph of " + outfit + ", full length standing model, entire outfit and shoes in frame, camera several meters away, floor visible below the shoes, neutral studio backdrop, natural skin detail"
        }
        return "Wide full-length shot, " + text + ", entire figure within the frame, space above the head, both feet visible with floor below the feet"
    }
}
