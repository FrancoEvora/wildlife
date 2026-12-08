import SwiftUI

struct CardioPreferenceFields: View {
    @Binding var preferences: CardioPreferences
    var body: some View {
        Section("Aeróbicos com a Arisa") {
            Toggle("Incluir atividades aeróbicas",isOn:$preferences.enabled).accessibilityIdentifier("cardio-enabled")
            Text("Escolha somente atividades que você consegue praticar e equipamentos disponíveis. Bike indoor e elíptico não são presumidos pela marca da academia.").font(.caption).foregroundStyle(.secondary)
        }
        if preferences.enabled {
            Section("Atividades disponíveis") {
                ForEach(CardioActivity.allCases) { activity in
                    Button {
                        if preferences.activities.contains(activity) { preferences.activities.removeAll { $0 == activity } }
                        else { preferences.activities.append(activity) }
                    } label: {
                        Label(activity.name,systemImage:preferences.activities.contains(activity) ? "checkmark.circle.fill" : "circle")
                    }.accessibilityIdentifier("cardio-choice-\(activity.rawValue)").accessibilityValue(preferences.activities.contains(activity) ? "Selecionada" : "Não selecionada")
                }
            }
            Section("Como encaixar na semana") {
                Picker("Quando",selection:$preferences.placement) { ForEach(CardioPlacement.allCases,id:\.self) { Text($0.rawValue).tag($0) } }
                Toggle("Já faço aeróbicos regularmente",isOn:$preferences.regular).accessibilityIdentifier("cardio-regular")
                Text(preferences.placement == .afterStrength ? "O tempo total escolhido inclui musculação e aeróbico. A Arisa reserva tempo para ambos." : "A Arisa sugere dois dias adicionais de aeróbico; os dias de musculação permanecem os que você escolheu.").font(.caption).foregroundStyle(.secondary)
                Text("Começo com sessões curtas, sem tiros ou esforço máximo. A intensidade usa uma escala de esforço de 0 a 10 e sua capacidade de conversar, sem depender dos batimentos.").font(.caption).foregroundStyle(.secondary)
                if preferences.activities.isEmpty { Text("Selecione pelo menos uma atividade.").foregroundStyle(.orange) }
            }
        }
    }
}

struct CardioPlanSummary: View {
    let plan: CardioPrescription
    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            Label("\(plan.activity.name) · \(plan.minutes) min",systemImage:plan.activity.symbol).font(.headline)
            Text(plan.outline).font(.subheadline)
            Text(plan.intensity).font(.caption).foregroundStyle(.secondary)
        }.accessibilityElement(children:.combine)
    }
}

struct CardioHubView: View {
    @EnvironmentObject var store: TrainingStore
    @State private var selected: CardioPrescription? = nil
    @State private var training = false
    @State private var assessment = false
    private var nextPlan: CardioPrescription? { CardioCoach.prescription(store.data.profile,index:(store.data.cardioSessions ?? []).count,separate:store.data.profile.cardio?.placement == .separate) }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:20) {
                Text("Movimento além da musculação").font(.largeTitle.bold())
                Text("Caminhada, bike indoor, esteira e elíptico. Tempo e esforço têm registros próprios; não viram séries ou carga em kg.").foregroundStyle(.secondary)
                if let active = store.data.activeCardio {
                    VStack(alignment:.leading,spacing:12) {
                        Text("Aeróbico em andamento").font(.headline)
                        Text(active.plan.activity.name)
                        Button("Continuar aeróbico") { training = true }.buttonStyle(.borderedProminent).foregroundStyle(.black).accessibilityIdentifier("cardio-resume-session")
                    }.panel()
                } else if let nextPlan {
                    if let pending = store.data.pendingCardio {
                        VStack(alignment:.leading,spacing:12) {
                            Text("Aeróbico da última sessão de força").font(.caption.bold()).foregroundStyle(Style.green)
                            CardioPlanSummary(plan:pending)
                            Button("Preparar aeróbico da ficha") { selected = pending }.disabled(store.data.active != nil)
                        }.panel()
                    }
                    VStack(alignment:.leading,spacing:12) {
                        Text("Próxima atividade sugerida").font(.caption.bold()).foregroundStyle(Style.green)
                        CardioPlanSummary(plan:nextPlan)
                        Button("Preparar aeróbico") { selected = nextPlan }.buttonStyle(.borderedProminent).foregroundStyle(.black).disabled(store.data.active != nil || store.readFailed).accessibilityIdentifier("cardio-prepare")
                        Text(store.data.profile.weeklyOutline).font(.caption).foregroundStyle(.secondary)
                    }.panel()
                    VStack(alignment:.leading,spacing:12) {
                        Text("Escolher outra atividade confirmada").font(.headline)
                        ForEach(store.data.profile.cardio?.activities ?? []) { activity in
                            Button(activity.name,systemImage:activity.symbol) { var p = nextPlan; p.id = UUID(); p.activity = activity; selected = p }.disabled(store.data.active != nil || store.readFailed)
                        }
                    }.panel()
                } else {
                    Text("Inclua as atividades na avaliação para a Arisa definir seu tempo e intensidade. Dor, restrições e alertas também suspendem a geração dos aeróbicos.").foregroundStyle(.secondary).panel()
                }
                if store.data.active != nil { Text("Conclua a sessão de musculação antes de iniciar o aeróbico. O registro de cada atividade ficará separado.").foregroundStyle(.orange) }
                Button("Ajustar avaliação e atividades") { assessment = true }.accessibilityIdentifier("cardio-assessment")
                CardioHistoryView()
            }.padding(20)
        }.background(Style.background).navigationTitle("Aeróbicos").navigationBarTitleDisplayMode(.inline)
        .sheet(item:$selected) { plan in CardioStartView(plan:plan) { training = true } }
        .fullScreenCover(isPresented:$training) { CardioWorkoutView() }
        .sheet(isPresented:$assessment) { ProfileView(initial:store.data.profile,startAt:1) }
    }
}

