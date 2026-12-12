import Foundation
import NaturalLanguage

enum PromptLanguage {
    // A closed grammar handles short fashion descriptions even without an installed
    // system language pair. Unmatched text is translated as a whole to retain context.
    static func readyEnglish(_ raw: String) -> String? {
        let input = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if input.isEmpty { return "" }
        let normalized = input.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
        let subjects = ["mulher": "woman", "homem": "man", "pessoa": "person"]
        let words = normalized.components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
        let bare = Array(words.drop(while: { ["um", "uma"].contains($0) }))
        if !bare.isEmpty, let subject = subjects[bare[0]], bare.count <= 2 {
            if bare.count == 1 { return "a " + subject }
            if ["nu", "nua"].contains(bare[1]) { return "a nude " + subject }
            if ["adulto", "adulta"].contains(bare[1]) { return "an adult " + subject }
        }
        let pose = normalized.trimmingCharacters(in: .punctuationCharacters.union(.whitespacesAndNewlines))
        if pose == "em pe" { return "standing upright" }
        if let suffix = pose.range(of: #"[.,; ]+em pe$"#, options: .regularExpression) {
            let preceding = String(pose[..<suffix.lowerBound])
            if let english = fashionEnglish(preceding) { return english + ", standing upright" }
        }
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
    static func standing(_ text: String) -> Bool {
        let normalized = text.lowercased()
        if normalized.range(of: #"\b(not standing|instead of standing|sitting|seated|kneeling|lying down)\b"#, options: .regularExpression) != nil { return false }
        return normalized.range(of: #"\bstanding( upright)?\b"#, options: .regularExpression) != nil
    }
    static func fullLength(_ text: String) -> Bool {
        text.range(of: #"\b(full[- ]body|full[- ]length|head[- ]to[- ]toe|head to foot|whole body|entire body)\b"#,
                   options: [.regularExpression, .caseInsensitive]) != nil
    }
    static func simpleSolo(_ text: String) -> Bool {
        let subject = #"^(?:a |an |one )?(?:(?:adult|older|young|nude|naked) )*(?:woman|man|person|model)(?: wearing (?:a |an )?[a-z -]+)?(?:, (?:full body|waist-up view))?[.!]?$"#
        return text.range(of: subject, options: [.regularExpression, .caseInsensitive]) != nil &&
            text.range(of: #"\b(and|with|beside|near|group|other|people|crowd|mirror)\b"#, options: [.regularExpression, .caseInsensitive]) == nil
    }

    static func instruction(_ text: String, photographic: Bool = false) -> String {
        guard fullLength(text) else {
            return photographic ? "Contemporary photograph of " + text + ", optical detail, realistic textures, natural proportions" : text
        }
        return (photographic ? "Contemporary full-length photograph, " : "Wide full-length shot, ") + text + ", entire figure within the frame, space above the head, both feet visible with floor below the feet"
    }
}
