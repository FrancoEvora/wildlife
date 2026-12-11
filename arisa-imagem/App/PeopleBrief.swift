import Foundation

enum Cast: String, CaseIterable, Identifiable {
    case person = "Uma pessoa", woman = "Uma mulher", man = "Um homem"
    case pair = "Duas pessoas", group = "Um grupo", family = "Uma família"
    var id: Self { self }
    var english: String {
        switch self {
        case .person: return "a person"
        case .woman: return "a woman"
        case .man: return "a man"
        case .pair: return "two people together"
        case .group: return "a small group of people"
        case .family: return "a family together"
        }
    }
}

enum Setting: String, CaseIterable, Identifiable {
    case studio = "Estúdio", street = "Rua da cidade", office = "Trabalho"
    case cafe = "Cafeteria", home = "Em casa", park = "Parque"
    case country = "Campo", beach = "Praia", custom = "Outro ambiente…"
    var id: Self { self }
    var english: String {
        switch self {
        case .studio: return "in a photography studio with a neutral backdrop"
        case .street: return "on a lively city street"
        case .office: return "at work in a contemporary office"
        case .cafe: return "in a cafe with large windows"
        case .home: return "in a bright living room at home"
        case .park: return "in a green park with a tree-lined path"
        case .country: return "in the countryside near green hills"
        case .beach: return "on a sandy beach beside the ocean"
        case .custom: return ""
        }
    }
}

enum Framing: String, CaseIterable, Identifiable {
    case portrait = "Retrato", waist = "Meio corpo", full = "Corpo inteiro", wide = "Plano aberto"
    var id: Self { self }
    var english: String {
        switch self {
        case .portrait: return "close-up portrait, face in focus"
        case .waist: return "waist-up composition"
        case .full: return "full-length view, entire figure visible from head to toe"
        case .wide: return "wide environmental shot with the surroundings clearly visible"
        }
    }
}

enum ArtDirection: String, CaseIterable, Identifiable {
    case natural = "Natural", editorial = "Editorial de moda", documentary = "Documental"
    case cinema = "Cinematográfico", illustration = "Ilustração"
    var id: Self { self }
    var english: String {
        switch self {
        case .natural: return "natural photograph, soft light"
        case .editorial: return "fashion editorial, professional light, detailed fabric"
        case .documentary: return "candid documentary photograph, natural light"
        case .cinema: return "cinematic film still, atmospheric light"
        case .illustration: return "editorial illustration, expressive brushwork"
        }
    }
}

struct PeopleBrief: Equatable {
    var cast: Cast = .woman
    var appearance = ""
    var setting: Setting = .studio
    var customSetting = ""
    var action = ""
    var framing: Framing = .portrait
    var direction: ArtDirection = .natural

    private func clean(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var complete: Bool { setting != .custom || !clean(customSetting).isEmpty }
    var usesCustomText: Bool {
        !clean(appearance).isEmpty || !clean(action).isEmpty || (setting == .custom && !clean(customSetting).isEmpty)
    }
    var label: String {
        let place = setting == .custom ? clean(customSetting) : setting.rawValue
        return [cast.rawValue, place, framing.rawValue].joined(separator: " · ")
    }
    var prompt: String {
        let place = setting == .custom ? clean(customSetting) : setting.english
        return [cast.english, place, action, appearance, framing.english, direction.english]
            .map(clean).filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