struct CardioStartView: View {
    @EnvironmentObject var store: TrainingStore
    @Environment(\.dismiss) private var dismiss
    let plan: CardioPrescription
    let didStart: () -> Void
    @State private var check = CheckIn()
    var body: some View {
        NavigationStack {
            Form {
                Section { CardioPlanSummary(plan:plan); Text(plan.activity.guidance) }
                Section("Como você está agora?") {
                    Picker("Disposição",selection:$check.energy) { Text("Baixa").tag(2); Text("Normal").tag(3); Text("Boa").tag(4) }
                    Toggle("Estou com dor ou lesão ativa",isOn:$check.pain).accessibilityIdentifier("cardio-pain")
                    Toggle("Dor no peito, tontura intensa ou falta de ar incomum",isOn:$check.alarm).accessibilityIdentifier("cardio-alarm")
                    if check.pain || check.alarm { Text("Não inicie. Procure avaliação; com sintomas de alerta agora, procure atendimento urgente.").foregroundStyle(.orange) }
                    else if check.light { Text("Hoje o aeróbico será reduzido a no máximo 10 minutos, em esforço leve. Se não estiver bem, descanse.").foregroundStyle(.secondary) }
                }
                Section {
                    Text("Confirme que está pronto e então comece a se mover. O cronômetro mede o tempo desde o início; pause quando parar. Não controla a máquina nem mede distância ou calorias.").font(.caption)
                    Button("Iniciar aeróbico") {
                        if store.changeCardio({ $0.beginCardio(plan,check:check) }) {
                            dismiss(); DispatchQueue.main.asyncAfter(deadline:.now()+0.4) { didStart() }
                        }
                    }.disabled(check.pain || check.alarm || !store.data.profile.eligible || store.data.active != nil || store.data.activeCardio != nil || store.readFailed).accessibilityIdentifier("cardio-start")
                }
            }.navigationTitle("Antes do aeróbico").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Cancelar") { dismiss() } } }
        }
    }
}

