import SwiftUI
import UIKit

/// Prescription and actual performance remain separate, including for sessions from v1.1.
struct GuidedExerciseCard: View {
    @EnvironmentObject var store: TrainingStore
    let index: Int
    @State private var guide = false
    private struct Entry: Identifiable {
        let exercise: ExerciseRecord
        let setIndex: Int
        var id: UUID { exercise.sets[setIndex].id }
    }
    @State private var entry: Entry? = nil
    private var exercise: ExerciseRecord? {
        guard let s = store.data.active, s.exercises.indices.contains(index) else { return nil }
        return s.exercises[index]
    }
    var body: some View {
        if let e = exercise, let j = e.sets.firstIndex(where:{ !$0.done }) {
            VStack(alignment:.leading,spacing:16) {
                Text("ARISA · SEU PRÓXIMO PASSO").font(.caption.bold()).tracking(1).foregroundStyle(Style.green)
                Text(e.prescription.exercise.name).font(.title.bold()).accessibilityIdentifier("guided-exercise")
                Text("Exercício \(index+1) de \(store.data.active?.exercises.count ?? 0) · Série \(j+1) de \(e.sets.count)").font(.subheadline).foregroundStyle(.secondary).accessibilityIdentifier("guided-position")
                Text("Faça \(e.prescription.targetReps) repetições").font(.title2.bold()).foregroundStyle(Style.green).accessibilityIdentifier("guided-target")
                Text("Meta inicial dentro da faixa de \(e.prescription.lower)–\(e.prescription.upper). Depois, confirme quantas conseguiu fazer.").font(.caption).foregroundStyle(.secondary)
                ExerciseReferenceView(exercise:e.prescription.exercise,height:170)
                if e.prescription.exercise.isTechnogym && e.prescription.exercise.photoName == nil { Text("Ilustração genérica; siga a placa e os ajustes da Selection.").font(.caption).foregroundStyle(.secondary) }
                Text(e.prescription.exercise.cue).font(.subheadline)
                Button("Ver imagens e músculos",systemImage:"photo.on.rectangle") { guide = true }.font(.subheadline)
                loadInstruction(e, j)
                Text("Depois da série: \(e.prescription.rest) segundos de descanso.").font(.subheadline).foregroundStyle(.secondary)
                TimelineView(.periodic(from:.now,by:1)) { context in
                    let resting = (store.data.restUntil ?? .distantPast) > context.date
                    Button { entry = Entry(exercise:e,setIndex:j) } label: {
                        Text(resting ? "Aguarde o descanso" : "Fiz a série · registrar").font(.headline).frame(maxWidth:.infinity).padding(.vertical,8)
                    }.buttonStyle(.borderedProminent).foregroundStyle(.black).disabled(resting || e.pain).accessibilityIdentifier("guided-record")
                }
                Button("Senti dor · interromper exercício",role:.destructive) { store.data.active?.exercises[index].pain = true; store.save() }.font(.caption)
            }.panel()
            .sheet(isPresented:$guide) { ExerciseGuideView(exercise:e.prescription.exercise) }
            .sheet(item:$entry) { item in GuidedSetEntry(exercise:item.exercise,setIndex:item.setIndex) }
        }
    }
    @ViewBuilder private func loadInstruction(_ e: ExerciseRecord, _ j: Int) -> some View {
        if e.prescription.exercise.equipment == "Peso corporal" {
            Label("Use o peso do corpo",systemImage:"figure.stand").font(.headline)
        } else if let kg = e.sets[j].load {
            Label("Referência registrada: \(number(kg)) kg",systemImage:"dumbbell").font(.headline)
            Text("Reavalie a carga se estiver pesada ou se a técnica mudar. Você pode ajustar ao registrar.").font(.caption).foregroundStyle(.secondary)
        } else {
            Label("Primeira vez neste exercício",systemImage:"sparkle").font(.headline)
            Text("Faça uma preparação leve. Use uma carga confortável para a meta, terminando com cerca de 2–3 repetições de sobra. Informe os kg usados ao concluir esta série; eu os guardarei para as próximas.").font(.subheadline).foregroundStyle(.secondary)
        }
    }
}

