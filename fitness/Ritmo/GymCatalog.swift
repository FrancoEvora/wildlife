import Foundation

struct GymEquipment: Codable, Equatable {
    static let label = "Technogym Selection"
    // Only the named placard in the user's photo establishes a specific machine.
    var machines = ["tg-chest-incline"]
    var dumbbells = false
    var bench = false
    var valid: Bool {
        machines.count <= GymCatalog.exercises.count && Set(machines).count == machines.count && machines.allSatisfy { GymCatalog.machineIDs.contains($0) }
    }
    var missingGroups: [String] {
        let ids = GymCatalog.availableIDs(self)
        var missing: [String] = []
        if !ids.contains("tg-legpress") && !ids.contains("goblet") { missing.append("Pernas: Leg Press ou halteres") }
        if !ids.contains("tg-chest-incline") && !ids.contains("tg-chest") && !ids.contains("dbpress") && !ids.contains("inclinepush") { missing.append("Peito: Chest Incline, Chest Press ou banco") }
        if ids.isDisjoint(with:["tg-row","tg-lat","tg-traction","dbrow"]) { missing.append("Costas: Low Row, Lat Machine, Vertical Traction ou halteres com banco") }
        return missing
    }
    var readyForPlan: Bool { valid && missingGroups.isEmpty }
}

