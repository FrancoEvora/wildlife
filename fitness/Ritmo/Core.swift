import Foundation

struct Profile: Codable, Equatable {
    var name = ""
    var age = 0
    var days = 3
    var minutes = 45
    var experience = "Começando ou retornando"
    var equipment = "Academia completa"
    var restriction = "Não informado"
    var restrictionNotes = ""
    var ready = false
    var screeningAlarm: String? = nil
    var gym: GymEquipment? = nil
    var usesTechnogym: Bool { equipment == GymEquipment.label }
    var equipmentReady: Bool { !usesTechnogym || (gym?.readyForPlan ?? false) }
    var assessmentComplete: Bool {
        !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && (18...100).contains(age) && (2...4).contains(days) && [30,45,60].contains(minutes) && ["Começando ou retornando","Treino com regularidade"].contains(experience) && ["Academia completa","Halteres e banco",GymEquipment.label].contains(equipment) && equipmentReady && ["Não","Sim"].contains(restriction) && ["Não","Sim"].contains(screeningAlarm ?? "")
    }
    var eligible: Bool { ready && assessmentComplete && restriction == "Não" && screeningAlarm == "Não" }
    var weeklyOutline: String {
        days == 4 ? "Segunda: A · Terça: B · Quinta: C · Sexta: D" : (days == 3 ? "Segunda: A · Quarta: B · Sexta: C" : "Segunda: A · Quinta: B")
    }
    var planReason: String {
        let split = days == 4 ? "Alterno superiores e inferiores nas quatro sessões." : "Distribuo o corpo inteiro em \(days) sessões."
        let volume = experience == "Treino com regularidade" && minutes >= 45 ? "Uso três séries por exercício." : "Começo com duas séries por exercício para estabelecer sua referência."
        let place = usesTechnogym ? "os aparelhos Technogym que você confirmou, complementados por peso corporal e pelos acessórios disponíveis" : equipment.lowercased()
        return "\(split) \(volume) A seleção considera \(place) e até \(minutes) minutos disponíveis."
    }
}

struct Exercise: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var group: String
    var pattern: String
    var equipment: String
    var cue: String
    var unit = "reps"
}

