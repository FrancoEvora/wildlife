import SwiftUI
import Charts
import AVFoundation
import UserNotifications
import FoundationModels

enum Style {
    static let green = Color(red:0.72,green:0.95,blue:0.32)
    static let background = Color(red:0.055,green:0.072,blue:0.075)
    static let panel = Color(red:0.10,green:0.125,blue:0.13)
}
extension View {
    func panel() -> some View { padding(20).frame(maxWidth:.infinity,alignment:.leading).background(Style.panel,in:RoundedRectangle(cornerRadius:24)) }
}
func number(_ n: Double) -> String { n.formatted(.number.precision(.fractionLength(0...1))) }

@main struct RitmoApp: App {
    @StateObject private var store = TrainingStore()
    var body: some Scene { WindowGroup { RootView().environmentObject(store).preferredColorScheme(.dark).tint(Style.green) } }
}
struct RootView: View {
    @EnvironmentObject var store: TrainingStore
    @Environment(\.scenePhase) var phase
    @State private var onboarding = false
    var body: some View {
        TabView {
            NavigationStack { TodayView() }.tabItem { Label("Hoje",systemImage:"sun.max") }
            NavigationStack { PlanView() }.tabItem { Label("Ficha",systemImage:"list.bullet.rectangle") }
            NavigationStack { ProgressViewScreen() }.tabItem { Label("Evolução",systemImage:"chart.xyaxis.line") }
            NavigationStack { TrainerView() }.tabItem { Label("Arisa",systemImage:"bubble.left.and.text.bubble.right") }
            NavigationStack { SettingsView() }.tabItem { Label("Ajustes",systemImage:"slider.horizontal.3") }
        }
        .task { WatchBridge.shared.attach(store); onboarding = !store.data.profile.assessmentComplete && !store.readFailed }
        .sheet(isPresented:$onboarding) { ProfileView(initial:store.data.profile).interactiveDismissDisabled(!store.data.profile.ready) }
        .alert("Seus registros",isPresented:Binding(get:{ store.error != nil },set:{ if !$0 { store.error = nil } })) { Button("Entendi") { store.error = nil } } message: { Text(store.error ?? "") }
        .onChange(of:phase) { _,new in if new != .active { store.save(); HealthPulse.shared.pause() } else { HealthPulse.shared.refresh() } }
    }
}
struct AdviceCard: View {
    var advice: Advice
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            Label(advice.title,systemImage:advice.kind == "stop" ? "hand.raised.fill" : "sparkle").font(.headline).foregroundStyle(advice.kind == "stop" ? .orange : Style.green)
            Text(advice.detail).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            if let kg = advice.suggested { Text("\(advice.kind == "increase" ? "Sugestão para avaliar" : "Última referência"): \(number(kg)) kg").font(.subheadline.bold()) }
        }.panel()
    }
}
struct TodayView: View {
    @EnvironmentObject var store: TrainingStore
    @State private var selected: Routine? = nil
    @State private var training = false
    @State private var profile = false
    @State private var gym = false
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:20) {
                HStack {
                    VStack(alignment:.leading,spacing:5) { Text("RITMO").font(.caption.weight(.heavy)).tracking(4).foregroundStyle(Style.green); Text("Vamos nessa, \(store.data.profile.name.isEmpty ? "você" : store.data.profile.name).").font(.largeTitle.bold()) }
                    Spacer()
                    Image(systemName:"figure.strengthtraining.traditional").font(.system(size:35)).foregroundStyle(Style.green)
                }.padding(.top,10)
                HStack(spacing:12) {
                    stat("\(Coach.weeklySessions(store.data))/\(store.data.profile.days)","treinos na semana")
                    stat("\(store.data.sessions.count)","sessões registradas")
                }
                AdviceCard(advice:Coach.summary(store.data))
                if store.data.planRevision != StrengthPlanner.revision || store.data.profile.cardio == nil {
                    VStack(alignment:.leading,spacing:12) {
                        Text("Uma semana mais completa").font(.headline)
                        Text("Reorganize as sessões de força e escolha caminhada, bike indoor, esteira ou elíptico. Seu histórico será preservado.").font(.subheadline).foregroundStyle(.secondary)
                        Button("Reorganizar ficha e incluir aeróbicos") { profile = true }.accessibilityIdentifier("today-update-plan")
                    }.panel()
                }
                VStack(alignment:.leading,spacing:10) {
                    Label("Sua academia · Technogym Selection",systemImage:"dumbbell.fill").font(.headline)
                    Text(store.data.profile.usesTechnogym ? "Sua ficha usa os aparelhos que você confirmou." : "Identifiquei o Chest Incline na sua foto. Confirme os demais aparelhos para eu adaptar sua ficha.").font(.subheadline).foregroundStyle(.secondary)
                    Button(store.data.profile.usesTechnogym ? "Rever aparelhos da academia" : "Adaptar ficha à minha academia") { gym = true }.accessibilityIdentifier("today-gym")
                }.panel()
                if let active = store.data.active {
                    VStack(alignment:.leading,spacing:12) {
                        Label("Treino em andamento",systemImage:"play.circle.fill").foregroundStyle(Style.green)
                        Text(active.name).font(.title2.bold())
                        Text("\(active.completedSets) séries concluídas · seus registros estão salvos").foregroundStyle(.secondary)
                        Button("Continuar treino") { training = true }.buttonStyle(.borderedProminent).foregroundStyle(.black).controlSize(.large)
                    }.panel()
                } else if let next = Coach.next(store.data) {
                    VStack(alignment:.leading,spacing:16) {
                        Text("PRÓXIMA SESSÃO").font(.caption.bold()).tracking(2).foregroundStyle(Style.green)
                        Text(next.name).font(.system(size:31,weight:.bold,design:.rounded))
                        Text(next.subtitle).foregroundStyle(.secondary)
                        if let cardio = next.cardio { CardioPlanSummary(plan:cardio) }
                        HStack { Label("\(next.exercises.count) exercícios",systemImage:"dumbbell"); Spacer(); Label("Até \(store.data.profile.minutes) min",systemImage:"clock") }.font(.subheadline)
                        Button { selected = next } label: { Text("Começar treino com a Arisa").font(.headline).frame(maxWidth:.infinity).padding(.vertical,9) }.buttonStyle(.borderedProminent).foregroundStyle(.black).disabled(store.readFailed || store.data.activeCardio != nil)
                    }.panel()
                } else {
                    VStack(alignment:.leading,spacing:10) { Text("Sua ficha começa aqui").font(.title2.bold()); Text("Complete sua avaliação ou cadastre uma ficha na aba Ficha.").foregroundStyle(.secondary); Button("Abrir avaliação") { profile = true } }.panel()
                }
                VStack(alignment:.leading,spacing:12) {
                    Label("Aeróbicos",systemImage:"figure.indoor.cycle").font(.headline)
                    Text("\(number(CardioCoach.weeklySeconds(store.data)/60)) minutos registrados nesta semana").font(.subheadline).foregroundStyle(.secondary)
                    NavigationLink(store.data.activeCardio != nil ? "Continuar aeróbico" : "Caminhada, bike e outras atividades") { CardioHubView() }.accessibilityIdentifier("today-cardio")
                }.panel()
                PulseCard()
                VStack(alignment:.leading,spacing:12) {
                    Label("Antes de começar",systemImage:"figure.walk").font(.headline)
                    Text("Reserve alguns minutos para aquecer. Faça séries leves de preparação nos primeiros exercícios. Elas não entram como séries de trabalho.").foregroundStyle(.secondary)
                    Text("Nos dias de corpo inteiro, distribua as sessões com dias de recuperação entre elas. A sequência continua de onde você parou.").font(.subheadline).foregroundStyle(.secondary)
                }.panel()
            }.padding(20)
        }.background(Style.background)
        .toolbar(.hidden,for:.navigationBar)
        .sheet(item:$selected) { r in CheckInView(routine:r) { training = true } }
        .fullScreenCover(isPresented:$training) { ActiveWorkoutView() }
        .sheet(isPresented:$profile) { ProfileView(initial:store.data.profile,startAt:1) }
        .sheet(isPresented:$gym) { GymSetupView(initial:store.data.profile.gym) }
    }
    private func stat(_ value: String,_ label: String) -> some View { VStack(alignment:.leading,spacing:5) { Text(value).font(.title.bold()).foregroundStyle(Style.green); Text(label).font(.subheadline).foregroundStyle(.secondary) }.panel() }
}

