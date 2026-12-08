import SwiftUI
import Charts
import UniformTypeIdentifiers
import UserNotifications

struct ProgressViewScreen: View {
    @EnvironmentObject var store: TrainingStore
    @State private var measurement = false
    @State private var selected = ""
    var exerciseIDs: [String] { Array(Set(store.data.sessions.flatMap { $0.exercises.filter { $0.sets.contains(where: { $0.done }) }.map { $0.prescription.exercise.id } })).sorted() }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:20) {
                Text("Evolução de verdade").font(.largeTitle.bold())
                Text("Consistência, força e medidas. Um número isolado não conta toda a história.").foregroundStyle(.secondary)
                if store.data.sessions.isEmpty { ContentUnavailableView("Seu histórico de musculação começa aqui",systemImage:"chart.xyaxis.line",description:Text("Conclua uma sessão para acompanhar cargas e frequência.")) }
                else {
                    VStack(alignment:.leading,spacing:12) {
                        Text("Carga por exercício").font(.headline)
                        Picker("Exercício",selection:$selected) { Text("Selecione").tag(""); ForEach(exerciseIDs,id:\.self) { id in Text(Catalog.get(id).name).tag(id) } }.pickerStyle(.menu)
                        if !selected.isEmpty { loadChart }
                        Text("Maior carga registrada em cada sessão, com a mesma convenção de peso e aparelho. Não representa uma medida direta de hipertrofia.").font(.caption).foregroundStyle(.secondary)
                    }.panel()
                }
                CardioHistoryView()
                VStack(alignment:.leading,spacing:12) {
                    HStack { Text("Peso e cintura").font(.headline); Spacer(); Button("Registrar",systemImage:"plus") { measurement = true } }
                    if store.data.measurements.isEmpty { Text("Opcional. Use condições semelhantes ao medir.").foregroundStyle(.secondary) }
                    else {
                        Chart(store.data.measurements.sorted { $0.date < $1.date }) { m in LineMark(x:.value("Data",m.date),y:.value("kg",m.weight)).foregroundStyle(Style.green); PointMark(x:.value("Data",m.date),y:.value("kg",m.weight)).foregroundStyle(Style.green) }.frame(height:160).chartYScale(domain:.automatic(includesZero:false))
                        ForEach(store.data.measurements.sorted { $0.date > $1.date }.prefix(5)) { m in HStack { Text(m.date,style:.date).font(.subheadline); Spacer(); Text("\(number(m.weight)) kg"); if let w = m.waist { Text("· \(number(w)) cm").foregroundStyle(.secondary) }; Button(role:.destructive) { store.data.measurements.removeAll { $0.id == m.id }; store.save() } label: { Image(systemName:"trash").frame(width:44,height:44) }.accessibilityLabel("Excluir medida de \(m.date.formatted(date:.numeric,time:.omitted))") } }
                    }
                }.panel()
                Text("Últimos treinos").font(.title2.bold())
                ForEach(store.data.sessions.sorted { $0.started > $1.started }) { s in NavigationLink { SessionDetail(sessionID:s.id) } label: { HStack { VStack(alignment:.leading,spacing:6) { Text(s.name).font(.headline).foregroundStyle(.primary); Text(s.started,style:.date).font(.subheadline).foregroundStyle(.secondary) }; Spacer(); VStack(alignment:.trailing,spacing:6) { Text("\(s.completedSets) séries"); Text("\(s.minutes) min").foregroundStyle(.secondary) } }.panel() }.buttonStyle(.plain) }
            }.padding(20)
        }.background(Style.background).toolbar(.hidden,for:.navigationBar)
        .sheet(isPresented:$measurement) { MeasurementView() }
    }
    private var loadChart: some View {
        let points = Coach.records(selected,store.data.sessions).reversed().compactMap { s,e -> LoadPoint? in guard let maxLoad = e.sets.filter({ $0.done && $0.valid }).compactMap(\.load).max() else { return nil }; return LoadPoint(id:s.id,date:s.started,load:maxLoad) }
        return Chart(points) { p in LineMark(x:.value("Data",p.date),y:.value("kg",p.load)).foregroundStyle(Style.green); PointMark(x:.value("Data",p.date),y:.value("kg",p.load)).foregroundStyle(Style.green) }.frame(height:180).chartYScale(domain:.automatic(includesZero:false))
    }
}
struct LoadPoint: Identifiable { let id: UUID; let date: Date; let load: Double }
struct MeasurementView: View {
    @EnvironmentObject var store: TrainingStore
    @Environment(\.dismiss) var dismiss
    @State private var weight: Double? = nil
    @State private var waist: Double? = nil
    @State private var date = Date()
    var valid: Bool { guard let w = weight else { return false }; return w.isFinite && (20...350).contains(w) && (waist == nil || (30...250).contains(waist!)) }
    var body: some View {
        NavigationStack { Form {
            DatePicker("Data",selection:$date,in:...Date(),displayedComponents:.date)
            HStack { Text("Peso (kg)"); TextField("kg",value:$weight,format:.number).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
            HStack { Text("Cintura (cm, opcional)"); TextField("cm",value:$waist,format:.number).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
        }.navigationTitle("Registrar medidas").toolbar { ToolbarItem(placement:.cancellationAction) { Button("Cancelar") { dismiss() } }; ToolbarItem(placement:.confirmationAction) { Button("Salvar") { if let w = weight { store.data.measurements.append(Measurement(date:date,weight:w,waist:waist)); store.save(); dismiss() } }.disabled(!valid || store.readFailed) } } }
    }
}
struct SessionDetail: View {
    @EnvironmentObject var store: TrainingStore
    @Environment(\.dismiss) var dismiss
    let sessionID: UUID
    @State private var delete = false
    var body: some View {
        List {
            if let s = store.data.sessions.first(where:{ $0.id == sessionID }) {
                Section { Text(s.name).font(.title2.bold()); Text(s.started,style:.date); Text("\(s.completedSets) séries · \(s.minutes) min · \(number(s.volume)) kg de volume registrado").font(.subheadline); Text("Volume = carga anotada × repetições. Peso corporal e diferenças entre aparelhos limitam a comparação.").font(.caption).foregroundStyle(.secondary) }
                ForEach(s.exercises) { e in Section(e.prescription.exercise.name) {
                    if e.pain { Label("Dor registrada",systemImage:"exclamationmark.triangle").foregroundStyle(.orange) }
                    ForEach(Array(e.sets.enumerated()),id:\.element.id) { i,set in HStack { Text("Série \(i+1)"); Spacer(); if set.done { Text("\(number(set.load ?? 0)) kg × \(set.reps ?? 0)"); Text("Sobra: \(set.rir.map(String.init) ?? "—")").foregroundStyle(.secondary) } else { Text("Não realizada").foregroundStyle(.secondary) } }.font(.subheadline) }
                } }
                if let hr = s.watchAverageHR { Section("Apple Watch") { Text("Frequência média: \(Int(hr)) bpm"); if let kcal = s.watchEnergy { Text("Energia estimada pelo Watch: \(Int(kcal)) kcal") } } }
                if !s.note.isEmpty { Section("Anotações") { Text(s.note) } }
                Section { Button("Excluir sessão",role:.destructive) { delete = true } }
            }
        }.navigationTitle("Registro").navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Excluir esta sessão?",isPresented:$delete,titleVisibility:.visible) { Button("Excluir sessão",role:.destructive) { store.data.sessions.removeAll { $0.id == sessionID }; store.save(); dismiss() } } message: { Text("Ela deixará de fazer parte do histórico e das recomendações. Exporte uma cópia se precisar preservá-la.") }
    }
}
struct SettingsView: View {
    @EnvironmentObject var store: TrainingStore
    @State private var profile = false
    @State private var gym = false
    @State private var export = false
    @State private var importing = false
    @State private var pending: AppData? = nil
    @State private var confirmImport = false
    @State private var notice: String? = nil
    @State private var backup = BackupDocument(bytes:Data())
    var body: some View {
        Form {
            Section("Seu perfil") {
                LabeledContent("Objetivo",value:"Massa muscular + reduzir gordura")
                LabeledContent("Disponibilidade",value:"\(store.data.profile.days) dias · \(store.data.profile.minutes) min")
                Button("Rever avaliação e ficha") { profile = true }
                Button("Minha academia · Technogym Selection") { gym = true }
            }
            Section("Apple Watch e Saúde") { NavigationLink { WatchStatusView() } label: { Label("Batimentos e Apple Saúde",systemImage:"heart.fill") } }
            Section("Durante o treino") {
                Button("Ativar aviso de fim do descanso") { Task { do { let accepted = try await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound]); notice = accepted ? "Avisos ativados. O tempo continua mesmo com o app fechado; o iOS controla a entrega da notificação." : "Avisos não autorizados. Você pode liberar em Ajustes do iPhone. O cronômetro dentro do app continua funcionando." } catch { notice = error.localizedDescription } } }
            }
            Section {
                Button("Exportar meus dados",systemImage:"square.and.arrow.up") { backup = store.export(); export = true }.disabled(store.readFailed)
                Button("Restaurar cópia",systemImage:"square.and.arrow.down") { importing = true }
                ShareLink(item:store.planText) { Label("Compartilhar ficha",systemImage:"square.and.arrow.up") }
            } header: { Text("Seus registros") } footer: { Text("Os dados ficam neste iPhone. Não há sincronização entre aparelhos. Exporte uma cópia antes de excluir ou reinstalar o aplicativo. O arquivo exportado contém seus registros pessoais; compartilhe com cuidado.") }
            Section("Como o Ritmo recomenda") {
                Text("A ficha é gerada por regras locais com base em experiência, tempo e equipamentos. As sugestões de carga consideram duas sessões completas, repetições de sobra e ausência de dor. Não há aumento automático.")
                Text("O chat usa a IA local da Apple quando disponível. Suas respostas são orientações de apoio e podem errar; não alteram a ficha automaticamente.")
                Link("Referência: intensidade dos aeróbicos · CDC",destination:URL(string:"https://www.cdc.gov/physical-activity-basics/measuring/index.html")!)
                Link("Referência: treinamento de força · ACSM 2026",destination:URL(string:"https://acsm.org/resistance-training-guidelines-update-2026/")!)
                Text("As regras específicas do aplicativo são escolhas conservadoras de implementação, não um protocolo validado pela ACSM. Valide sua ficha com um profissional de educação física.").font(.caption).foregroundStyle(.secondary)
            }
            Section { Text("Ritmo 1.5 · iPhone\nFunciona offline. Não mede gordura corporal nem avalia execução pela câmera. Calorias, quando disponíveis, são estimativas do Apple Watch.").foregroundStyle(.secondary) }
        }.navigationTitle("Ajustes")
        .sheet(isPresented:$profile) { ProfileView(initial:store.data.profile) }
        .sheet(isPresented:$gym) { GymSetupView(initial:store.data.profile.gym) }
        .fileExporter(isPresented:$export,document:backup,contentType:.json,defaultFilename:"Ritmo-backup") { result in if case .failure(let e) = result { notice = "Exportação não concluída: \(e.localizedDescription)" } }
        .fileImporter(isPresented:$importing,allowedContentTypes:[.json]) { result in
            do {
                let url = try result.get(); let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }
                let bytes = try Data(contentsOf:url)
                guard bytes.count <= 20_000_000 else { throw CocoaError(.fileReadTooLarge) }
                let value = try JSONDecoder().decode(AppData.self,from:bytes)
                guard Coach.validate(value) else { throw CocoaError(.fileReadCorruptFile) }
                pending = value; confirmImport = true
            } catch { notice = "Cópia inválida ou inacessível. Os dados atuais foram preservados." }
        }
        .confirmationDialog("Substituir os registros pela cópia?",isPresented:$confirmImport,titleVisibility:.visible) { Button("Restaurar cópia",role:.destructive) { if let p = pending { do { try store.restore(p); notice = "Cópia restaurada." } catch { notice = "Falha ao restaurar. \(error.localizedDescription)" } }; pending = nil } } message: { Text("Isso substitui a ficha, o histórico e o treino em andamento. Exporte os dados atuais antes, se quiser preservá-los.") }
        .alert("Ritmo",isPresented:Binding(get:{ notice != nil },set:{ if !$0 { notice = nil } })) { Button("OK") { notice = nil } } message: { Text(notice ?? "") }
    }
}