enum Catalog {
    static let all: [Exercise] = [
        .init(id:"legpress", name:"Leg press", group:"Pernas", pattern:"agachar", equipment:"Máquina", cue:"Ajuste o banco. Mantenha os pés apoiados e a lombar no encosto. Desça apenas até onde mantém o controle; evite travar os joelhos."),
        .init(id:"goblet", name:"Agachamento com halter", group:"Pernas", pattern:"agachar", equipment:"Halteres", cue:"Segure um halter junto ao peito. Mantenha os pés firmes e os joelhos acompanhando os pés. Use uma amplitude confortável."),
        .init(id:"chair", name:"Agachamento sem carga", group:"Pernas", pattern:"agachar", equipment:"Peso corporal", cue:"Mantenha os pés apoiados. Leve o quadril para trás e flexione os joelhos em uma amplitude confortável. Levante sem impulso."),
        .init(id:"chest", name:"Supino na máquina", group:"Peito", pattern:"empurrar", equipment:"Máquina", cue:"Regule os pegadores na altura do peito. Mantenha as costas apoiadas e os punhos alinhados. Empurre e retorne com controle."),
        .init(id:"dbpress", name:"Supino com halteres", group:"Peito", pattern:"empurrar", equipment:"Halteres", cue:"Use banco firme e carga controlável. Mantenha os punhos alinhados e os pés apoiados. Peça ajuda para posicionar cargas difíceis."),
        .init(id:"inclinepush", name:"Flexão no banco", group:"Peito", pattern:"empurrar", equipment:"Peso corporal", cue:"Apoie as mãos em um banco estável. Mantenha tronco e quadril alinhados. Quanto mais alto o apoio, menor a dificuldade."),
        .init(id:"row", name:"Remada sentada", group:"Costas", pattern:"remar", equipment:"Máquina", cue:"Mantenha o tronco estável. Traga os pegadores em direção ao abdômen sem dar impulso. Retorne lentamente."),
        .init(id:"dbrow", name:"Remada com halter e apoio", group:"Costas", pattern:"remar", equipment:"Halteres", cue:"Apoie uma mão em banco firme e mantenha o tronco estável. Puxe o halter sem girar o corpo. Registre as repetições por lado."),
        .init(id:"pulldown", name:"Puxada pela frente", group:"Costas", pattern:"puxar", equipment:"Máquina", cue:"Ajuste o apoio das coxas. Puxe a barra pela frente até a altura confortável do peito. Não puxe atrás da nuca."),
        .init(id:"pullover", name:"Pullover com halter", group:"Costas", pattern:"puxar", equipment:"Halteres", cue:"Use carga leve, banco firme e amplitude confortável para os ombros. Mantenha as costelas controladas; peça orientação na primeira execução."),
        .init(id:"curlleg", name:"Mesa flexora", group:"Posteriores", pattern:"flexionar", equipment:"Máquina", cue:"Alinhe o eixo da máquina com o joelho e ajuste o apoio. Flexione com controle, mantendo o quadril estável."),
        .init(id:"rdl", name:"Terra romeno com halteres", group:"Posteriores", pattern:"quadril", equipment:"Halteres", cue:"Leve o quadril para trás com joelhos levemente flexionados. Halteres próximos às pernas e coluna estável. Aprenda o movimento com orientação presencial."),
        .init(id:"bridge", name:"Ponte de glúteos", group:"Glúteos", pattern:"quadril", equipment:"Peso corporal", cue:"Deite com joelhos dobrados. Eleve o quadril sem arquear excessivamente a lombar. Pause e retorne com controle."),
        .init(id:"hip", name:"Elevação pélvica com halter", group:"Glúteos", pattern:"quadril", equipment:"Halteres", cue:"Apoie a parte superior das costas em um banco firme e segure um halter leve sobre o quadril, com proteção confortável. Eleve o quadril com os pés apoiados, sem arquear a lombar. Retorne com controle."),
        .init(id:"shoulder", name:"Desenvolvimento na máquina", group:"Ombros", pattern:"ombros", equipment:"Máquina", cue:"Regule o banco para manter os pegadores próximos à altura dos ombros. Evite arquear a lombar e trabalhe sem dor."),
        .init(id:"dbshoulder", name:"Desenvolvimento com halteres", group:"Ombros", pattern:"ombros", equipment:"Halteres", cue:"Use banco com encosto. Mantenha o abdômen firme, punhos alinhados e amplitude confortável."),
        .init(id:"lateral", name:"Elevação lateral", group:"Ombros", pattern:"lateral", equipment:"Halteres", cue:"Use carga leve e cotovelos levemente flexionados. Eleve sem impulso, até uma altura confortável."),
        .init(id:"calf", name:"Panturrilha em pé", group:"Panturrilhas", pattern:"panturrilha", equipment:"Peso corporal", cue:"Use apoio estável para equilíbrio. Suba e desça os calcanhares com controle, sem quicar."),
        .init(id:"curl", name:"Rosca com halteres", group:"Bíceps", pattern:"biceps", equipment:"Halteres", cue:"Mantenha os cotovelos próximos ao corpo. Flexione sem balançar o tronco. Registre a carga de um halter."),
        .init(id:"triceps", name:"Tríceps na polia", group:"Tríceps", pattern:"triceps", equipment:"Máquina", cue:"Mantenha os cotovelos próximos ao tronco. Estenda com controle e sem movimentar os ombros."),
        .init(id:"dbtriceps", name:"Tríceps com halter", group:"Tríceps", pattern:"triceps", equipment:"Halteres", cue:"Use carga leve, cotovelos estáveis e amplitude confortável. Peça orientação presencial para posicionar o halter."),
        .init(id:"deadbug", name:"Dead bug", group:"Abdômen", pattern:"core", equipment:"Peso corporal", cue:"Deite com braços e pernas elevados. Estenda alternadamente um braço e a perna oposta, sem perder o controle da lombar. Conte por lado."),
        .init(id:"bird", name:"Bird dog", group:"Abdômen", pattern:"core", equipment:"Peso corporal", cue:"Em quatro apoios, estenda braço e perna opostos. Mantenha quadril estável e evite arquear a lombar. Conte por lado.")
    ] + GymCatalog.exercises
    static func get(_ id: String) -> Exercise { all.first { $0.id == id } ?? all[0] }
    static func alternatives(_ e: Exercise, equipment: String) -> [Exercise] {
        all.filter { $0.id != e.id && $0.pattern == e.pattern && (equipment == "Academia completa" || $0.equipment != "Máquina") }
    }
    static func available(for profile: Profile) -> [Exercise] {
        if profile.usesTechnogym {
            let ids = profile.gym.map(GymCatalog.availableIDs) ?? []
            return all.filter { ids.contains($0.id) }
        }
        return all.filter { !$0.id.hasPrefix("tg-") && (profile.equipment == "Academia completa" || $0.equipment != "Máquina") }
    }
    static func alternatives(_ e: Exercise, profile: Profile) -> [Exercise] {
        available(for:profile).filter { $0.id != e.id && $0.pattern == e.pattern }
    }
}