struct GuidedSetEntry: View {
    @EnvironmentObject var store: TrainingStore
    @Environment(\.dismiss) var dismiss
    let exercise: ExerciseRecord
    let setIndex: Int
    @State private var loadText: String
    @State private var reps: Int
    @State private var rir = -1
    @State private var failed = false
    init(exercise: ExerciseRecord, setIndex: Int) {
        self.exercise = exercise; self.setIndex = setIndex
        let load = exercise.sets[setIndex].load ?? (exercise.prescription.exercise.equipment == "Peso corporal" ? 0 : nil)
        _loadText = State(initialValue:load.map { number($0) } ?? "")
        _reps = State(initialValue:exercise.sets[setIndex].reps ?? exercise.prescription.targetReps)
    }
    private var load: Double? { Double(loadText.trimmingCharacters(in:.whitespaces).replacingOccurrences(of:",",with:".")) }
    private var valid: Bool { guard let load else { return false }; return SetRecord(load:load,reps:reps,rir:rir < 0 ? nil : rir).valid }
    var body: some View {
        NavigationStack {
            Form {
                Section { Text(exercise.prescription.exercise.name).font(.headline); Text("Confirme o que você fez na série \(setIndex+1). A meta já está preenchida; ajuste se fez uma quantidade diferente.").font(.subheadline).foregroundStyle(.secondary) }
                Section("Seu resultado") {
                    HStack { Text("Carga usada (kg)"); Spacer(); TextField("Informe os kg",text:$loadText).multilineTextAlignment(.trailing).keyboardType(.decimalPad).accessibilityIdentifier("guided-load") }
                    if exercise.prescription.exercise.equipment == "Peso corporal" { Text("0 kg significa sem carga adicional.").font(.caption).foregroundStyle(.secondary) }
                    Stepper("\(reps) repetições realizadas",value:$reps,in:1...100).accessibilityIdentifier("guided-reps")
                    Picker("Repetições que ainda faria",selection:$rir) { Text("Não sei / não avaliar").tag(-1); ForEach(0...5,id:\.self) { Text($0 == 5 ? "5 ou mais" : "\($0)").tag($0) } }
                }
                Section {
                    Button("Confirmar série e descansar") {
                        guard let load else { return }
                        if store.completeGuidedSet(exerciseID:exercise.id,setID:exercise.sets[setIndex].id,load:load,reps:reps,rir:rir < 0 ? nil : rir) { UIImpactFeedbackGenerator(style:.light).impactOccurred(); dismiss() }
                        else { failed = true }
                    }.font(.headline).disabled(!valid).accessibilityIdentifier("guided-confirm")
                    if load == nil { Text("Na primeira série, informe a carga usada no aparelho. Nas próximas ela virá preenchida.").font(.caption).foregroundStyle(.secondary) }
                }
            }.navigationTitle("Série realizada").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("Voltar") { dismiss() } }
                ToolbarItemGroup(placement:.keyboard) { Spacer(); Button("Fechar teclado") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),to:nil,from:nil,for:nil) }.accessibilityIdentifier("guided-keyboard-done") }
            }
            .alert("Série não registrada",isPresented:$failed) { Button("Entendi") {} } message: { Text("Confira se a sessão continua ativa e se houve erro ao salvar. Seus registros anteriores foram preservados.") }
        }
    }
}

struct SessionOutline: View {
    let session: Session
    var body: some View {
        DisclosureGroup("Sua ficha completa · \(session.exercises.count) exercícios") {
            VStack(alignment:.leading,spacing:16) {
                ForEach(Array(session.exercises.enumerated()),id:\.element.id) { i,e in
                    HStack(alignment:.top) {
                        Image(systemName:e.pain ? "hand.raised" : (e.complete ? "checkmark.circle.fill" : "circle")).foregroundStyle(e.pain ? .orange : Style.green)
                        VStack(alignment:.leading,spacing:4) {
                            Text("\(i+1). \(e.prescription.exercise.name)").font(.headline)
                            Text("\(e.sets.count) séries · meta \(e.prescription.targetReps) reps · \(e.prescription.rest)s descanso").font(.subheadline).foregroundStyle(.secondary)
                            if e.pain { Text("Interrompido por dor. Procure avaliação antes de retomar.").font(.caption).foregroundStyle(.orange) }
                        }
                    }
                }
            }.padding(.top,16)
        }.panel().accessibilityIdentifier("session-outline")
    }
}