struct PlanView: View {
    @EnvironmentObject var store: TrainingStore
    @State private var assessment = false
    var body: some View {
        List {
            Section { Text("Sua ficha foi montada pela Arisa. Os exercícios já estão na ordem de execução, com séries, metas de repetições e descansos. Ao começar, siga uma série por vez.").font(.subheadline).foregroundStyle(.secondary) }
            ForEach(store.data.routines) { r in NavigationLink { RoutineView(id:r.id) } label: { VStack(alignment:.leading,spacing:6) { Text(r.name).font(.headline); Text("\(r.exercises.count) exercícios · \(r.exercises.reduce(0) { $0+$1.sets }) séries").foregroundStyle(.secondary) } } }
            Section("Semana e aeróbicos") {
                Text(store.data.profile.weeklyOutline)
                ForEach(CardioCoach.separatePlans(store.data.profile)) { CardioPlanSummary(plan:$0) }
                NavigationLink("Abrir atividades aeróbicas") { CardioHubView() }
                Button("Reorganizar ficha com a Arisa") { assessment = true }.accessibilityIdentifier("plan-reorganize")
            }
            Section {
                Button { store.data.routines.append(Routine(name:"Meu treino",subtitle:"Ficha personalizada",exercises:[])); store.save() } label: { Label("Criar treino",systemImage:"plus") }.disabled(store.readFailed)
                ShareLink(item:store.planText) { Label("Compartilhar ficha",systemImage:"square.and.arrow.up") }.disabled(store.data.routines.isEmpty)
            }
        }.navigationTitle("Minha ficha")
        .sheet(isPresented:$assessment) { ProfileView(initial:store.data.profile,startAt:1) }
    }
}
struct RoutineView: View {
    @EnvironmentObject var store: TrainingStore
    @Environment(\.dismiss) var dismiss
    let id: UUID
    @State private var add = false
    @State private var edit: Prescription? = nil
    @State private var remove = false
    @State private var check = false
    @State private var training = false
    var index: Int? { store.data.routines.firstIndex { $0.id == id } }
    var body: some View {
        Group {
            if let i = index {
                List {
                    Section("Nome do treino") { TextField("Nome",text:$store.data.routines[i].name).onChange(of:store.data.routines[i].name) { _,_ in store.save() } }
                    Text(store.data.routines[i].subtitle).font(.subheadline).foregroundStyle(.secondary)
                    Section("Exercícios · toque para ajustar") {
                        ForEach(store.data.routines[i].exercises) { p in
                            Button { edit = p } label: { VStack(alignment:.leading,spacing:6) { Text(p.exercise.name).foregroundStyle(.primary).font(.headline); Text("\(p.sets) × \(p.lower)–\(p.upper) · \(p.rest)s · \(p.exercise.group)").font(.subheadline).foregroundStyle(.secondary) } }
                        }.onDelete { set in store.data.routines[i].exercises.remove(atOffsets:set); store.save() }.onMove { from,to in store.data.routines[i].exercises.move(fromOffsets:from,toOffset:to); store.save() }
                        Button("Adicionar exercício",systemImage:"plus") { add = true }
                    }
                    if let cardio = store.data.routines[i].cardio { Section("Após a musculação") { CardioPlanSummary(plan:cardio) } }
                    Section { Button("Preparar este treino") { check = true }.disabled(store.data.routines[i].exercises.isEmpty || store.data.active != nil || store.data.activeCardio != nil); Button("Excluir treino",role:.destructive) { remove = true } }
                }
                .sheet(isPresented:$check) { CheckInView(routine:store.data.routines[i]) { training = true } }
            } else { ContentUnavailableView("Treino removido",systemImage:"list.bullet") }
        }
        .navigationTitle("Editar ficha").navigationBarTitleDisplayMode(.inline)
        .toolbar { EditButton() }
        .sheet(isPresented:$add) { ExercisePicker(choices:Catalog.available(for:store.data.profile)) { exercise in if let i = index { store.data.routines[i].exercises.append(Prescription(exercise:exercise,increment:exercise.isTechnogym ? 0 : 1)); store.save() } } }
        .sheet(item:$edit) { p in PrescriptionEditor(initial:p) { updated in if let i = index, let j = store.data.routines[i].exercises.firstIndex(where:{ $0.id == p.id }) { store.data.routines[i].exercises[j] = updated; store.save() } } }
        .fullScreenCover(isPresented:$training) { ActiveWorkoutView() }
        .confirmationDialog("Excluir este treino da ficha?",isPresented:$remove,titleVisibility:.visible) { Button("Excluir treino",role:.destructive) { store.data.routines.removeAll { $0.id == id }; store.save(); dismiss() } } message: { Text("O histórico das sessões será mantido.") }
    }
}
struct ExercisePicker: View {
    @Environment(\.dismiss) var dismiss
    @State private var search = ""
    var choices = Catalog.all
    var select: (Exercise) -> Void
    var body: some View {
        NavigationStack { List(choices.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) || $0.group.localizedCaseInsensitiveContains(search) }) { e in
            Button { select(e); dismiss() } label: { VStack(alignment:.leading,spacing:6) { Text(e.name).font(.headline); Text("\(e.group) · \(e.equipment)").font(.subheadline).foregroundStyle(.secondary) } }
        }.searchable(text:$search,prompt:"Exercício ou grupo muscular").navigationTitle("Escolher exercício").toolbar { ToolbarItem(placement:.cancellationAction) { Button("Cancelar") { dismiss() } } } }
    }
}
struct PrescriptionEditor: View {
    @Environment(\.dismiss) var dismiss
    @State private var guide = false
    @State var p: Prescription
    var save: (Prescription) -> Void
    init(initial: Prescription, save: @escaping (Prescription)->Void) { _p = State(initialValue:initial); self.save = save }
    var body: some View {
        NavigationStack {
            Form {
                Section { Text(p.exercise.name).font(.title2.bold()); Button("Ver imagens, execução e músculos",systemImage:"figure.strengthtraining.traditional") { guide = true } }
                Section {
                    Stepper("\(p.sets) séries",value:$p.sets,in:1...8)
                    Stepper("Mínimo: \(p.lower) repetições",value:$p.lower,in:1...p.upper)
                    Stepper("Máximo: \(p.upper) repetições",value:$p.upper,in:p.lower...50)
                    Stepper("Descanso: \(p.rest) segundos",value:$p.rest,in:30...300,step:15)
                    HStack { Text("Menor aumento disponível (kg)"); TextField("Não definido",value:Binding<Double?>(get:{ p.increment == 0 ? nil : p.increment },set:{ p.increment = $0 ?? 0 }),format:.number).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
                } header: { Text("Prescrição") } footer: { Text("Informe o menor incremento real do aparelho. Se não souber, deixe em branco; a Arisa não sugerirá aumento de carga. Registre sempre a carga com a mesma convenção: por halter ou carga indicada no aparelho.") }
            }.sheet(isPresented:$guide) { ExerciseGuideView(exercise:p.exercise) }.navigationTitle("Ajustar exercício").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Cancelar") { dismiss() } }; ToolbarItem(placement:.confirmationAction) { Button("Salvar") { save(p); dismiss() }.disabled(!p.increment.isFinite || p.increment < 0 || p.increment > 20) } }
        }
    }
}