struct Prescription: Codable, Identifiable, Equatable {
    var id = UUID()
    var exercise: Exercise
    var sets = 2
    var lower = 8
    var upper = 12
    var rest = 90
    var increment: Double = 1
    // A visible target is a prescription, never an automatically completed set.
    var targetReps: Int { lower }
}
struct Routine: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var subtitle: String
    var exercises: [Prescription]
}
struct SetRecord: Codable, Identifiable, Equatable {
    var id = UUID()
    var load: Double? = nil
    var reps: Int? = nil
    var rir: Int? = nil
    var done = false
    var valid: Bool { guard let l = load, let r = reps else { return false }; return l.isFinite && l >= 0 && l <= 1000 && r > 0 && r <= 100 && (rir == nil || (0...5).contains(rir!)) }
}
struct ExerciseRecord: Codable, Identifiable, Equatable {
    var id = UUID()
    var prescription: Prescription
    var sets: [SetRecord]
    var pain = false
    var note = ""
    var complete: Bool { sets.count >= prescription.sets && sets.allSatisfy { $0.done && $0.valid } }
}
struct CheckIn: Codable, Equatable {
    var energy = 3
    var sleep = 7.0
    var pain = false
    var alarm = false
    var light: Bool { energy <= 2 || sleep < 6 }
}
struct Session: Codable, Identifiable, Equatable {
    var id = UUID()
    var routineID: UUID
    var name: String
    var started = Date()
    var ended: Date? = nil
    var checkIn = CheckIn()
    var exercises: [ExerciseRecord]
    var note = ""
    var watchAverageHR: Double? = nil
    var watchEnergy: Double? = nil
    var completedSets: Int { exercises.flatMap(\.sets).filter { $0.done && $0.valid }.count }
    var volume: Double { exercises.flatMap(\.sets).filter { $0.done && $0.valid }.reduce(0) { $0 + ($1.load ?? 0) * Double($1.reps ?? 0) } }
    var minutes: Int { max(1, Int((ended ?? Date()).timeIntervalSince(started) / 60)) }
    var nextExerciseIndex: Int? { exercises.firstIndex { !$0.pain && $0.sets.contains { !$0.done } } }
}
struct Measurement: Codable, Identifiable, Equatable {
    var id = UUID()
    var date = Date()
    var weight: Double
    var waist: Double?
}
struct AppData: Codable, Equatable {
    var schema = 1
    var profile = Profile()
    var routines: [Routine] = []
    var sessions: [Session] = []
    var active: Session? = nil
    var measurements: [Measurement] = []
    var restUntil: Date? = nil
    var planCreated: Date? = nil
}

