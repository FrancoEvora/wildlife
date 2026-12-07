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
        .task { WatchBridge.shared.attach(store); onboarding = !store.data.profile.ready && !store.readFailed }
        .sheet(isPresented:$onboarding) { ProfileView(initial:store.data.profile).interactiveDismissDisabled(!store.data.profile.ready) }
        .alert("Seus registros",isPresented:Binding(get:{ store.error != nil },set:{ if !$0 { store.error = nil } })) { Button("Entendi") { store.error = nil } } message: { Text(store.error ?? "") }
        .onChange(of:phase) { _,new in if new != .active { store.save() } }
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
struct ProfileView: View {
    @EnvironmentObject var store: TrainingStore
    @Environment(\.dismiss) var dismiss
    @State var profile: Profile
    @State private var confirm = false
    init(initial: Profile) { _profile = State(initialValue:initial) }
    private var valid: Bool { !profile.name.trimmingCharacters(in:.whitespaces).isEmpty && (18...100).contains(profile.age) && profile.restriction != "Não informado" }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment:.leading,spacing:12) {
                        Image(systemName:"figure.strengthtraining.traditional").font(.system(size:46)).foregroundStyle(Style.green)
                        Text("Seu treino.\nSeu ritmo.").font(.largeTitle.bold())
                        Text("Ganhar massa muscular e reduzir gordura, com uma ficha que acompanha sua evolução.").foregroundStyle(.secondary)
                    }.padding(.vertical,14)
                }
                Section("Sobre você") {
                    TextField("Como quer ser chamado?",text:$profile.name).textContentType(.givenName)
                    HStack { Text("Idade"); Spacer(); TextField("Anos",value:$profile.age,format:.number).keyboardType(.numberPad).multilineTextAlignment(.trailing) }
                    Picker("Experiência",selection:$profile.experience) { Text("Começando ou retornando").tag("Começando ou retornando"); Text("Treino com regularidade").tag("Treino com regularidade") }
                }
                Section("Sua rotina") {
                    Picker("Dias por semana",selection:$profile.days) { ForEach(2...4,id:\.self) { Text("\($0) dias").tag($0) } }
                    Picker("Tempo disponível",selection:$profile.minutes) { ForEach([30,45,60],id:\.self) { Text("\($0) minutos").tag($0) } }
                    Picker("Equipamentos",selection:$profile.equipment) { Text("Academia completa").tag("Academia completa"); Text("Halteres e banco").tag("Halteres e banco") }
                }
                Section {
                    Picker("Dor, lesão ou restrição médica?",selection:$profile.restriction) { ForEach(["Não informado","Não","Sim"],id:\.self) { Text($0).tag($0) } }
                    if profile.restriction == "Sim" { TextField("O que precisa ser considerado?",text:$profile.restrictionNotes,axis:.vertical); Text("O modo automático ficará suspenso. Você poderá cadastrar e acompanhar uma ficha definida com um profissional.").foregroundStyle(.orange) }
                } footer: { Text("Indicado para adultos. O aplicativo não avalia sua execução presencialmente nem faz diagnóstico. Informe também condições que limitem o exercício.") }
                Section {
                    Button(store.data.profile.ready ? "Atualizar avaliação e gerar nova ficha" : "Criar minha ficha") {
                        if store.data.profile.ready { confirm = true } else { apply() }
                    }.font(.headline).disabled(!valid || store.data.active != nil || store.readFailed)
                    if store.data.active != nil { Text("Conclua o treino em andamento antes de alterar o perfil.").foregroundStyle(.secondary) }
                } footer: { Text("A ficha gerada é uma proposta inicial para revisão com um profissional. Para reduzir gordura, treino, alimentação e recuperação precisam caminhar juntos; o app não promete um resultado ou prazo.") }
            }
            .navigationTitle("Avaliação inicial").navigationBarTitleDisplayMode(.inline)
            .toolbar { if store.data.profile.ready { ToolbarItem(placement:.cancellationAction) { Button("Cancelar") { dismiss() } } } }
            .confirmationDialog("Substituir a ficha atual?",isPresented:$confirm,titleVisibility:.visible) { Button("Gerar nova ficha",role:.destructive) { apply() } } message: { Text("Suas edições na ficha serão substituídas. O histórico dos treinos será preservado.") }
        }
    }
    private func apply() { profile.ready = true; store.configure(profile); dismiss() }
}
struct TodayView: View {
    @EnvironmentObject var store: TrainingStore
    @State private var selected: Routine? = nil
    @State private var training = false
    @State private var profile = false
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
                        HStack { Label("\(next.exercises.count) exercícios",systemImage:"dumbbell"); Spacer(); Label("~\(store.data.profile.minutes) min",systemImage:"clock") }.font(.subheadline)
                        Button { selected = next } label: { Text("Preparar treino").font(.headline).frame(maxWidth:.infinity).padding(.vertical,9) }.buttonStyle(.borderedProminent).foregroundStyle(.black).disabled(store.readFailed)
                    }.panel()
                } else {
                    VStack(alignment:.leading,spacing:10) { Text("Sua ficha começa aqui").font(.title2.bold()); Text("Complete sua avaliação ou cadastre uma ficha na aba Ficha.").foregroundStyle(.secondary); Button("Abrir avaliação") { profile = true } }.panel()
                }
                VStack(alignment:.leading,spacing:12) {
                    Label("Antes de começar",systemImage:"figure.walk").font(.headline)
                    Text("Reserve alguns minutos para aquecer. Faça séries leves de preparação nos primeiros exercícios. Elas não entram como séries de trabalho.").foregroundStyle(.secondary)
                    Text("Nos dias de corpo inteiro, distribua as sessões com dias de recuperação entre elas. A sequência continua de onde você parou.").font(.subheadline).foregroundStyle(.secondary)
                }.panel()
            }.padding(20)
        }.background(Style.background)
        .toolbar(.hidden,for:.navigationBar)
        .sheet(item:$selected) { r in CheckInView(routine:r) { training = true } }
        .sheet(isPresented:$training) { ActiveWorkoutView() }
        .sheet(isPresented:$profile) { ProfileView(initial:store.data.profile) }
    }
    private func stat(_ value: String,_ label: String) -> some View { VStack(alignment:.leading,spacing:5) { Text(value).font(.title.bold()).foregroundStyle(Style.green); Text(label).font(.subheadline).foregroundStyle(.secondary) }.panel() }
}

