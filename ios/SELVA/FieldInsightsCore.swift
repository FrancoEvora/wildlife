import Foundation

struct FieldMonthSummary: Identifiable, Sendable {
    let id: Int
    var trips = 0
    var photos = 0
    var occurrences = 0
    var distanceMeters = 0.0
}

struct FieldReport: Sendable {
    let year: Int
    let trips: Int
    let importedRoutes: Int
    let photos: Int
    let estimatedClicks: Int
    let occurrences: Int
    let distanceMeters: Double
    let gpsSeconds: TimeInterval
    let namedSpecies: Int
    let confirmedObservations: Int
    let hypotheses: Int
    let months: [FieldMonthSummary]
    let hours: [Int]

    static func build(sessions: [FieldSession], identifications: [SpeciesIdentification], year: Int, calendar: Calendar = .current) -> FieldReport {
        let dated = sessions.filter { calendar.component(.year, from: $0.startedAt) == year }
        let selected = dated.filter { $0.importedSource == nil }
        var months = (1...12).map { FieldMonthSummary(id: $0) }
        var photos = 0, clicks = 0, occurrences = 0, distance = 0.0, gps = 0.0
        var hours = [Int](repeating: 0, count: 24)
        for session in selected {
            let index = max(0, min(11, calendar.component(.month, from: session.startedAt) - 1))
            months[index].trips += 1
            let photoCount = session.events.filter { $0.kind == .photo }.count
            let occurrenceCount = session.events.count - photoCount
            photos += photoCount; clicks += max(0, session.estimatedClicks ?? 0); occurrences += occurrenceCount
            months[index].photos += photoCount; months[index].occurrences += occurrenceCount
            let meters = session.distanceMeters.isFinite ? max(0, session.distanceMeters) : 0
            distance += meters; months[index].distanceMeters += meters
            for event in session.events where event.kind == .photo {
                hours[max(0, min(23, calendar.component(.hour, from: event.timestamp)))] += 1
            }
            for index in session.points.indices.dropFirst() {
                let current = session.points[index], previous = session.points[index - 1]
                let elapsed = current.coordinate.sampledAt.timeIntervalSince(previous.coordinate.sampledAt)
                if current.segmentID == previous.segmentID, current.coordinate.isValid,
                   previous.coordinate.isValid, elapsed > 0, elapsed <= 120 { gps += elapsed }
            }
        }
        let species = identifications.filter { calendar.component(.year, from: $0.observationDate) == year }
        let confirmed = species.filter(\.confirmedByUser).count
        return FieldReport(year: year, trips: selected.count, importedRoutes: dated.count - selected.count, photos: photos, estimatedClicks: clicks, occurrences: occurrences,
            distanceMeters: distance, gpsSeconds: gps,
            namedSpecies: Set(species.map(\.groupingKey).filter { !$0.isEmpty }).count,
            confirmedObservations: confirmed, hypotheses: species.count - confirmed, months: months, hours: hours)
    }
    var csv: String {
        var lines = [WildlifeCSV.row(["ano", "mes", "saidas", "fotos_registradas", "ocorrencias", "distancia_m"])]
        for month in months {
            lines.append(WildlifeCSV.row([String(year), String(month.id), String(month.trips), String(month.photos),
                String(month.occurrences), WildlifeCSV.number(month.distanceMeters, digits: 1)]))
        }
        return "\u{FEFF}" + lines.joined(separator: "\r\n") + "\r\n"
    }
    var text: String {
        """
        WILDLIFE — RELATÓRIO DE CAMPO \(year)
        Saídas: \(trips)
        Percursos importados (fora dos totais): \(importedRoutes)
        Distância registrada: \(WildlifeCSV.number(distanceMeters / 1000, digits: 2)) km
        Tempo entre amostras GPS contínuas: \(WildlifeCSV.number(gpsSeconds / 3600, digits: 2)) h
        Fotografias registradas: \(photos)
        Disparos estimados, somente saídas com coleta: \(estimatedClicks)
        Ocorrências: \(occurrences)
        Nomes distintos no caderno: \(namedSpecies)
        Observações confirmadas pelo usuário: \(confirmedObservations)
        Hipóteses no caderno: \(hypotheses)

        Saídas gravadas pelo Wildlife agrupadas pela data de início. Percursos importados ficam fora dos totais. Fotos e ocorrências pertencem a essas saídas.
        Horários das fotos da câmera são de recebimento no iPhone, não da exposição física.
        Distância e tempo dependem dos pontos GPS registrados; intervalos maiores que 120 s não contam como tempo contínuo.
        O caderno usa a data da observação e agrupa nomes pela grafia registrada.
        Este relatório não contém coordenadas.
        """
    }
}

