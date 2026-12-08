import SwiftUI

struct GymEquipmentFields: View {
    @Binding var gym: GymEquipment
    @State private var guide = false
    var body: some View {
        Section {
            Text("Marque os aparelhos que existem na sua academia. A foto confirma o Chest Incline; os demais dependem da sua confirmação.").font(.subheadline).foregroundStyle(.secondary)
            Button("Ver aparelho da foto") { guide = true }.accessibilityIdentifier("gym-photo-guide")
                .sheet(isPresented:$guide) { ExerciseGuideView(exercise:Catalog.get("tg-chest-incline")) }
        } header: { Text("Technogym · Selection") }
        Section("Aparelhos disponíveis") {
            ForEach(GymCatalog.exercises) { exercise in
                Button {
                    if gym.machines.contains(exercise.id) { gym.machines.removeAll { $0 == exercise.id } }
                    else { gym.machines.append(exercise.id) }
                } label: {
                    HStack(alignment:.top,spacing:12) {
                        Image(systemName:gym.machines.contains(exercise.id) ? "checkmark.circle.fill" : "circle").foregroundStyle(gym.machines.contains(exercise.id) ? Style.green : .secondary)
                        VStack(alignment:.leading,spacing:4) {
                            Text(exercise.name).foregroundStyle(.primary)
                            Text(exercise.id == "tg-chest-incline" ? "Identificado na sua foto" : exercise.group).font(.caption).foregroundStyle(.secondary)
                        }
                    }.padding(.vertical,3)
                }.buttonStyle(.plain).accessibilityIdentifier("gym-\(exercise.id)").accessibilityValue(gym.machines.contains(exercise.id) ? "Disponível" : "Não confirmado")
            }
        }
        Section("Outros recursos disponíveis") {
            Toggle("Halteres",isOn:$gym.dumbbells).accessibilityIdentifier("gym-dumbbells")
            Toggle("Banco estável para exercícios",isOn:$gym.bench).accessibilityIdentifier("gym-bench")
            Text("A ficha pode incluir exercícios com peso corporal. Halteres e banco só serão usados se você os marcar.").font(.caption).foregroundStyle(.secondary)
        }
        Section {
            if gym.readyForPlan {
                Label("Equipamentos suficientes para montar a ficha",systemImage:"checkmark.circle.fill").foregroundStyle(Style.green).accessibilityIdentifier("gym-ready")
            } else {
                Text("Confirme opções para completar a ficha:").font(.headline)
                ForEach(gym.missingGroups,id:\.self) { Text($0).foregroundStyle(.secondary) }
            }
            Text("A carga é a indicada no aparelho usado. Não transfira automaticamente os kg entre máquinas, nem entre torre de pesos e anilhas.").font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct GymSetupView: View {
    @EnvironmentObject var store: TrainingStore
    @Environment(\.dismiss) private var dismiss
    @State var gym: GymEquipment
    @State private var confirm = false
    @State private var saved = false
    @State private var failed = false
    init(initial: GymEquipment?) { _gym = State(initialValue:initial ?? GymEquipment()) }
    private var proposedProfile: Profile {
        var profile = store.data.profile
        profile.equipment = GymEquipment.label; profile.gym = gym
        return profile
    }
    private var preview: [Routine] { Coach.generate(proposedProfile) }
    var body: some View {
        NavigationStack {
            Form {
                if saved {
                    Section {
                        Label("Ficha adaptada à sua academia",systemImage:"checkmark.circle.fill").font(.headline).foregroundStyle(Style.green).accessibilityIdentifier("gym-saved")
                        Text("Seus próximos treinos já usam os aparelhos confirmados. A ficha está disponível nas abas Hoje e Ficha.")
                        Button("Concluir") { dismiss() }
                    }
                } else {
                    GymEquipmentFields(gym:$gym)
                    if !store.data.profile.eligible { Section { Text("Complete a avaliação com a Arisa antes de adaptar a ficha. A seleção de equipamentos não libera treinos quando há dor, restrições ou alertas.").foregroundStyle(.orange) } }
                    if (store.data.active != nil || store.data.activeCardio != nil) { Section { Text("Finalize o treino em andamento antes de substituir a ficha. Seus registros serão preservados.").foregroundStyle(.orange) } }
                }
                if !preview.isEmpty {
                    Section("Sua ficha com estes equipamentos") {
                        ForEach(preview) { routine in
                            VStack(alignment:.leading,spacing:8) {
                                Text(routine.name).font(.headline)
                                ForEach(routine.exercises) { p in
                                    Text("\(p.exercise.name) · \(p.sets) × \(p.lower)–\(p.upper) · \(p.rest)s").font(.subheadline).foregroundStyle(.secondary)
                                }
                                if let cardio = routine.cardio { CardioPlanSummary(plan:cardio) }
                            }.padding(.vertical,5)
                        }
                    }
                }
            }
            .navigationTitle("Minha academia").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button(saved ? "Fechar" : "Cancelar") { dismiss() } } }
            .safeAreaInset(edge:.bottom) {
                if !saved {
                    Button("Arisa, adaptar minha ficha") { confirm = true }
                        .buttonStyle(.borderedProminent).foregroundStyle(.black).controlSize(.large)
                        .disabled(preview.isEmpty || (store.data.active != nil || store.data.activeCardio != nil) || store.readFailed)
                        .accessibilityIdentifier("gym-apply").padding().frame(maxWidth:.infinity).background(Style.background)
                }
            }
            .confirmationDialog("Aplicar a ficha acima?",isPresented:$confirm,titleVisibility:.visible) {
                Button("Aplicar ficha Technogym") { if store.configure(proposedProfile) { saved = true } else { failed = true } }
            } message: { Text("Substitui a ficha atual. Seu histórico permanece, e cada aparelho terá sua própria referência de carga.") }
            .alert("Não foi possível atualizar",isPresented:$failed) { Button("OK") {} } message: { Text("A ficha anterior foi mantida. Finalize o treino ativo e confira sua avaliação antes de tentar novamente.") }
        }
    }
}
