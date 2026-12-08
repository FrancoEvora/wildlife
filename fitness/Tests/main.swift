import Foundation

var checks = 0
func check(_ condition: @autoclosure ()->Bool, _ message: String) { checks += 1; if !condition() { fatalError("FAIL: \(message)") }; print("PASS: \(message)") }
var profile = Profile(name:"Teste",age:40,days:3,minutes:45,restriction:"Não",ready:true,screeningAlarm:"Não")
var data = AppData(profile:profile)
let plans = Coach.generate(profile)
check(plans.count == 3,"3 sessões com distribuição superior/inferior/corpo inteiro")
check(plans.allSatisfy { !$0.exercises.isEmpty && $0.exercises.allSatisfy { $0.sets == 2 } },"volume inicial conservador")
profile.days = 4
check(Coach.generate(profile).count == 4,"4 sessões superiores/inferiores")
profile.equipment = "Halteres e banco"
check(Coach.generate(profile).flatMap(\.exercises).allSatisfy { $0.exercise.equipment != "Máquina" },"disponibilidade de equipamento respeitada")
profile.restriction = "Sim"
check(Coach.generate(profile).isEmpty,"restrição impede geração automática")
profile.restriction = "Não informado"
check(Coach.generate(profile).isEmpty,"avaliação incompleta não gera ficha")
data.routines = plans
let p = plans[0].exercises[0]
check(Coach.advice(p,data:data).suggested == nil,"sem carga inicial inventada")
func sample(_ daysAgo: Double) -> Session {
    var s = Coach.makeSession(plans[0],data:data,checkIn:CheckIn())
    s.started = Date().addingTimeInterval(-daysAgo*86400); s.ended = s.started.addingTimeInterval(2400)
    for i in s.exercises.indices { for j in s.exercises[i].sets.indices { s.exercises[i].sets[j] = SetRecord(load:40,reps:12,rir:2,done:true) } }
    return s
}
data.sessions = [sample(5),sample(2)]
check(Coach.advice(p,data:data).suggested == 41 && Coach.advice(p,data:data).kind == "increase","duas sessões consistentes permitem pequeno incremento")
data.sessions[0].started = data.sessions[1].started.addingTimeInterval(-60)
check(Coach.advice(p,data:data).kind != "increase","duas sessões no mesmo dia não habilitam progressão")
data.sessions[0].started = Date().addingTimeInterval(-5*86400)
data.sessions[1].exercises[0].sets[0].rir = nil
check(Coach.advice(p,data:data).kind != "increase","esforço desconhecido impede progressão")
data.sessions[1].exercises[0].sets[0].rir = 2
data.sessions[1].exercises[0].sets[0].done = false
check(Coach.advice(p,data:data).kind != "increase","sessão incompleta impede progressão")
data.sessions[1].exercises[0].sets[0].done = true
data.sessions[1].exercises[0].pain = true
check(Coach.advice(p,data:data).kind == "stop","dor bloqueia recomendação")
data.sessions[1].exercises[0].pain = false
check(Coach.advice(p,data:data,checkIn:CheckIn(energy:1)).kind != "increase","fadiga não permite progressão")
check(Coach.advice(p,data:data,checkIn:CheckIn(alarm:true)).kind == "stop","sintomas de alerta interrompem orientação")
var high = p; high.increment = 10
check(Coach.advice(high,data:data).kind != "increase","incremento excessivo é rejeitado")
data.sessions[1].started = Date().addingTimeInterval(-20*86400)
data.sessions[0].started = Date().addingTimeInterval(-22*86400)
check(Coach.advice(p,data:data).kind == "caution","retorno após pausa não progride automaticamente")
data.sessions = [sample(5),sample(2)]
let active = Coach.makeSession(plans[0],data:data,checkIn:CheckIn())
check(active.exercises[0].sets[0].load == 40,"sugestão não é aplicada sem escolha")
let light = Coach.makeSession(plans[0],data:data,checkIn:CheckIn(energy:1))
check(light.exercises[0].sets.count == 1,"sessão leve reduz volume")
check(Coach.next(data)?.id == plans[1].id,"rotação avança pelo histórico")
check(SetRecord(load:-1,reps:10,done:true).valid == false,"carga negativa rejeitada")
check(SetRecord(load:0,reps:10,done:true).valid,"peso corporal aceita zero kg")
check(SetRecord(load:20,reps:0,done:true).valid == false,"zero repetições rejeitado")
data.active = active
let bytes = try JSONEncoder().encode(data)
let restored = try JSONDecoder().decode(AppData.self,from:bytes)
check(restored == data && Coach.validate(restored),"backup preserva ficha, histórico e sessão ativa")
var malformed = data; malformed.schema = 2
check(!Coach.validate(malformed),"versão de backup desconhecida rejeitada")
malformed = data; malformed.routines[0].exercises[0].sets = 0
check(!Coach.validate(malformed),"ficha inválida rejeitada")
var watchData = data
watchData.active = Coach.makeSession(plans[0],data:data,checkIn:CheckIn())
let s = watchData.active!
var action = WatchSetAction(sessionID:s.id,exerciseID:s.exercises[0].id,setID:s.exercises[0].sets[0].id,load:40,reps:10,rir:2)
check(watchData.recordFromWatch(action) == .applied(90),"Watch registra série da sessão correta")
check(watchData.recordFromWatch(action) == .alreadySaved,"comando repetido do Watch não duplica série")
check(watchData.active!.completedSets == 1,"uma única série é contabilizada")
action.sessionID = UUID()
check(watchData.recordFromWatch(action) == .rejected,"comando de sessão antiga é rejeitado")
action.sessionID = s.id; action.setID = s.exercises[0].sets[1].id; action.load = -2
check(watchData.recordFromWatch(action) == .rejected,"Watch não aceita carga inválida")
action.load = 40; watchData.active?.exercises[0].pain = true
check(watchData.recordFromWatch(action) == .rejected,"Watch respeita dor registrada no iPhone")
let snap = WatchSnapshot(sessionID:s.id,exerciseID:s.exercises[0].id,setID:s.exercises[0].sets[0].id)
let snapRoundTrip = try JSONDecoder().decode(WatchSnapshot.self,from:JSONEncoder().encode(snap))
check(snapRoundTrip.sessionID == s.id,"protocolo do Watch preserva identificadores")
var assessed = Profile(name:"Teste",age:40,days:3,minutes:45,restriction:"Não",ready:true,screeningAlarm:"Não")
check(assessed.assessmentComplete && assessed.eligible,"avaliação completa habilita ficha")
assessed.screeningAlarm = "Sim"
check(Coach.generate(assessed).isEmpty,"alertas recentes suspendem ficha automática")
assessed.screeningAlarm = nil
check(!assessed.assessmentComplete && Coach.generate(assessed).isEmpty,"pergunta de sintomas exige resposta")
let legacy = try JSONSerialization.jsonObject(with:JSONEncoder().encode(assessed)) as! [String:Any]
let migrated = try JSONDecoder().decode(Profile.self,from:JSONSerialization.data(withJSONObject:legacy))
check(migrated.name == assessed.name && migrated.screeningAlarm == nil,"perfil antigo continua legível para nova avaliação")
assessed.screeningAlarm = "Não"; assessed.experience = "Treino com regularidade"
check(Coach.generate(assessed).allSatisfy { $0.exercises.allSatisfy { $0.sets == 3 } },"experiência muda séries da ficha pronta")
assessed.minutes = 30
check(Coach.generate(assessed).allSatisfy { $0.exercises.count == 4 && $0.exercises.allSatisfy { $0.sets == 2 } },"tempo reduz ficha para quatro exercícios")
assessed.days = 2
check(Coach.generate(assessed).count == 2 && assessed.weeklyOutline.contains("Quinta"),"duas sessões têm sequência semanal pronta")
var fresh = AppData(profile:Profile(name:"Teste",age:40,restriction:"Não",ready:true,screeningAlarm:"Não"))
fresh.routines = Coach.generate(fresh.profile)
fresh.active = Coach.makeSession(fresh.routines[0],data:fresh,checkIn:CheckIn())
check(fresh.active!.exercises.allSatisfy { $0.sets.allSatisfy { $0.reps == nil && !$0.done } },"metas não viram desempenho realizado")
check(fresh.active!.exercises[0].prescription.targetReps == 8 && fresh.active!.completedSets == 0,"primeiro passo tem meta definida e zero séries falsas")
check(fresh.active!.exercises[0].sets[0].load == nil,"primeira carga externa exige referência real")
check(fresh.active!.exercises.last!.sets[0].load == 0,"exercício corporal começa sem carga adicional")
let initialExercise = fresh.active!.exercises[0]
let firstSetID = initialExercise.sets[0].id
check(fresh.recordGuidedSet(exerciseID:initialExercise.id,setID:firstSetID,load:20,reps:8,rir:nil),"confirmação registra a série realizada")
check(fresh.active!.completedSets == 1 && fresh.active!.exercises[0].sets[1].load == 20 && fresh.active!.exercises[0].sets[1].reps == nil,"carga passa à próxima série sem fabricar repetições")
check(!fresh.recordGuidedSet(exerciseID:initialExercise.id,setID:firstSetID,load:20,reps:8,rir:nil),"duplo toque não registra outra série")
check(fresh.active!.nextExerciseIndex == 0,"segunda série mantém o mesmo exercício")
check(fresh.recordGuidedSet(exerciseID:initialExercise.id,setID:initialExercise.sets[1].id,load:20,reps:8,rir:2) && fresh.active!.nextExerciseIndex == 1,"sequência avança após todas as séries do exercício")
let resumed = try JSONDecoder().decode(AppData.self,from:JSONEncoder().encode(fresh))
check(resumed.active!.completedSets == 2 && resumed.active!.nextExerciseIndex == 1,"retomada preserva o próximo passo e as séries")
fresh.active!.exercises[1].pain = true
let painful = fresh.active!.exercises[1]
check(!fresh.recordGuidedSet(exerciseID:painful.id,setID:painful.sets[0].id,load:20,reps:8,rir:2),"modo guiado bloqueia registro sobre dor")
check(fresh.active!.nextExerciseIndex == 2,"movimento interrompido não é sugerido novamente")
var legacySession = Coach.makeSession(plans[0],data:AppData(),checkIn:CheckIn())
legacySession.exercises[0].sets = (0..<2).map { _ in SetRecord() }
check(legacySession.exercises[0].prescription.targetReps == 8 && legacySession.nextExerciseIndex == 0,"sessão antiga vazia ganha orientação sem apagar dados")
var paused = data
paused.sessions = [sample(20)]
check(Coach.makeSession(plans[0],data:paused,checkIn:CheckIn()).exercises[0].sets[0].load == nil,"não reaplica carga antiga após pausa prolongada")
paused.sessions = [sample(2)]; paused.sessions[0].exercises[0].pain = true
check(Coach.makeSession(plans[0],data:paused,checkIn:CheckIn()).exercises[0].sets[0].load == nil,"não reaplica referência de exercício com dor")
let pulseNow = Date(timeIntervalSince1970:1_800_000_000)
let healthFresh = PulseReading(bpm:82,date:pulseNow.addingTimeInterval(-10),source:"Apple Watch",origin:.health)
let healthOld = PulseReading(bpm:90,date:pulseNow.addingTimeInterval(-600),source:"Apple Watch",origin:.health)
let pulseLive = PulseReading(bpm:110,date:pulseNow.addingTimeInterval(-5),source:"Ritmo no Watch",origin:.live)
let pulseStopped = PulseReading(bpm:110,date:pulseNow.addingTimeInterval(-31),source:"Ritmo no Watch",origin:.live)
check(!healthFresh.isLive(at:pulseNow),"Saúde recém-sincronizado nunca é rotulado ao vivo")
check(healthOld.status(at:pulseNow).contains("desatualizada"),"medição antiga tem aviso de desatualização")
check(PulseReading.displayed(live:pulseLive,health:healthFresh,now:pulseNow) == pulseLive,"transmissão recente tem prioridade")
check(PulseReading.displayed(live:pulseStopped,health:healthFresh,now:pulseNow) == healthFresh,"transmissão interrompida retorna ao registro do Saúde")
check(PulseReading.displayed(live:pulseStopped,health:nil,now:pulseNow) == nil,"não mantém bpm congelados como se fossem atuais")
check(PulseReading.displayed(live:nil,health:nil,now:pulseNow) == nil,"ausência de dados não fabrica zero bpm")
let zeroPulse = PulseReading(bpm:0,date:pulseNow,source:"Saúde",origin:.health)
check(PulseReading.displayed(live:nil,health:zeroPulse,now:pulseNow) == nil,"zero inválido não é exibido como leitura")
let futurePulse = PulseReading(bpm:80,date:pulseNow.addingTimeInterval(60),source:"Saúde",origin:.health)
check(PulseReading.displayed(live:nil,health:futurePulse,now:pulseNow) == nil,"medição futura inválida é rejeitada")
check(PulseReading.displayed(live:nil,health:healthOld,now:pulseNow)?.date == healthOld.date,"atualizar consulta preserva o horário original da medição")
check(PulseReading.displayed(live:nil,health:healthFresh,now:pulseNow)?.source == "Apple Watch","origem do registro preservada")
check(!PulseReading(bpm:Double.nan,date:pulseNow,source:"Saúde",origin:.health).valid,"valor não finito é rejeitado")
check(PulseReading.fromWatch(bpm:100,timestamp:nil,now:pulseNow) == nil,"transmissão sem horário de medição não finge dado ao vivo")
let delayed = PulseReading.fromWatch(bpm:100,timestamp:pulseNow.addingTimeInterval(-120).timeIntervalSince1970,now:pulseNow)
check(delayed != nil && !delayed!.isLive(at:pulseNow),"reenvio de amostra antiga não renova sua validade")
let photographed = GymEquipment()
check(photographed.machines == ["tg-chest-incline"] && !photographed.dumbbells && !photographed.bench,"foto confirma somente Chest Incline, sem inventar acessórios")
check(!photographed.readyForPlan && photographed.missingGroups.count == 2,"uma máquina de peito não libera ficha completa")
var gymProfile = Profile(name:"Teste",age:40,restriction:"Não",ready:true,screeningAlarm:"Não")
gymProfile.equipment = GymEquipment.label; gymProfile.gym = photographed
check(Coach.generate(gymProfile).isEmpty,"inventário incompleto não gera treino desequilibrado")
gymProfile.gym = GymEquipment(machines:["tg-chest-incline","tg-legpress","tg-row"])
let minimalGymPlans = Coach.generate(gymProfile)
check(minimalGymPlans.count == 3,"três aparelhos confirmados permitem ficha semanal completa")
let allowedGymIDs = GymCatalog.availableIDs(gymProfile.gym!)
check(minimalGymPlans.flatMap(\.exercises).allSatisfy { allowedGymIDs.contains($0.exercise.id) },"ficha usa somente aparelhos e recursos confirmados")
check(minimalGymPlans.allSatisfy { Set($0.exercises.map { $0.exercise.id }).count == $0.exercises.count },"alternativas não duplicam aparelho dentro da sessão")
check(minimalGymPlans.filter { $0.exercises.contains { $0.exercise.id == "tg-chest-incline" } }.count == 2,"Chest Incline confirmado aparece duas vezes na semana de três sessões")
check(minimalGymPlans.flatMap(\.exercises).allSatisfy { $0.exercise.equipment != "Halteres" },"halteres não confirmados ficam fora da ficha")
check(!Catalog.available(for:gymProfile).contains { $0.id == "tg-lat" || $0.id == "chest" },"catálogo filtrado não sugere aparelho desconhecido nem variante genérica")
check(Catalog.alternatives(Catalog.get("tg-chest-incline"),profile:gymProfile).isEmpty,"troca equivalente respeita inventário")
var fullGym = GymEquipment(machines:GymCatalog.exercises.map(\.id),dumbbells:true,bench:true)
gymProfile.gym = fullGym
check(Catalog.alternatives(Catalog.get("tg-chest-incline"),profile:gymProfile).contains { $0.id == "tg-chest" },"Chest Press vira alternativa somente quando confirmado")
check(Catalog.get("tg-legcurl").name.contains("sentada") && Catalog.get("tg-legcurl").illustrationID == "tg-legcurl","flexora sentada tem identidade e ilustração próprias")
var everyScheduleValid = true
for days in 2...4 { for minutes in [30,45,60] {
    gymProfile.days = days; gymProfile.minutes = minutes
    let routines = Coach.generate(gymProfile)
    everyScheduleValid = everyScheduleValid && routines.count == days && routines.allSatisfy { !$0.exercises.isEmpty && $0.exercises.count <= (minutes == 30 ? 4 : (minutes == 45 ? 6 : 7)) }
} }
check(everyScheduleValid,"Technogym respeita todas as combinações de dias e duração")
gymProfile.restriction = "Sim"
check(Coach.generate(gymProfile).isEmpty,"equipamento confirmado não contorna restrição de saúde")
gymProfile.restriction = "Não"; gymProfile.screeningAlarm = "Sim"
check(Coach.generate(gymProfile).isEmpty,"equipamento confirmado não contorna sintomas de alerta")
gymProfile.screeningAlarm = "Não"
var gymData = data; gymData.profile = gymProfile
let machineSession = Coach.makeSession(minimalGymPlans[1],data:gymData,checkIn:CheckIn())
check(machineSession.exercises.first { $0.prescription.exercise.id == "tg-legpress" }!.sets.allSatisfy { $0.load == nil },"carga do leg press genérico não migra para outra máquina")
check(Coach.advice(Prescription(exercise:Catalog.get("tg-legpress")),data:gymData).suggested == nil,"histórico genérico não recomenda peso na Selection")
let gymRestored = try JSONDecoder().decode(AppData.self,from:JSONEncoder().encode(gymData))
check(gymRestored == gymData && Coach.validate(gymRestored),"backup preserva inventário e histórico anterior")
var oldJSON = try JSONSerialization.jsonObject(with:JSONEncoder().encode(gymProfile)) as! [String:Any]
oldJSON.removeValue(forKey:"gym"); oldJSON["equipment"] = "Academia completa"
let oldProfile = try JSONDecoder().decode(Profile.self,from:JSONSerialization.data(withJSONObject:oldJSON))
check(oldProfile.gym == nil && oldProfile.eligible,"perfil da versão 1.3 continua válido sem inventário")
fullGym.machines.append("inexistente"); gymData.profile.gym = fullGym
check(!Coach.validate(gymData),"backup com aparelho desconhecido é rejeitado")
let duplicates = GymEquipment(machines:["tg-chest-incline","tg-chest-incline","tg-legpress","tg-row"])
check(!duplicates.valid,"inventário duplicado é rejeitado")
check(minimalGymPlans.flatMap(\.exercises).filter { $0.exercise.isTechnogym }.allSatisfy { $0.increment == 0 },"incremento de torre de pesos não é inventado")
var tgPrescription = minimalGymPlans[0].exercises[0]
var progressionData = AppData(profile:gymProfile)
progressionData.sessions = [2.0,4.0].map { days in
    Session(routineID:UUID(),name:"Concluído",started:Date().addingTimeInterval(-days*86400),ended:Date().addingTimeInterval(-days*86400+1800),exercises:[ExerciseRecord(prescription:tgPrescription,sets:[SetRecord(load:40,reps:12,rir:3,done:true),SetRecord(load:40,reps:12,rir:3,done:true)])])
}
check(Coach.advice(tgPrescription,data:progressionData).kind != "increase","sem incremento confirmado não recomenda aumento mesmo com bom histórico")
tgPrescription.increment = 1
check(Coach.advice(tgPrescription,data:progressionData).suggested == 41,"incremento confirmado habilita regra existente de progressão")