enum GymCatalog {
    static let exercises: [Exercise] = [
        .init(id:"tg-chest-incline",name:"Chest Incline · Supino inclinado",group:"Peito",pattern:"empurrar",equipment:"Máquina",cue:"Ajuste o banco para os pegadores ficarem à altura do peito e apoie as costas. Se houver pedal de início, use-o para aproximar os pegadores antes de segurá-los. Empurre acompanhando a trajetória inclinada dos braços da máquina, sem travar os cotovelos. Mantenha punhos alinhados e retorne devagar, sem deixar os pesos baterem. Use a orientação da placa e peça ajuda para aprender o pedal na primeira vez."),
        .init(id:"tg-legpress",name:"Leg Press · Prensa de pernas",group:"Pernas",pattern:"agachar",equipment:"Máquina",cue:"Regule o banco e apoie completamente as costas e o quadril. Posicione os pés firmes na plataforma. Empurre sem travar os joelhos e retorne somente até onde mantém o quadril apoiado. Nesta Selection, registre a carga indicada na torre de pesos; não converta para um leg press de anilhas."),
        .init(id:"tg-row",name:"Low Row · Remada na máquina",group:"Costas",pattern:"remar",equipment:"Máquina",cue:"Regule o banco e mantenha o peito apoiado no suporte. Segure os pegadores com os punhos alinhados. Puxe sem tirar o peito do apoio nem elevar os ombros. Retorne lentamente, sem deixar a torre de pesos bater."),
        .init(id:"tg-lat",name:"Lat Machine · Puxada pela frente",group:"Costas",pattern:"puxar",equipment:"Máquina",cue:"Ajuste o apoio das coxas para ficar estável. Puxe a barra pela frente até uma altura confortável junto ao peito. Retorne com controle, sem jogar o tronco para trás e sem puxar atrás da nuca."),
        .init(id:"tg-traction",name:"Vertical Traction · Puxada na máquina",group:"Costas",pattern:"puxar",equipment:"Máquina",cue:"Regule o assento e mantenha as costas apoiadas. Segure os pegadores elevados e puxe os braços da máquina para baixo, em amplitude confortável. Volte devagar, sem usar impulso ou elevar o corpo do banco. Siga a placa para usar o mecanismo de início, caso presente."),
        .init(id:"tg-legcurl",name:"Leg Curl · Flexora sentada",group:"Posteriores",pattern:"flexionar",equipment:"Máquina",cue:"Sente com as costas apoiadas e alinhe os joelhos ao eixo indicado da máquina. Ajuste o apoio das coxas e o rolo na parte inferior das pernas, acima dos calcanhares. Flexione os joelhos levando os pés para baixo e para trás. Retorne com controle, sem levantar o quadril. Este exercício é sentado, diferente da mesa flexora deitada."),
        .init(id:"tg-legextension",name:"Leg Extension · Cadeira extensora",group:"Pernas",pattern:"estender",equipment:"Máquina",cue:"Ajuste o encosto para alinhar os joelhos ao eixo da máquina. Posicione o rolo na parte inferior das pernas, acima dos tornozelos. Estenda os joelhos suavemente, sem golpeá-los no fim do movimento. Retorne devagar, mantendo o quadril no banco."),
        .init(id:"tg-chest",name:"Chest Press · Supino na máquina",group:"Peito",pattern:"empurrar",equipment:"Máquina",cue:"Regule o assento para os pegadores ficarem à altura do peito. Apoie as costas e os pés. Empurre sem dobrar os punhos ou travar os cotovelos. Retorne de forma controlada. Use o mecanismo de início somente conforme a placa do aparelho."),
        .init(id:"tg-shoulder",name:"Shoulder Press · Desenvolvimento",group:"Ombros",pattern:"ombros",equipment:"Máquina",cue:"Regule o banco para os pegadores ficarem próximos à altura dos ombros. Apoie as costas e os pés. Empurre para cima sem arquear a lombar e sem travar os cotovelos. Retorne em amplitude confortável, sem dor.")
    ]
    static var machineIDs: Set<String> { Set(exercises.map(\.id)) }
    static func availableIDs(_ gym: GymEquipment) -> Set<String> {
        var ids = Set(gym.machines).intersection(machineIDs)
        ids.formUnion(["chair","bridge","calf","deadbug","bird"])
        if gym.dumbbells { ids.formUnion(["goblet","rdl","lateral","curl","dbtriceps"]) }
        if gym.bench { ids.insert("inclinepush") }
        if gym.dumbbells && gym.bench { ids.formUnion(["dbpress","dbrow","dbshoulder","hip","pullover"]) }
        return ids
    }
    static func generate(_ p: Profile, gym: GymEquipment) -> [Routine] {
        guard p.eligible, gym.readyForPlan else { return [] }
        let available = availableIDs(gym)
        let sets = p.experience == "Treino com regularidade" && p.minutes >= 45 ? 3 : 2
        func choose(_ candidates: [String]) -> String? { candidates.first(where:available.contains) }
        let choices: [String:[String]] = [
            "legs":["tg-legpress","goblet"], "push":["tg-chest-incline","tg-chest","dbpress","inclinepush"],
            "flat":["tg-chest","tg-chest-incline","dbpress","inclinepush"],
            "row":["tg-row","dbrow","tg-lat","tg-traction"], "pull":["tg-lat","tg-traction","tg-row","dbrow"],
            "curlleg":["tg-legcurl","rdl","bridge"], "hip":["hip","bridge"],
            "shoulders":["tg-shoulder","dbshoulder"], "lateral":["lateral"],
            "biceps":["curl"], "triceps":["dbtriceps"], "extension":["tg-legextension"]
        ]
        func routine(_ name: String, _ subtitle: String, _ slots: [String], fallback: [String]) -> Routine {
            let limit = p.minutes <= 30 ? 4 : (p.minutes >= 60 ? 7 : 6)
            var ids: [String] = []
            for slot in slots + fallback {
                if let id = choose(choices[slot] ?? [slot]), !ids.contains(id) { ids.append(id) }
            }
            return Routine(name:name,subtitle:"Technogym Selection · \(subtitle)",exercises:ids.prefix(limit).map { id in
                let e = Catalog.get(id)
                return Prescription(exercise:e,sets:sets,lower:e.pattern == "core" ? 6 : 8,upper:e.pattern == "core" ? 10 : 12,rest:e.pattern == "core" ? 60 : 90,increment:e.isTechnogym ? 0 : 1)
            })
        }
        if p.days == 4 {
            return [routine("A · Superiores","Peito, costas e ombros",["push","row","pull","shoulders","biceps","triceps"],fallback:["deadbug"]),
                    routine("B · Inferiores","Pernas, glúteos e abdômen",["legs","curlleg","hip","extension","calf","deadbug"],fallback:[]),
                    routine("C · Superiores","Segunda sessão de superiores",["row","flat","shoulders","pull","triceps","biceps"],fallback:["bird"]),
                    routine("D · Inferiores","Segunda sessão de inferiores",["legs","hip","curlleg","extension","calf","bird"],fallback:[])]
        }
        let a = routine("A · Corpo inteiro","Base de força e consistência",["legs","push","row","curlleg","shoulders","deadbug","extension"],fallback:["hip","calf"])
        let b = routine("B · Corpo inteiro","Movimentos complementares",["hip","pull","flat","legs","lateral","bird","extension"],fallback:["curlleg","calf"])
        let c = routine("C · Corpo inteiro","Consolidar a técnica",["legs","row","push","curlleg","lateral","deadbug","extension"],fallback:["shoulders","hip","calf"])
        return p.days == 3 ? [a,b,c] : [a,b]
    }
}

extension Exercise {
    var isTechnogym: Bool { id.hasPrefix("tg-") }
    var muscleID: String {
        switch id {
        case "tg-legpress": return "legpress"
        case "tg-chest": return "chest"
        case "tg-row": return "row"
        case "tg-lat","tg-traction": return "pulldown"
        case "tg-legcurl": return "curlleg"
        case "tg-shoulder": return "shoulder"
        default: return id
        }
    }
    var illustrationID: String {
        switch id {
        case "tg-legcurl","tg-row","tg-legextension": return id
        default: return muscleID
        }
    }
    var photoName: String? { id == "tg-chest-incline" ? "gym-chest-incline" : nil }
}