struct PlanView: View {
    @EnvironmentObject var store: TrainingStore
    var body: some View {
        List {
            Section { Text("Sua ficha é editável. Ajuste exercícios, séries, repetições e intervalos com orientação. Cargas ficam no registro de cada sessão.").font(.subheadline).foregroundStyle(.secondary) }
            ForEach(store.data.routines) { r in NavigationLink { RoutineView(id:r.id) } label: { VStack(alignment:.leading,spacing:6) { Text(r.name).font(.headline); Text("\(r.exercises.count) exercícios · \(r.exercises.reduce(0) { $0+$1.sets }) séries").foregroundStyle(.secondary) } } }
            Section {
                Button { store.data.routines.append(Routine(name:"Meu treino",subtitle:"Ficha personalizada",exercises:[])); store.save() } label: { Label("Criar treino",systemImage:"plus") }.disabled(store.readFailed)
                ShareLink(item:store.planText) { Label("Compartilhar ficha",systemImage:"square.and.arrow.up") }.disabled(store.data.routines.isEmpty)
            }
        }.navigationTitle("Minha ficha")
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
                    Section("Exercícios · toque para ajustar") {
                        ForEach(store.data.routines[i].exercises) { p in
                            Button { edit = p } label: { VStack(alignment:.leading,spacing:6) { Text(p.exercise.name).foregroundStyle(.primary).font(.headline); Text("\(p.sets) × \(p.lower)–\(p.upper) · \(p.rest)s · \(p.exercise.group)").font(.subheadline).foregroundStyle(.secondary) } }
                        }.onDelete { set in store.data.routines[i].exercises.remove(atOffsets:set); store.save() }.onMove { from,to in store.data.routines[i].exercises.move(fromOffsets:from,toOffset:to); store.save() }
                        Button("Adicionar exercício",systemImage:"plus") { add = true }
                    }
                    Section { Button("Preparar este treino") { check = true }.disabled(store.data.routines[i].exercises.isEmpty || store.data.active != nil); Button("Excluir treino",role:.destructive) { remove = true } }
                }
                .sheet(isPresented:$check) { CheckInView(routine:store.data.routines[i]) { training = true } }
            } else { ContentUnavailableView("Treino removido",systemImage:"list.bullet") }
        }
        .navigationTitle("Editar ficha").navigationBarTitleDisplayMode(.inline)
        .toolbar { EditButton() }
        .sheet(isPresented:$add) { ExercisePicker { exercise in if let i = index { store.data.routines[i].exercises.append(Prescription(exercise:exercise)); store.save() } } }
        .sheet(item:$edit) { p in PrescriptionEditor(initial:p) { updated in if let i = index, let j = store.data.routines[i].exercises.firstIndex(where:{ $0.id == p.id }) { store.data.routines[i].exercises[j] = updated; store.save() } } }
        .sheet(isPresented:$training) { ActiveWorkoutView() }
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
                    HStack { Text("Menor aumento disponível (kg)"); TextField("kg",value:$p.increment,format:.number).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
                } header: { Text("Prescrição") } footer: { Text("O incremento permite avaliar pequenos avanços. Registre sempre a carga com a mesma convenção: por halter ou carga total do aparelho.") }
            }.sheet(isPresented:$guide) { ExerciseGuideView(exercise:p.exercise) }.navigationTitle("Ajustar exercício").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Cancelar") { dismiss() } }; ToolbarItem(placement:.confirmationAction) { Button("Salvar") { save(p); dismiss() }.disabled(!p.increment.isFinite || p.increment < 0.1 || p.increment > 20) } }
        }
    }
}
