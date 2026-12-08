import SwiftUI
import AVFoundation
import UIKit

struct CheckInView: View {
    @EnvironmentObject var store: TrainingStore
    @Environment(\.dismiss) var dismiss
    let routine: Routine
    let didStart: () -> Void
    @State private var check = CheckIn()
    @State private var reviewed = false
    var body: some View {
        NavigationStack {
            Form {
                Section { Text(routine.name).font(.title2.bold()); Text("Como você chega para o treino?").foregroundStyle(.secondary) }
                Section("Disposição") {
                    Picker("Energia",selection:$check.energy) { Text("Muito baixa").tag(1); Text("Baixa").tag(2); Text("Normal").tag(3); Text("Boa").tag(4); Text("Ótima").tag(5) }
                    Stepper("Sono: \(number(check.sleep)) horas",value:$check.sleep,in:0...12,step:0.5)
                    Toggle("Estou com dor ou lesão ativa",isOn:$check.pain)
                    Toggle("Dor no peito, tontura intensa ou falta de ar incomum",isOn:$check.alarm)
                }
                if check.alarm { Section { Text("Não inicie o treino. Se estiver com esses sintomas agora, procure atendimento urgente.").foregroundStyle(.orange) } }
                else if check.pain { Section { Text("Não treine sobre a dor. Procure avaliação antes de retomar ou substituir movimentos.").foregroundStyle(.orange) } }
                else if check.light { Section { Text("Hoje o app propõe uma série a menos por exercício, sem aumentar a carga. Se não estiver bem, prefira descansar.").foregroundStyle(.orange) } }
                if !store.data.profile.eligible { Section { Toggle("Esta ficha foi definida com um profissional considerando minhas restrições",isOn:$reviewed); Text("Sugestões automáticas de carga permanecem suspensas.").foregroundStyle(.secondary) } }
                Section {
                    Button("Começar treino") { store.start(routine,check); dismiss(); DispatchQueue.main.asyncAfter(deadline:.now()+0.4) { didStart() } }
                        .font(.headline).disabled(check.pain || check.alarm || store.data.active != nil || store.data.activeCardio != nil || store.readFailed || (!store.data.profile.eligible && !reviewed))
                }
            }.navigationTitle("Antes do treino").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Voltar") { dismiss() } } }
        }
    }
}
struct ActiveWorkoutView: View {
    @EnvironmentObject var store: TrainingStore
    @Environment(\.dismiss) var dismiss
    @State private var finish = false
    @State private var discard = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:20) {
                    if let active = store.data.active {
                        VStack(alignment:.leading,spacing:8) {
                            Text(active.name).font(.largeTitle.bold())
                            Text("\(active.completedSets) de \(active.exercises.flatMap(\.sets).count) séries concluídas").foregroundStyle(.secondary)
                            ProgressView(value:Double(active.completedSets),total:Double(max(1,active.exercises.flatMap(\.sets).count)))
                        }
                    PulseCard(settingsID:"workout-pulse-settings")
                        if store.data.restUntil != nil { RestCard() }
                        if active.exercises.contains(where:{ $0.pain }) {
                            Label("Há exercício interrompido por dor. Não retome esse movimento sem avaliação.",systemImage:"hand.raised").font(.subheadline).foregroundStyle(.orange)
                        }
                        if let i = active.nextExerciseIndex {
                            GuidedExerciseCard(index:i)
                        } else {
                            Label(active.exercises.contains(where:{ $0.pain }) ? "Revise as séries realizadas antes de salvar" : "Treino realizado · salve sua sessão",systemImage:"checkmark.circle.fill").font(.title2.bold()).foregroundStyle(Style.green).panel()
                        }
                        SessionOutline(session:active)
                        if let cardio = store.data.routines.first(where:{ $0.id == active.routineID })?.cardio {
                            VStack(alignment:.leading,spacing:8) { Text("Depois da musculação").font(.headline); CardioPlanSummary(plan:cardio); Text("Ao salvar o treino, abra Aeróbicos na aba Hoje para iniciar o cronômetro.").font(.caption).foregroundStyle(.secondary) }.panel()
                        }
                        DisclosureGroup("Ver ou ajustar registros") {
                            ForEach(active.exercises.indices,id:\.self) { i in ExerciseSessionCard(index:i) }
                        }.font(.subheadline)
                        TextField("Anotações do treino",text:Binding(get:{ store.data.active?.note ?? "" },set:{ store.data.active?.note = $0; store.save() }),axis:.vertical).padding().background(Style.panel,in:RoundedRectangle(cornerRadius:16))
                        Button { finish = true } label: { Text("Concluir e salvar treino").font(.headline).frame(maxWidth:.infinity).padding(.vertical,10) }.buttonStyle(.borderedProminent).foregroundStyle(.black).disabled(active.completedSets == 0)
                        Button("Descartar sessão",role:.destructive) { discard = true }.frame(maxWidth:.infinity)
                    } else { ContentUnavailableView("Nenhum treino em andamento",systemImage:"dumbbell") }
                }.padding(20)
            }.background(Style.background).scrollDismissesKeyboard(.interactively)
            .navigationTitle("Treinar").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Salvar e sair") { store.save(); dismiss() } }; ToolbarItemGroup(placement:.keyboard) { Spacer(); Button("Fechar teclado") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),to:nil,from:nil,for:nil) } } }
            .confirmationDialog("Salvar esta sessão?",isPresented:$finish,titleVisibility:.visible) { Button("Salvar treino") { store.finish(); dismiss() } } message: { Text("Somente as séries marcadas como concluídas contarão no histórico. As demais ficarão como não realizadas.") }
            .confirmationDialog("Descartar a sessão em andamento?",isPresented:$discard,titleVisibility:.visible) { Button("Descartar",role:.destructive) { store.data.active = nil; store.stopRest(); dismiss() } } message: { Text("Os registros desta sessão serão apagados.") }
        }
    }
}
struct RestCard: View {
    @EnvironmentObject var store: TrainingStore
    var body: some View {
        TimelineView(.periodic(from:.now,by:1)) { context in
            let seconds = max(0,Int(ceil((store.data.restUntil ?? context.date).timeIntervalSince(context.date))))
            HStack {
                VStack(alignment:.leading,spacing:5) {
                    Text(seconds == 0 ? "Descanso concluído" : "Recupere o fôlego").font(.subheadline).foregroundStyle(.secondary)
                    Text(String(format:"%02d:%02d",seconds/60,seconds%60)).font(.system(size:40,weight:.semibold,design:.rounded)).monospacedDigit().foregroundStyle(Style.green)
                }
                Spacer()
                Button("+30s") { store.rest(seconds+30) }.buttonStyle(.bordered)
                Button("Encerrar") { store.stopRest() }.font(.subheadline)
            }.panel()
        }
    }
}
struct ExerciseSessionCard: View {
    @EnvironmentObject var store: TrainingStore
    let index: Int
    @State private var showCue = false
    @State private var guide = false
    @State private var replace = false
    @State private var speech = AVSpeechSynthesizer()
    var record: ExerciseRecord? { guard let a = store.data.active, a.exercises.indices.contains(index) else { return nil }; return a.exercises[index] }
    var body: some View {
        if let r = record {
            VStack(alignment:.leading,spacing:16) {
                HStack(alignment:.top) {
                    VStack(alignment:.leading,spacing:5) { Text(r.prescription.exercise.group.uppercased()).font(.caption.bold()).tracking(1.5).foregroundStyle(Style.green); Text(r.prescription.exercise.name).font(.title2.bold()); Text("\(r.prescription.sets) × \(r.prescription.lower)–\(r.prescription.upper) · \(r.prescription.rest)s descanso").font(.subheadline).foregroundStyle(.secondary) }
                    Spacer()
                    Menu {
                        Button("Imagens, execução e músculos",systemImage:"info.circle") { guide = true }
                        Button("Ouvir instruções",systemImage:"speaker.wave.2") { let u = AVSpeechUtterance(string:r.prescription.exercise.cue); u.voice = AVSpeechSynthesisVoice(language:"pt-BR"); speech.speak(u) }
                        Button("Trocar por equivalente",systemImage:"arrow.triangle.2.circlepath") { replace = true }.disabled(r.pain || r.sets.contains(where: { $0.done }) || Catalog.alternatives(r.prescription.exercise,profile:store.data.profile).isEmpty)
                    } label: { Image(systemName:"ellipsis.circle").font(.title2).frame(width:44,height:44) }
                }
                Button("Ver execução e músculos",systemImage:"photo.on.rectangle") { guide = true }
                if showCue { Text(r.prescription.exercise.cue).font(.subheadline).foregroundStyle(.secondary); Text("Dicas textuais não verificam sua execução. Peça orientação na primeira vez.").font(.caption).foregroundStyle(.secondary) }
                let a = Coach.advice(r.prescription,data:store.data,checkIn:store.data.active?.checkIn ?? CheckIn())
                VStack(alignment:.leading,spacing:5) {
                    Text(a.title).font(.subheadline.bold()).foregroundStyle(a.kind == "stop" ? .orange : Style.green)
                    Text(a.detail).font(.subheadline).foregroundStyle(.secondary)
                    if a.kind == "increase", let load = a.suggested { Button("Usar \(number(load)) kg nas próximas séries") { for j in r.sets.indices where !r.sets[j].done { store.data.active?.exercises[index].sets[j].load = load }; store.save() }.font(.subheadline.bold()).disabled(r.pain) }
                }
                HStack { Text("Série").frame(width:36); Text("kg").frame(maxWidth:.infinity); Text("Reps").frame(maxWidth:.infinity); Text("Sobra").frame(width:62); Text("Feita").frame(width:44) }.font(.caption).foregroundStyle(.secondary)
                ForEach(r.sets.indices,id:\.self) { j in SetRow(exerciseIndex:index,setIndex:j) }
                Toggle("Senti dor neste exercício",isOn:Binding(get:{ record?.pain ?? false },set:{ store.data.active?.exercises[index].pain = $0; store.save() })).tint(.orange).font(.subheadline)
                if r.pain { Text("Interrompa este exercício. Não use a troca automática para contornar uma dor; procure avaliação.").foregroundStyle(.orange).font(.subheadline) }
            }.panel()
            .sheet(isPresented:$guide) { ExerciseGuideView(exercise:r.prescription.exercise) }
            .sheet(isPresented:$replace) { ExercisePicker(choices:Catalog.alternatives(r.prescription.exercise,profile:store.data.profile)) { e in
                var p = r.prescription; p.exercise = e; p.increment = e.isTechnogym ? 0 : 1
                store.data.active?.exercises[index] = ExerciseRecord(prescription:p,sets:(0..<p.sets).map { _ in SetRecord() })
                store.save()
            } }
        }
    }
}
struct SetRow: View {
    @EnvironmentObject var store: TrainingStore
    let exerciseIndex: Int
    let setIndex: Int
    var value: SetRecord { store.data.active?.exercises[exerciseIndex].sets[setIndex] ?? SetRecord() }
    private func modify(_ edit: (inout SetRecord)->Void) { guard store.data.active != nil else { return }; edit(&store.data.active!.exercises[exerciseIndex].sets[setIndex]); store.save() }
    var body: some View {
        HStack(spacing:8) {
            Text("\(setIndex+1)").font(.subheadline.bold()).frame(width:36)
            TextField("—",value:Binding(get:{ value.load },set:{ v in modify { $0.load = v } }),format:.number).keyboardType(.decimalPad).multilineTextAlignment(.center).textFieldStyle(.roundedBorder).disabled(value.done).accessibilityLabel("Carga em kg da série \(setIndex+1)")
            TextField("—",value:Binding(get:{ value.reps },set:{ v in modify { $0.reps = v } }),format:.number).keyboardType(.numberPad).multilineTextAlignment(.center).textFieldStyle(.roundedBorder).disabled(value.done).accessibilityLabel("Repetições da série \(setIndex+1)")
            Menu {
                Button("Não sei") { modify { $0.rir = nil } }
                ForEach(0...5,id:\.self) { v in
                    Button(v == 5 ? "5 ou mais" : "\(v) repetições") { modify { $0.rir = v } }
                }
            } label: {
                Text(value.rir.map(String.init) ?? "—").frame(width:54,height:40).background(.white.opacity(0.06),in:RoundedRectangle(cornerRadius:8))
            }.disabled(value.done).accessibilityLabel("Repetições de sobra na série \(setIndex+1)")
            Button {
                let done = !value.done
                modify { $0.done = done }
                if done { UIImpactFeedbackGenerator(style:.light).impactOccurred(); store.rest(store.data.active?.exercises[exerciseIndex].prescription.rest ?? 90) }
            } label: { Image(systemName:value.done ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(value.done ? Style.green : .gray).frame(width:44,height:44) }
                .disabled(!value.done && (!value.valid || (store.data.active?.exercises[exerciseIndex].pain ?? false)))
                .accessibilityLabel(value.done ? "Desmarcar série \(setIndex+1)" : "Concluir série \(setIndex+1)")
        }
    }
}