enum PhotographySubject: String, CaseIterable, Identifiable {
    case flight = "Aves em voo", perched = "Aves pousadas", macro = "Macro", landscape = "Paisagem", night = "Noturna", manual = "Lentes manuais"
    var id: String { rawValue }
}
struct PhotographyAdvice: Sendable {
    var profile: String
    var paragraphs: [String]
}
enum PhotographyAdvisor {
    static func advice(subject: PhotographySubject, focalMM: Double, crop: Double, tripod: Bool,
                       iso: Double?, whitePercent: Double?, blackPercent: Double?) -> PhotographyAdvice {
        var items: [String] = []
        switch subject {
        case .flight: items.append("Comece com 1/2000 s e Servo AF. Para batimento rápido das asas, experimente uma velocidade maior e confira a fotografia ampliada.")
        case .perched: items.append("O perfil começa em 1/800 s. Observe o movimento da cabeça e das penas: estabilização não congela o assunto.")
        case .macro: items.append("Comece em f/8 e 1/250 s. A profundidade de campo diminui na aproximação; confira o plano de foco e considere apoio ou luz adicional.")
        case .landscape: items.append("Comece em f/8 e ISO 100. Use a calculadora de profundidade de campo para relacionar distância de foco, lente e enquadramento.")
        case .night: items.append("O perfil noturno parte de M, 1 s, f/8 e ISO 100 para cena estática com tripé. Para animais em movimento, prefira o perfil de aves e aumente a sensibilidade conforme necessário.")
        case .manual: items.append("O perfil de lente manual não escreve foco nem abertura. Use ampliação/auxílio de foco da câmera e registre a lente no laboratório para acompanhar suas medições.")
        }
        if focalMM.isFinite && crop.isFinite && focalMM > 0 && crop > 0 {
            let equivalent = min(16000, focalMM * crop)
            if !tripod { items.append("Com focal equivalente de aproximadamente \(Int(equivalent.rounded())) mm, 1/\(max(1, Int((2 * equivalent).rounded()))) s é uma referência conservadora para trepidação em fotografia à mão. A estabilidade, o tamanho de saída e o movimento podem exigir outro valor.") }
        }
        if subject == .night && !tripod { items.append("A sugestão de 1 s exige apoio estável. Evite aplicar esse perfil à mão sem rever a velocidade.") }
        if let iso, iso.isFinite, iso >= 3200 { items.append("A leitura informada é ISO \(Int(min(1_000_000, iso))). Confira ruído e detalhe no original antes de comparar o desempenho da lente.") }
        if let whitePercent, whitePercent.isFinite, whitePercent > 1 { items.append(String(format: "A imagem analisada tem %.1f%% de pixels próximos do branco. Observe se a região é relevante e reveja a exposição; isso não mede recuperação do RAW.", whitePercent)) }
        if let blackPercent, blackPercent.isFinite, blackPercent > 5 { items.append(String(format: "A imagem analisada tem %.1f%% de pixels próximos do preto. Avalie se o contraste é intencional antes de alterar a exposição.", blackPercent)) }
        items.append("Revise o resultado na câmera. O perfil só é enviado depois da sua revisão na tela de controles e apenas com valores que a câmera disponibilizar.")
        return PhotographyAdvice(profile: subject.rawValue, paragraphs: items)
    }
}
