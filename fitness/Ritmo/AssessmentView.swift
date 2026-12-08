import SwiftUI
import UIKit

struct ProfileView: View {
    @EnvironmentObject var store: TrainingStore
    @Environment(\.dismiss) var dismiss
    @State var profile: Profile
    @State private var step = 0
    @State private var confirm = false
    @State private var finished = false
    @State private var check = false
    @State private var training = false
    @State private var guide: Exercise? = nil
    @State private var saveFailed = false
    init(initial: Profile, startAt: Int = 0) { var value = initial; if value.cardio == nil { value.cardio = CardioPreferences() }; _profile = State(initialValue:value); _step = State(initialValue:startAt) }
    private var validStep: Bool {
        if step == 0 { return !profile.name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && (18...100).contains(profile.age) }
        if step == 1 { return profile.equipmentReady }
        if step == 2 { return profile.cardioReady }
        return profile.assessmentComplete
    }
    var body: some View {
        NavigationStack {
            Group {
                if finished { result }
                else { questionnaire }
            }
            .navigationTitle(finished ? "Sua ficha com a Arisa" : "Avaliação com a Arisa")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if store.data.profile.ready { ToolbarItem(placement:.cancellationAction) { Button(finished ? "Fechar" : "Cancelar") { dismiss() } } }
                ToolbarItemGroup(placement:.keyboard) { Spacer(); Button("Fechar teclado") { hideKeyboard() }.accessibilityIdentifier("assessment-keyboard-done") }
            }
            .confirmationDialog("Atualizar sua ficha?",isPresented:$confirm,titleVisibility:.visible) {
                Button("Montar nova ficha") { apply() }
            } message: { Text("Se não houver restrições, a Arisa substituirá a ficha atual pelas novas respostas. Seu histórico será preservado. Com restrições, a geração fica suspensa e a ficha existente é mantida para revisão profissional.") }
            .alert("Não foi possível salvar",isPresented:$saveFailed) { Button("Tentar novamente") { apply() }; Button("Voltar",role:.cancel) {} } message: { Text("A avaliação ainda não foi concluída. Confira o armazenamento do iPhone e tente novamente.") }
            .sheet(item:$guide) { ExerciseGuideView(exercise:$0) }
            .sheet(isPresented:$check) {
                if let first = store.data.routines.first { CheckInView(routine:first) { training = true } }
            }
            .fullScreenCover(isPresented:$training) { ActiveWorkoutView() }
        }
    }
    private var questionnaire: some View {
        Form {
            Section {
                VStack(alignment:.leading,spacing:12) {
                    Text("Eu monto. Você treina.").font(.title.bold()).fixedSize(horizontal:false,vertical:true)
                    Text("Responda aqui e eu preparo os exercícios, a ordem, as séries, as repetições e os descansos para você.").foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                    ProgressView(value:Double(step+1),total:4)
                    Text("Etapa \(step+1) de 4 · \(["Seu perfil","Sua rotina","Aeróbicos","Cuidados de saúde"][step])").font(.caption.bold()).foregroundStyle(Style.green)
                }.padding(.vertical,8)
            }
            if step == 0 {
                Section("Sobre você") {
                    TextField("Como quer ser chamado?",text:$profile.name).textContentType(.givenName).accessibilityIdentifier("assessment-name")
                    HStack { Text("Idade"); Spacer(); TextField("Anos",text:Binding(get:{ profile.age == 0 ? "" : String(profile.age) },set:{ profile.age = Int($0.filter(\.isNumber)) ?? 0 })).keyboardType(.numberPad).multilineTextAlignment(.trailing).accessibilityIdentifier("assessment-age") }
                    Picker("Experiência",selection:$profile.experience) { Text("Começando ou retornando").tag("Começando ou retornando"); Text("Treino com regularidade").tag("Treino com regularidade") }
                }
                Section("Seu objetivo") { Text("Ganhar massa muscular e reduzir gordura"); Text("A ficha prioriza treino de força e constância. Resultados também dependem da alimentação e da recuperação.").font(.subheadline).foregroundStyle(.secondary) }
            } else if step == 1 {
                Section("Disponibilidade") {
                    Picker("Dias por semana",selection:$profile.days) { ForEach(2...4,id:\.self) { Text("\($0) dias").tag($0) } }
                    Picker("Tempo por sessão",selection:$profile.minutes) { ForEach([30,45,60],id:\.self) { Text("\($0) minutos").tag($0) } }
                    Picker("Equipamentos",selection:$profile.equipment) { Text("Academia completa").tag("Academia completa"); Text("Halteres e banco").tag("Halteres e banco"); Text(GymEquipment.label).tag(GymEquipment.label) }
                        .onChange(of:profile.equipment) { _,value in if value == GymEquipment.label && profile.gym == nil { profile.gym = GymEquipment() } }
                }
                if profile.usesTechnogym {
                    GymEquipmentFields(gym:Binding(get:{ profile.gym ?? GymEquipment() },set:{ profile.gym = $0 }))
                } else {
                    Section {
                        Button("Usar Technogym Selection das fotos") { profile.equipment = GymEquipment.label; if profile.gym == nil { profile.gym = GymEquipment() } }.accessibilityIdentifier("assessment-technogym")
                    }
                }
                Section { Text("Revise essas escolhas. Vou ajustar a divisão, os exercícios e a quantidade de séries à sua disponibilidade.").foregroundStyle(.secondary) }
            } else if step == 2 {
                CardioPreferenceFields(preferences:Binding(get:{ profile.cardio ?? CardioPreferences() },set:{ profile.cardio = $0 }))
            } else {
                Section {
                    Text("Você tem dor, lesão ou alguma restrição médica para se exercitar?").fixedSize(horizontal:false,vertical:true)
                    answerButtons(value:Binding(get:{profile.restriction},set:{profile.restriction=$0}),prefix:"restriction")
                    if profile.restriction == "Sim" { TextField("O que precisa ser considerado?",text:$profile.restrictionNotes,axis:.vertical) }
                } header: { Text("Dor e restrições") }
                Section {
                    Text("Teve dor no peito, desmaio ou falta de ar incomum recentemente, especialmente durante esforço?").fixedSize(horizontal:false,vertical:true)
                    answerButtons(value:Binding(get:{profile.screeningAlarm ?? "Não informado"},set:{profile.screeningAlarm=$0}),prefix:"alarm")
                    if profile.screeningAlarm == "Sim" { Text("Procure avaliação antes de iniciar os treinos. Se estiver com esses sintomas agora, procure atendimento urgente.").foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true) }
                } header: { Text("Sintomas de alerta") }
                if profile.restriction == "Sim" || profile.screeningAlarm == "Sim" { Section { Text("Vou guardar suas respostas. A ficha automática ficará suspensa até você receber avaliação individual; uma resposta de saúde não será ignorada para liberar exercícios.").foregroundStyle(.orange) } }
            }
            Section {
                Button(step == 3 ? "Arisa, montar minha ficha" : "Continuar") {
                    hideKeyboard()
                    if step < 3 { step += 1 }
                    else if store.data.profile.ready { confirm = true }
                    else { apply() }
                }.font(.headline).disabled(!validStep || (store.data.active != nil || store.data.activeCardio != nil) || store.readFailed).accessibilityIdentifier("assessment-next")
                if step > 0 { Button("Voltar uma etapa") { hideKeyboard(); step -= 1 } }
                if (store.data.active != nil || store.data.activeCardio != nil) { Text("Conclua o treino em andamento antes de atualizar a avaliação.").font(.caption).foregroundStyle(.secondary) }
            }
        }.id(step).scrollDismissesKeyboard(.interactively)
    }
    private func answerButtons(value:Binding<String>,prefix:String) -> some View {
        HStack {
            ForEach(["Não","Sim"],id:\.self) { answer in
                Button { value.wrappedValue = answer } label: {
                    Label(answer,systemImage:value.wrappedValue == answer ? "checkmark.circle.fill" : "circle").frame(maxWidth:.infinity)
                }.buttonStyle(.bordered).tint(value.wrappedValue == answer ? Style.green : .gray).accessibilityIdentifier("\(prefix)-\(answer == "Não" ? "no" : "yes")")
            }
        }
    }
    private var result: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:20) {
                if profile.eligible && !store.data.routines.isEmpty {
                    VStack(alignment:.leading,spacing:12) {
                        Label("Sua ficha está pronta",systemImage:"checkmark.circle.fill").font(.title2.bold()).foregroundStyle(Style.green).accessibilityIdentifier("assessment-ready")
                        Text("\(profile.name), montei seu plano de \(profile.days) dias por semana.").font(.headline)
                        Text(profile.planReason).foregroundStyle(.secondary)
                    }.panel()
                    VStack(alignment:.leading,spacing:10) { Text("Sua semana sugerida").font(.headline); Text(profile.weeklyOutline); Text("Você pode ajustar os dias. Se faltar, continue pela próxima sessão; a sequência acompanha seu histórico.").font(.caption).foregroundStyle(.secondary) }.panel()
                    ForEach(Array(store.data.routines.enumerated()),id:\.element.id) { index,routine in
                        VStack(alignment:.leading,spacing:14) {
                            Text(routine.name).font(.title2.bold())
                            Text(routine.subtitle).foregroundStyle(.secondary)
                            ForEach(Array(routine.exercises.enumerated()),id:\.element.id) { number,p in
                                Button { guide = p.exercise } label: {
                                    HStack(alignment:.top) {
                                        Text("\(number+1)").foregroundStyle(Style.green).font(.headline)
                                        VStack(alignment:.leading,spacing:5) { Text(p.exercise.name).font(.headline); Text("\(p.sets) séries · \(p.lower)–\(p.upper) reps · \(p.rest)s descanso").font(.subheadline).foregroundStyle(.secondary) }
                                        Spacer(); Image(systemName:"photo.on.rectangle").foregroundStyle(Style.green)
                                    }.frame(maxWidth:.infinity,alignment:.leading)
                                }.buttonStyle(.plain)
                            }
                            if let cardio = routine.cardio { Divider(); CardioPlanSummary(plan:cardio) }
                        }.panel()
                    }
                    ForEach(CardioCoach.separatePlans(profile)) { cardio in CardioPlanSummary(plan:cardio).panel() }
                    VStack(alignment:.leading,spacing:10) { Text("A primeira carga").font(.headline); Text("Na primeira série de cada exercício, a Arisa explica como encontrar uma carga confortável. Registre os kg usados uma vez; as séries seguintes reutilizam essa referência. Sua meta de repetições e o descanso já estão definidos.").foregroundStyle(.secondary) }.panel()
                    Text("Consulte as imagens antes de cada movimento e peça orientação presencial ao aprender um exercício. Interrompa se houver dor ou mal-estar.").font(.caption).foregroundStyle(.secondary)
                } else {
                    VStack(alignment:.leading,spacing:14) {
                        Label("Avaliação salva · treino suspenso",systemImage:"hand.raised.fill").font(.title2.bold()).foregroundStyle(.orange)
                        Text("Suas respostas indicam necessidade de avaliação individual antes de gerar uma ficha. Procure um profissional de saúde e de educação física. A Arisa não vai montar exercícios para contornar sintomas ou restrições.")
                        if profile.screeningAlarm == "Sim" { Text("Se houver dor no peito, desmaio ou falta de ar incomum agora, procure atendimento urgente.").foregroundStyle(.orange) }
                        Button("Rever minhas respostas") { finished = false; step = 3 }
                    }.panel()
                }
            }.padding(20)
        }.background(Style.background)
        .safeAreaInset(edge:.bottom) {
            VStack(spacing:8) {
                if profile.eligible && !store.data.routines.isEmpty {
                    Button("Começar primeiro treino") { check = true }.buttonStyle(.borderedProminent).foregroundStyle(.black).disabled((store.data.active != nil || store.data.activeCardio != nil)).accessibilityIdentifier("assessment-start")
                    Button("Deixar pronto para depois") { dismiss() }
                } else { Button("Ir para o aplicativo") { dismiss() }.buttonStyle(.bordered) }
            }.frame(maxWidth:.infinity).padding().background(Style.background)
        }
    }
    private func apply() {
        profile.ready = true
        if store.configure(profile) { finished = true } else { saveFailed = true }
    }
    private func hideKeyboard() { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),to:nil,from:nil,for:nil) }
}