enum WatchRecordResult: Equatable { case applied(Int), alreadySaved, rejected }
extension AppData {
    @discardableResult mutating func recordGuidedSet(exerciseID: UUID, setID: UUID, load: Double, reps: Int, rir: Int?) -> Bool {
        guard var s = active, !s.checkIn.pain, !s.checkIn.alarm,
              let i = s.exercises.firstIndex(where: { $0.id == exerciseID }), !s.exercises[i].pain,
              let j = s.exercises[i].sets.firstIndex(where: { $0.id == setID }), !s.exercises[i].sets[j].done else { return false }
        var entry = s.exercises[i].sets[j]
        entry.load = load; entry.reps = reps; entry.rir = rir
        guard entry.valid else { return false }
        entry.done = true
        s.exercises[i].sets[j] = entry
        // The user's actual load becomes the reference for the remaining sets only.
        for k in s.exercises[i].sets.indices where k > j && !s.exercises[i].sets[k].done {
            s.exercises[i].sets[k].load = load
        }
        active = s
        return true
    }
    mutating func recordFromWatch(_ a: WatchSetAction) -> WatchRecordResult {
        guard var s = active, s.id == a.sessionID,
              let i = s.exercises.firstIndex(where:{ $0.id == a.exerciseID }),
              let j = s.exercises[i].sets.firstIndex(where:{ $0.id == a.setID }),
              !s.exercises[i].pain, !s.checkIn.pain, !s.checkIn.alarm else { return .rejected }
        if s.exercises[i].sets[j].done { return .alreadySaved }
        guard recordGuidedSet(exerciseID:a.exerciseID,setID:a.setID,load:a.load,reps:a.reps,rir:a.rir) else { return .rejected }
        return .applied(s.exercises[i].prescription.rest)
    }
}

