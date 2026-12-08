import Foundation

enum StrengthPlanner {
    static let revision = 2
    static func generate(_ profile: Profile) -> [Routine] {
        guard profile.eligible else { return [] }
        let allowed = Set(Catalog.available(for:profile).map(\.id))
        let full = profile.equipment == "Academia completa"
        let groups: [String:[String]] = [
            "knee":["tg-legpress",full ? "legpress" : "goblet","goblet"],
            "kneeB":["goblet","tg-legpress","legpress"],
            "push":["tg-chest-incline","chest","dbpress","tg-chest","inclinepush"],
            "pushB":["tg-chest","dbpress","inclinepush","chest","tg-chest-incline"],
            "row":["tg-row","row","dbrow","tg-lat","tg-traction","pulldown"],
            "pull":["tg-lat","tg-traction","pulldown","dbrow","tg-row","row"],
            "hamstrings":["tg-legcurl","curlleg","rdl","bridge"],
            "hinge":["rdl","hip","bridge"], "hip":["hip","bridge"],
            "extension":["tg-legextension"],
            "shoulder":["tg-shoulder","shoulder","dbshoulder","lateral"],
            "lateral":["lateral","tg-shoulder","shoulder","dbshoulder"],
            "triceps":["triceps","dbtriceps"], "biceps":["curl"]
        ]
        let hasCardio = profile.cardio?.enabled == true && profile.cardio?.placement == .afterStrength
        let strengthMinutes = profile.minutes - (hasCardio ? CardioCoach.duration(profile,separate:false) : 0)
        let cap = strengthMinutes <= 20 ? 3 : (strengthMinutes <= 30 ? 4 : (strengthMinutes < 60 ? 6 : 7))
        let sets = profile.experience == "Treino com regularidade" && strengthMinutes >= 35 ? 3 : 2
        // Reserve preparation/transitions; three-set exercises need more time.
        let limit = max(3,min(cap,(strengthMinutes-5)/(sets == 3 ? 7 : 5)))
        func make(_ name: String,_ focus: String,_ slots: [String],index: Int,volumeDay: Bool = false) -> Routine {
            var ids: [String] = []
            for slot in slots {
                if let id = (groups[slot] ?? [slot]).first(where:{ allowed.contains($0) && !ids.contains($0) }) { ids.append(id) }
            }
            let prefix = profile.usesTechnogym ? "Technogym Selection · " : ""
            var routine = Routine(name:name,subtitle:prefix + focus,exercises:ids.prefix(limit).map { id in
                let e = Catalog.get(id)
                let core = e.pattern == "core"
                return Prescription(exercise:e,sets:sets,lower:core ? 6 : (volumeDay ? 10 : 8),upper:core ? 10 : (volumeDay ? 14 : 12),rest:core ? 60 : 90,increment:e.isTechnogym ? 0 : 1)
            })
            if hasCardio { routine.cardio = CardioCoach.prescription(profile,index:index,separate:false,easy:name.contains("Inferiores")) }
            return routine
        }
        if profile.days == 3 {
            return [
                make("A · Superiores","Peito, costas e ombros; pernas recuperam",["push","row","shoulder","triceps","biceps","deadbug"],index:0),
                make("B · Inferiores","Pernas, posteriores, glúteos e abdômen",["knee","hamstrings","hip","calf","bird","extension"],index:1),
                make("C · Corpo inteiro","Segunda exposição semanal; puxada e quadril em destaque",["kneeB","pull","pushB","hinge","lateral","deadbug","calf"],index:2,volumeDay:true)
            ]
        }
        if profile.days == 4 {
            return [
                make("A · Superiores","Empurrar e remar; base de força",["push","row","shoulder","triceps","biceps","deadbug"],index:0),
                make("B · Inferiores","Ênfase em joelhos e posteriores",["knee","hamstrings","calf","deadbug","extension","hip"],index:1),
                make("C · Superiores","Puxada, outra opção de supino e controle",["pull","pushB","lateral","biceps","triceps","bird"],index:2,volumeDay:true),
                make("D · Inferiores","Ênfase em quadril, glúteos e controle",["hinge","kneeB","extension","calf","bird","hamstrings"],index:3,volumeDay:true)
            ]
        }
        return [
            make("A · Corpo inteiro","Ênfase em joelhos, peito e remada",["knee","push","row","hamstrings","shoulder","deadbug","calf"],index:0),
            make("B · Corpo inteiro","Ênfase em quadril, puxada e controle",["hinge","pull","pushB","kneeB","lateral","bird","calf"],index:1,volumeDay:true)
        ]
    }
}

extension Coach {
    static func weeklyExplanation(_ data: AppData) -> String {
        guard !data.routines.isEmpty else { return "Complete a avaliação para montar sua semana de musculação e aeróbicos." }
        let names = data.routines.map(\.name).joined(separator:"; ")
        let update = data.planRevision == StrengthPlanner.revision ? "" : " Para aplicar a nova divisão, use Reorganizar ficha com a Arisa na aba Ficha."
        return "Sua ficha atual: \(names). \(data.profile.weeklyOutline) Respeite os dias de recuperação; se faltar, continue pela próxima sessão, sem dobrar treinos para compensar.\(update)"
    }
    static func cardioExplanation(_ data: AppData) -> String {
        guard data.profile.eligible else { return "A orientação automática de aeróbicos está suspensa. Revise sua avaliação de saúde antes de continuar." }
        guard let plan = next(data)?.cardio ?? CardioCoach.prescription(data.profile,index:(data.cardioSessions ?? []).count,separate:data.profile.cardio?.placement == .separate) else {
            return "Inclua as atividades aeróbicas na avaliação e confirme os aparelhos disponíveis. A geração depende das respostas de saúde; não crio sessões para contornar dor ou restrições."
        }
        return "A atividade sugerida é \(plan.activity.name), por \(plan.minutes) minutos: \(plan.outline). \(plan.intensity). Abra Aeróbicos na aba Hoje e use o cronômetro. Você registrou \(Int(CardioCoach.weeklySeconds(data)/60)) minutos de aeróbicos nesta semana. O app não precisa da pulsação para orientar essa sessão."
    }
}