struct CardioWorkoutView: View {
    @EnvironmentObject var store: TrainingStore
    @Environment(\.dismiss) private var dismiss
    @State private var finishing = false
    @State private var discard = false
    @State private var effort = -1
    @State private var note = ""
    @State private var actualMinutes: Double? = nil
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:20) {
                    if let session = store.data.activeCardio {
                        Label(session.plan.activity.name,systemImage:session.plan.activity.symbol).font(.largeTitle.bold())
                        TimelineView(.periodic(from:.now,by:1)) { context in
                            let seconds = Int(min(21600,session.elapsed(at:context.date)))
                            VStack(alignment:.leading,spacing:12) {
                                Text(String(format:"%02d:%02d",seconds/60,seconds%60)).font(.system(size:56,weight:.bold,design:.rounded)).monospacedDigit().foregroundStyle(Style.green).accessibilityIdentifier("cardio-timer")
                                Text(session.runningSince == nil ? "Cronômetro pausado" : session.plan.phase(at:Double(seconds))).font(.headline).accessibilityIdentifier("cardio-phase")
                                ProgressView(value:min(Double(seconds),Double(session.plan.minutes*60)),total:Double(session.plan.minutes*60))
                                Text("Planejado: \(session.plan.minutes) min · o tempo realizado será confirmado ao salvar").font(.caption).foregroundStyle(.secondary)
                                HStack {
                                    Button(session.runningSince == nil ? "Retomar" : "Pausar") {
                                        store.changeCardio { d in
                                            if d.activeCardio?.runningSince == nil { d.activeCardio?.resume() } else { d.activeCardio?.pause() }
                                            return true
                                        }
                                    }.buttonStyle(.borderedProminent).foregroundStyle(.black).disabled(session.discomfort).accessibilityIdentifier("cardio-pause")
                                    Button("Concluir") { store.changeCardio { $0.activeCardio?.pause(); return true }; actualMinutes = nil; finishing = true }.disabled(seconds == 0).accessibilityIdentifier("cardio-finish")
                                }
                            }.panel()
                        }
                        Text(session.plan.outline).font(.headline)
                        Text(session.plan.activity.guidance).foregroundStyle(.secondary)
                        Text("Mantenha o esforço planejado. Se precisar interromper a conversa para respirar, reduza. Não persiga um número de batimentos.").font(.subheadline)
                        if session.discomfort { Text("Sessão interrompida por dor ou mal-estar. Não retome para cumprir a meta. Procure avaliação; com dor no peito, desmaio ou falta de ar incomum, procure atendimento urgente.").foregroundStyle(.orange).panel() }
                        else {
                            Button("Senti dor ou mal-estar · interromper",role:.destructive) {
                                store.changeCardio { $0.activeCardio?.pause(); $0.activeCardio?.discomfort = true; return true }
                            }.accessibilityIdentifier("cardio-stop-pain")
                        }
                        PulseCard(settingsID:"cardio-pulse-settings")
                        Text("O cronômetro continua com o iPhone bloqueado. Pause ao parar de se exercitar. Para registrar a atividade no Apple Saúde, use o app Treino da Apple no Watch; esta sessão fica no histórico do Ritmo.").font(.caption).foregroundStyle(.secondary)
                        Button("Descartar aeróbico",role:.destructive) { discard = true }
                    }
                }.padding(20)
            }.background(Style.background).navigationTitle("Aeróbico").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Salvar e sair") { store.save(); dismiss() } } }
            .sheet(isPresented:$finishing) {
                NavigationStack {
                    Form {
                        Section {
                            Text("Confirme o tempo em que você realmente se movimentou. Pausas registradas foram descontadas.")
                            Text("Tempo registrado: \(number((store.data.activeCardio?.accumulated ?? 0)/60)) min").accessibilityIdentifier("cardio-recorded-time")
                            TextField("Corrigir minutos, se necessário",value:$actualMinutes,format:.number).keyboardType(.decimalPad).accessibilityIdentifier("cardio-actual-minutes")
                            Text("Se o cronômetro ficou ligado enquanto você estava parado, informe um tempo menor. Nunca registramos a meta planejada como realizada automaticamente.").font(.caption).foregroundStyle(.secondary)
                            Picker("Esforço percebido",selection:$effort) { Text("Não sei").tag(-1); ForEach(0...10,id:\.self) { Text("\($0) de 10").tag($0) } }
                            TextField("Anotações",text:$note,axis:.vertical)
                            Button("Salvar atividade") {
                                if store.changeCardio({ $0.finishCardio(effort:effort < 0 ? nil : effort,note:note,actualSeconds:actualMinutes.map { $0*60 }) }) { finishing = false; dismiss() }
                            }.disabled(actualMinutes.map { !$0.isFinite || $0 <= 0 || $0*60 > (store.data.activeCardio?.accumulated ?? 0) } ?? false).accessibilityIdentifier("cardio-save")
                        }
                    }.navigationTitle("Registrar aeróbico").navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Voltar") { finishing = false } } }
                }
            }
            .confirmationDialog("Descartar este aeróbico?",isPresented:$discard,titleVisibility:.visible) { Button("Descartar",role:.destructive) { if store.changeCardio({ $0.activeCardio = nil; return true }) { dismiss() } } }
        }
    }
}

struct CardioHistoryView: View {
    @EnvironmentObject var store: TrainingStore
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            Text("Aeróbicos registrados").font(.title2.bold())
            Text("\(number(CardioCoach.weeklySeconds(store.data)/60)) min nesta semana").foregroundStyle(Style.green).accessibilityIdentifier("cardio-weekly")
            ForEach((store.data.cardioSessions ?? []).sorted { $0.started > $1.started }.prefix(12)) { s in
                VStack(alignment:.leading,spacing:6) {
                    Label(s.plan.activity.name,systemImage:s.plan.activity.symbol).font(.headline)
                    Text("\(s.started.formatted(date:.abbreviated,time:.shortened)) · \(number(s.accumulated/60)) min realizados").font(.subheadline)
                    Text("Meta: \(s.plan.minutes) min · esforço: \(s.effort.map { "\($0)/10" } ?? "não informado")").font(.caption).foregroundStyle(.secondary)
                    if s.discomfort { Text("Interrompido por dor ou mal-estar").foregroundStyle(.orange) }
                    if !s.note.isEmpty { Text(s.note).font(.caption) }
                }.panel()
            }
        }
    }
}

extension TrainingStore {
    @discardableResult func changeCardio(_ change: (inout AppData) -> Bool) -> Bool {
        guard !readFailed else { return false }
        let before = data
        guard change(&data) else { data = before; return false }
        if save() { return true }; data = before; return false
    }
}