var mixed = Profile(name:"Teste",age:40,restriction:"Não",ready:true,screeningAlarm:"Não")
mixed.equipment = GymEquipment.label; mixed.gym = GymEquipment(machines:GymCatalog.exercises.map(\.id),dumbbells:true,bench:true)
let split = Coach.generate(mixed)
check(split.map(\.name) == ["A · Superiores","B · Inferiores","C · Corpo inteiro"],"três dias têm funções distintas, sem três fichas de corpo inteiro")
let legPatterns: Set<String> = ["agachar","quadril","flexionar","estender","panturrilha"]
check(split[0].exercises.allSatisfy { !legPatterns.contains($0.exercise.pattern) },"dia de superiores não repete pernas")
check(split[1].exercises.allSatisfy { legPatterns.contains($0.exercise.pattern) || $0.exercise.pattern == "core" },"dia de inferiores não repete peito e costas")
check(split[2].exercises.contains { legPatterns.contains($0.exercise.pattern) } && split[2].exercises.contains { $0.exercise.pattern == "empurrar" },"corpo inteiro oferece segunda exposição semanal")
check(split[0].exercises.first?.exercise.id != split[2].exercises.first?.exercise.id && split[0].exercises.first?.upper != split[2].exercises.first?.upper,"sessão C muda ênfase e prescrição, não apenas o título")
var allInventories = true
for mask in 0..<(1 << GymCatalog.exercises.count) {
    let ids = GymCatalog.exercises.enumerated().filter { mask & (1 << $0.offset) != 0 }.map { $0.element.id }
    mixed.gym = GymEquipment(machines:ids)
    guard mixed.gym!.readyForPlan else { continue }
    for days in 2...4 {
        mixed.days = days
        let generated = Coach.generate(mixed)
        let signatures = generated.map { r in r.exercises.map { "\($0.exercise.id):\($0.sets):\($0.lower):\($0.upper)" }.sorted().joined(separator:"|") }
        let allowed = GymCatalog.availableIDs(mixed.gym!)
        allInventories = allInventories && generated.count == days && Set(signatures).count == days && generated.allSatisfy { !$0.exercises.isEmpty && Set($0.exercises.map { $0.exercise.id }).count == $0.exercises.count && $0.exercises.allSatisfy { allowed.contains($0.exercise.id) } }
    }
}
check(allInventories,"todos os inventários válidos produzem sessões distintas, sem máquinas inventadas ou duplicadas")
mixed.days = 3; mixed.minutes = 45; mixed.gym = GymEquipment(machines:["tg-chest-incline","tg-legpress","tg-row"])
mixed.cardio = CardioPreferences(activities:[.bike,.walk])
let combined = Coach.generate(mixed)
check(combined.allSatisfy { $0.cardio != nil } && combined[0].cardio?.activity == .bike && combined[1].cardio?.activity == .walk,"aeróbicos alternam somente atividades confirmadas")
check(combined.allSatisfy { ($0.cardio?.minutes ?? 0) == 10 && $0.cardio!.easy },"início de aeróbicos é curto e leve")
var longerCombined = mixed; longerCombined.minutes = 60; longerCombined.experience = "Treino com regularidade"; longerCombined.cardio?.regular = true
check(Coach.generate(longerCombined).allSatisfy { $0.exercises.count <= 5 && $0.cardio?.minutes == 20 },"sessão longa com três séries reserva preparação e vinte minutos de aeróbico")
check(CardioCoach.separatePlans(mixed).isEmpty,"aeróbico após força não acrescenta dias sem escolha")
mixed.minutes = 30
check(Coach.generate(mixed).allSatisfy { $0.exercises.count <= 3 && $0.cardio?.minutes == 10 },"trinta minutos reservam tempo para força e aeróbico")
mixed.cardio?.placement = .separate
check(Coach.generate(mixed).allSatisfy { $0.cardio == nil } && CardioCoach.separatePlans(mixed).count == 2,"dias separados não duplicam aeróbico após força")
check(mixed.weeklyOutline.contains("terça e sábado"),"aeróbicos separados entram na semana com recuperação")
mixed.cardio?.activities = []
check(!mixed.assessmentComplete && Coach.generate(mixed).isEmpty && CardioCoach.separatePlans(mixed).isEmpty,"atividade não confirmada bloqueia geração incompleta")
mixed.cardio = CardioPreferences(activities:[.bike])
let bike = CardioCoach.prescription(mixed,index:0,separate:false)!
check(bike.warmup + bike.mainMinutes + bike.cooldown == bike.minutes,"fases somam o tempo total do aeróbico")
check(bike.phase(at:0).contains("Aquecimento") && bike.phase(at:180).contains("Parte principal") && bike.phase(at:480).contains("Desaceleração"),"cronômetro muda a orientação na fase correta")
let moment = Date(timeIntervalSince1970:1_800_000_000)
var cardioData = AppData(profile:mixed,routines:Coach.generate(mixed))
check(!cardioData.beginCardio(bike,check:CheckIn(pain:true),now:moment) && !cardioData.beginCardio(bike,check:CheckIn(alarm:true),now:moment),"dor e sintomas impedem iniciar aeróbico")
var unconfirmed = bike; unconfirmed.activity = .elliptical
check(!cardioData.beginCardio(unconfirmed,check:CheckIn(),now:moment),"não inicia aparelho aeróbico não confirmado")
check(cardioData.beginCardio(bike,check:CheckIn(),now:moment),"atividade confirmada inicia registro separado")
check(!cardioData.beginCardio(bike,check:CheckIn(),now:moment),"não inicia dois cronômetros simultâneos")
cardioData.activeCardio?.pause(at:moment.addingTimeInterval(60))
check(cardioData.activeCardio?.elapsed(at:moment.addingTimeInterval(180)) == 60,"pausa não soma tempo parado")
cardioData.activeCardio?.resume(at:moment.addingTimeInterval(180))
let cardioRestored = try JSONDecoder().decode(AppData.self,from:JSONEncoder().encode(cardioData))
check(cardioRestored == cardioData && Coach.validate(cardioRestored) && cardioRestored.activeCardio?.elapsed(at:moment.addingTimeInterval(240)) == 120,"backup e retomada preservam tempo ativo sem contar a pausa")
check(!cardioData.finishCardio(effort:11,note:"",now:moment.addingTimeInterval(240)),"esforço fora da escala é rejeitado")
check(!cardioData.finishCardio(effort:3,note:"",actualSeconds:300,now:moment.addingTimeInterval(240)),"correção de duração não inventa minutos além do cronômetro")
check(cardioData.finishCardio(effort:3,note:"Confortável",actualSeconds:100,now:moment.addingTimeInterval(240)),"tempo real corrigido e esforço ficam no histórico")
check(cardioData.cardioSessions?.first?.accumulated == 100 && cardioData.sessions.isEmpty && cardioData.activeCardio == nil,"minutos reais não viram meta cumprida nem sessão de força")
check(CardioCoach.weeklySeconds(cardioData,now:moment.addingTimeInterval(300)) == 100,"resumo semanal usa tempo realizado")
check(!cardioData.finishCardio(effort:3,note:"",now:moment.addingTimeInterval(300)),"salvar duas vezes não duplica atividade")
cardioData.active = Coach.makeSession(cardioData.routines[0],data:cardioData,checkIn:CheckIn())
check(!cardioData.beginCardio(bike,check:CheckIn(),now:moment),"musculação ativa impede segundo treino simultâneo")
cardioData.active = nil
check(cardioData.beginCardio(bike,check:CheckIn(energy:1),now:moment) && cardioData.activeCardio!.plan.easy && cardioData.activeCardio!.plan.minutes <= 10,"baixa disposição reduz o aeróbico")
cardioData.activeCardio?.pause(at:moment.addingTimeInterval(15)); cardioData.activeCardio?.discomfort = true
cardioData.activeCardio?.resume(at:moment.addingTimeInterval(30))
check(cardioData.activeCardio?.runningSince == nil,"dor impede retomar cronômetro para cumprir meta")
var oldDataJSON = try JSONSerialization.jsonObject(with:JSONEncoder().encode(data)) as! [String:Any]
for key in ["planRevision","cardioSessions","activeCardio","pendingCardio"] { oldDataJSON.removeValue(forKey:key) }
var oldProfileJSON = oldDataJSON["profile"] as! [String:Any]; oldProfileJSON.removeValue(forKey:"cardio"); oldDataJSON["profile"] = oldProfileJSON
let migrated15 = try JSONDecoder().decode(AppData.self,from:JSONSerialization.data(withJSONObject:oldDataJSON))
check(Coach.validate(migrated15) && migrated15.sessions == data.sessions && migrated15.profile.cardio == nil,"atualização preserva histórico da 1.4 sem presumir aeróbicos antigos")
var badCardio = cardioData; badCardio.activeCardio?.accumulated = .nan
check(!Coach.validate(badCardio),"backup rejeita duração não finita")
check(HealthAccessIssue.missingEntitlement("Missing com.apple.developer.healthkit entitlement."),"diagnóstico reconhece exatamente o erro do iPhone")
check(!HealthAccessIssue.missingEntitlement("No data available") && !HealthAccessIssue.missingEntitlement("Authorization denied"),"ausência de dados ou permissão não é confundida com assinatura")
check(Coach.weeklyExplanation(cardioData).contains("A · Superiores") && !Coach.weeklyExplanation(cardioData).contains("3 sessões de corpo inteiro"),"Arisa descreve a ficha real e não a divisão antiga")
check(Coach.cardioExplanation(cardioData).contains("Bike indoor"),"Arisa usa o aeróbico calculado no contexto da orientação")
var restrictedCardio = cardioData; restrictedCardio.profile.restriction = "Sim"
check(Coach.cardioExplanation(restrictedCardio).contains("suspensa"),"chat não usa aeróbico de ficha antiga para contornar nova restrição")
var pendingData = AppData(profile:mixed,routines:Coach.generate(mixed))
pendingData.profile.cardio?.regular = true
let easyPending = CardioPrescription(activity:.bike,minutes:10,easy:true)
pendingData.pendingCardio = easyPending
check(CardioCoach.nextPlan(pendingData) == easyPending,"aeróbico pendente tem prioridade e preserva esforço leve após pernas")
check(Coach.cardioExplanation(pendingData).contains("Leve"),"Arisa e tela de aeróbico orientam a mesma atividade pendente")
pendingData.profile.cardio?.activities.append(.walk)
var alternativePending = CardioCoach.nextPlan(pendingData)!; alternativePending.activity = .walk
check(pendingData.beginCardio(alternativePending,check:CheckIn(),now:moment) && pendingData.finishCardio(effort:3,note:"",now:moment.addingTimeInterval(60)) && pendingData.pendingCardio == nil,"trocar a modalidade e concluir consome a atividade pendente sem duplicar indicação")
print("\(checks) verificações passaram.")