struct Advice: Equatable {
    var title: String
    var detail: String
    var suggested: Double? = nil
    var kind = "neutral"
}
enum Coach {
    static func generate(_ p: Profile) -> [Routine] {
        guard p.eligible else { return [] }
        if p.usesTechnogym, let gym = p.gym { return GymCatalog.generate(p,gym:gym) }
        let full = p.equipment == "Academia completa"
        let sets = p.experience == "Treino com regularidade" && p.minutes >= 45 ? 3 : 2
        func routine(_ name: String, _ sub: String, _ ids: [String]) -> Routine {
            let limit = p.minutes <= 30 ? 4 : (p.minutes >= 60 ? 7 : 6)
            return Routine(name:name, subtitle:sub, exercises: ids.prefix(limit).map {
                let e = Catalog.get($0)
                return Prescription(exercise:e, sets:sets, lower: e.pattern == "core" ? 6 : 8, upper: e.pattern == "core" ? 10 : 12, rest: e.pattern == "core" ? 60 : 90)
            })
        }
        if p.days == 4 {
            return [routine("A · Superiores", "Peito, costas, ombros e braços", full ? ["chest","row","pulldown","shoulder","curl","triceps"] : ["dbpress","dbrow","dbshoulder","lateral","curl","dbtriceps"]),
                    routine("B · Inferiores", "Pernas, glúteos e abdômen", full ? ["legpress","curlleg","hip","calf","deadbug"] : ["goblet","rdl","bridge","calf","deadbug"]),
                    routine("C · Superiores", "Segunda sessão de superiores", full ? ["row","chest","shoulder","pulldown","triceps","curl"] : ["dbrow","dbpress","lateral","dbshoulder","dbtriceps","curl"]),
                    routine("D · Inferiores", "Segunda sessão de inferiores", full ? ["legpress","hip","curlleg","calf","bird"] : ["goblet","bridge","rdl","calf","bird"])]
        }
        let a = routine("A · Corpo inteiro", "Base de força e consistência", full ? ["legpress","chest","row","curlleg","shoulder","deadbug","calf"] : ["goblet","dbpress","dbrow","bridge","dbshoulder","deadbug","calf"])
        let b = routine("B · Corpo inteiro", "Movimentos complementares", full ? ["hip","pulldown","chest","legpress","lateral","bird","calf"] : ["bridge","dbrow","inclinepush","goblet","lateral","bird","calf"])
        return p.days == 3 ? [a,b,routine("C · Corpo inteiro", "Consolidar a técnica", full ? ["legpress","row","chest","curlleg","lateral","deadbug","calf"] : ["goblet","dbrow","dbpress","bridge","lateral","deadbug","calf"])] : [a,b]
    }
    static func next(_ data: AppData) -> Routine? {
        guard !data.routines.isEmpty else { return nil }
        let last = data.sessions.sorted { $0.started > $1.started }.first
        guard let id = last?.routineID, let i = data.routines.firstIndex(where: { $0.id == id }) else { return data.routines[0] }
        return data.routines[(i + 1) % data.routines.count]
    }
    static func records(_ id: String, _ sessions: [Session]) -> [(Session, ExerciseRecord)] {
        sessions.filter { $0.ended != nil }.sorted { $0.started > $1.started }.compactMap { s in
            guard let e = s.exercises.first(where: { $0.prescription.exercise.id == id }) else { return nil }; return (s,e)
        }
    }
    static func advice(_ p: Prescription, data: AppData, checkIn: CheckIn = CheckIn(), now: Date = Date()) -> Advice {
        guard data.profile.eligible else { return Advice(title:"Revisão individual", detail:"Não recomendo carga automaticamente com restrições ou avaliação incompleta. Use uma ficha orientada por um profissional.",kind:"caution") }
        if checkIn.alarm { return Advice(title:"Interrompa o treino", detail:"Dor no peito, desmaio ou falta de ar incomum exigem avaliação urgente. Não inicie exercício.",kind:"stop") }
        if checkIn.pain { return Advice(title:"Não treine com dor", detail:"Interrompa o movimento doloroso e procure avaliação antes de retomar.",kind:"stop") }
        if checkIn.light { return Advice(title:"Hoje, sem progressão", detail:"Seu relato de sono ou disposição sugere priorizar recuperação. Se treinar, use uma sessão mais curta e confortável.",kind:"caution") }
        let history = records(p.exercise.id, data.sessions)
        guard let latest = history.first else { return Advice(title:"Encontrar sua carga", detail:"Comece leve. Escolha uma carga que permita a faixa de repetições com técnica estável e cerca de 2–3 repetições de sobra. Não há carga inicial calculada pelo seu peso.") }
        if latest.1.pain { return Advice(title:"Dor registrada", detail:"O último registro inclui dor. Avalie o movimento com um profissional antes de voltar a executá-lo.",kind:"stop") }
        let last = latest.1.sets.filter { $0.done && $0.valid }.compactMap(\.load).last
        if now.timeIntervalSince(latest.0.started) > 14*86400 { return Advice(title:"Retomada gradual", detail:"Faz mais de 14 dias desde este exercício. Reavalie uma carga confortável; não retome automaticamente a progressão.",kind:"caution") }
        guard history.count >= 2 else { return Advice(title:"Criando uma referência", detail:"Registre pelo menos duas sessões completas e o esforço de cada série antes de considerar aumento de carga.",suggested:last) }
        let pair = Array(history.prefix(2))
        let spaced = abs(pair[0].0.started.timeIntervalSince(pair[1].0.started)) >= 24*3600
        let good = spaced && pair.allSatisfy { s,e in
            !e.pain && !s.checkIn.pain && !s.checkIn.alarm && !s.checkIn.light && e.complete && e.prescription.sets == p.sets && e.prescription.upper == p.upper && e.sets.allSatisfy { ($0.reps ?? 0) >= p.upper && ($0.rir ?? -1) >= 2 }
        }
        let loads = pair.flatMap { $0.1.sets.compactMap(\.load) }
        if good, p.increment == 0 {
            return Advice(title:"Confirme o incremento do aparelho",detail:"Você consolidou as repetições. Em Ajustar exercício, informe o menor aumento disponível nesta máquina antes de eu sugerir uma nova carga.",suggested:last)
        }
        if good, let load = loads.first, load > 0, loads.allSatisfy({ abs($0-load) < 0.01 }), p.increment > 0 {
            let candidate = load + p.increment
            if candidate / load <= 1.05 {
                return Advice(title:"Pode experimentar um avanço", detail:"Duas sessões completas no topo da faixa, com pelo menos 2 repetições de sobra e sem dor. Experimente o menor incremento cadastrado e reavalie a técnica.",suggested:candidate,kind:"increase")
            }
            return Advice(title:"Consolide as repetições", detail:"O incremento cadastrado supera 5% da carga. Mantenha a carga ou ajuste o menor incremento disponível na ficha.",suggested:load)
        }
        let hard = latest.1.sets.contains { $0.done && (($0.reps ?? 0) < p.lower || $0.rir == 0) }
        return Advice(title:hard ? "Reavalie a carga" : "Mantenha e consolide", detail:hard ? "Houve série abaixo da faixa ou sem repetições de sobra. Considere uma carga mais confortável e priorize a execução." : "Consolide a faixa de repetições e registre o esforço. Ainda não há dois registros completos que sustentem aumentar a carga.",suggested: hard ? nil : last,kind:hard ? "caution" : "neutral")
    }
    static func makeSession(_ r: Routine, data: AppData, checkIn: CheckIn) -> Session {
        Session(routineID:r.id,name:r.name,checkIn:checkIn,exercises:r.exercises.map { p in
            var prescription = p
            if checkIn.light { prescription.sets = max(1,p.sets-1) }
            // Carry past load as reference, never silently apply a recommended increase.
            let previous = records(p.exercise.id,data.sessions).first
            let reusable = previous.map { !$0.1.pain && !$0.0.checkIn.pain && !$0.0.checkIn.alarm && Date().timeIntervalSince($0.0.started) <= 14*86400 } ?? false
            let prior = p.exercise.equipment == "Peso corporal" ? 0 : (reusable ? previous?.1.sets.last(where: { $0.done && $0.valid })?.load : nil)
            return ExerciseRecord(prescription:prescription,sets:(0..<prescription.sets).map { _ in SetRecord(load:prior) })
        })
    }
    static func summary(_ d: AppData, now: Date = Date()) -> Advice {
        if !d.profile.eligible { return Advice(title:"Vamos personalizar com cuidado", detail:"Complete sua avaliação. Se houver dor ou restrição, o app permite registrar uma ficha orientada, mas suspende a geração automática.",kind:"caution") }
        guard let s = d.sessions.sorted(by: { $0.started > $1.started }).first else { return Advice(title:"Sua primeira referência", detail:"Comece com uma sessão confortável. Cada série registrada ajuda a orientar as próximas escolhas.") }
        if s.exercises.contains(where: { $0.pain }) || s.checkIn.pain || s.checkIn.alarm { return Advice(title:"Revisar antes de continuar", detail:"Seu último treino contém relato de dor ou mal-estar. Procure orientação antes de retomar o movimento afetado.",kind:"caution") }
        if now.timeIntervalSince(s.ended ?? s.started) < 24*3600 { return Advice(title:"Recuperar também é treinar", detail:"Você treinou há menos de 24 horas. Priorize recuperação; evite repetir uma sessão intensa dos mesmos músculos.") }
        return Advice(title:"Continue de onde parou", detail:"Seu próximo treino é \(next(d)?.name ?? "o da ficha"). A carga depende dos seus registros e da disposição de hoje.")
    }
    static func weeklySessions(_ d: AppData, now: Date = Date(), calendar: Calendar = .current) -> Int {
        let start = calendar.dateInterval(of:.weekOfYear,for:now)?.start ?? now
        return d.sessions.filter { $0.started >= start && $0.started <= now && $0.completedSets > 0 }.count
    }
    static func validate(_ d: AppData) -> Bool {
        guard d.profile.gym?.valid ?? true else { return false }
        guard d.schema == 1, (2...4).contains(d.profile.days), [30,45,60].contains(d.profile.minutes), (0...120).contains(d.profile.age), d.sessions.count <= 20000, d.routines.count <= 30 else { return false }
        guard Set(d.routines.map(\.id)).count == d.routines.count, Set(d.sessions.map(\.id)).count == d.sessions.count, Set(d.measurements.map(\.id)).count == d.measurements.count else { return false }
        let routinesValid = d.routines.allSatisfy { r in r.exercises.count <= 30 && r.exercises.allSatisfy { p in (1...8).contains(p.sets) && (1...50).contains(p.lower) && (p.lower...50).contains(p.upper) && (15...600).contains(p.rest) && p.increment.isFinite && (0...20).contains(p.increment) } }
        let sessions = d.sessions + (d.active.map { [$0] } ?? [])
        return routinesValid && sessions.allSatisfy { s in s.exercises.count <= 30 && s.exercises.allSatisfy { e in e.sets.count <= 8 && e.sets.allSatisfy { !$0.done || $0.valid } } } && d.measurements.allSatisfy { $0.weight.isFinite && (20...350).contains($0.weight) && ($0.waist == nil || (30...250).contains($0.waist!)) }
    }
}
