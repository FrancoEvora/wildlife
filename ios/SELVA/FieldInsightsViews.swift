import SwiftUI
import Charts

struct FieldStatisticsView: View {
    @ObservedObject private var journal = FieldJournal.shared
    @ObservedObject private var species = TaxonomyLookup.shared
    @ObservedObject private var equipment = EquipmentStore.shared
    @State private var sessions: [FieldSession] = []
    @State private var year = Calendar.current.component(.year, from: Date())
    @State private var loading = false
    @State private var exportURL: URL?
    @State private var status = ""
    private var years: [Int] {
        Array(Set(sessions.map { Calendar.current.component(.year, from: $0.startedAt) } + species.identifications.map { Calendar.current.component(.year, from: $0.observationDate) } + equipment.observations.map { Calendar.current.component(.year, from: $0.measuredAt) } + [Calendar.current.component(.year, from: Date())])).sorted(by: >)
    }
    private var report: FieldReport { FieldReport.build(sessions: sessions, identifications: species.identifications, year: year) }
    private var measured: [LensObservation] { equipment.observations.filter { Calendar.current.component(.year, from: $0.measuredAt) == year } }
    var body: some View {
        let report = self.report
        List {
            Section {
                Picker("Ano", selection: $year) { ForEach(years, id: \.self) { Text(String($0)).tag($0) } }
                if loading { ProgressView("Lendo diários…") }
                LabeledContent("Saídas", value: String(report.trips))
                LabeledContent("Percursos importados, fora dos totais", value: String(report.importedRoutes))
                LabeledContent("Distância", value: String(format: "%.2f km", report.distanceMeters / 1000))
                LabeledContent("Tempo com GPS contínuo", value: String(format: "%.1f h", report.gpsSeconds / 3600))
                LabeledContent("Fotos registradas", value: String(report.photos))
                LabeledContent("Disparos estimados", value: String(report.estimatedClicks))
                LabeledContent("Ocorrências de campo", value: String(report.occurrences))
                Text("Disparos estimados somam apenas trilhas que armazenaram o contador; não incluem sessões antigas sem essa coleta.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Fotos por mês") {
                Chart(report.months) { month in
                    BarMark(x: .value("Mês", month.id), y: .value("Fotos", month.photos)).foregroundStyle(Color.red)
                }.chartXScale(domain: 0.5...12.5).frame(height: 180)
                    .chartXAxis { AxisMarks(values: Array(1...12)) }
            }
            Section("Horários dos registros fotográficos") {
                Chart(Array(report.hours.enumerated()), id: \.offset) { hour in
                    BarMark(x: .value("Hora", hour.offset), y: .value("Fotos", hour.element)).foregroundStyle(Color.orange)
                }.frame(height: 160)
                Text("Horas locais do recebimento no iPhone. A quantidade de registros depende do tempo que você fotografou em cada horário; o gráfico não mede atividade da fauna.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Biodiversidade e equipamento") {
                LabeledContent("Nomes distintos no caderno", value: String(report.namedSpecies))
                LabeledContent("Observações confirmadas por você", value: String(report.confirmedObservations))
                LabeledContent("Hipóteses", value: String(report.hypotheses))
                LabeledContent("Medições de imagem salvas no ano", value: String(measured.count))
                NavigationLink("Comparar resultados por lente") { EquipmentLabView() }
            }
            Section("Relatório") {
                Button("Preparar relatório em texto") { export(kind: "txt") }
                Button("Preparar tabela mensal CSV") { export(kind: "csv") }
                if let exportURL { ShareLink("Compartilhar relatório", item: exportURL) }
                if !status.isEmpty { Text(status).font(.caption) }
                Text("Saídas do Wildlife agrupadas pelo ano e mês de início, incluindo seus registros. Percursos importados ficam fora dos totais. O caderno usa a data da observação. Nenhuma coordenada é incluída nesses relatórios.").font(.caption).foregroundStyle(.secondary)
                Text(journal.storageStatus).font(.caption).foregroundStyle(.secondary)
            }
        }.navigationTitle("Estatísticas de campo")
            .task { await reload() }.refreshable { await reload() }
            .onChange(of: year) { _, _ in exportURL = nil }
    }
    private func reload() async {
        guard !loading else { return }; loading = true
        sessions = await journal.sessionsSnapshot(); loading = false; exportURL = nil
    }
    private func export(kind: String) {
        let contents = kind == "csv" ? report.csv : report.text
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Wildlife-relatorio-\(year)-\(UUID().uuidString).\(kind)")
        do { try contents.write(to: url, atomically: true, encoding: .utf8); exportURL = url; status = "Relatório preparado com os registros salvos." }
        catch { status = "Não foi possível preparar o relatório: \(error.localizedDescription)" }
    }
}

struct PhotographyAssistantView: View {
    @ObservedObject private var camera = CameraSession.shared
    @ObservedObject private var analysis = ImageAnalysisStore.shared
    @State private var subject = PhotographySubject.flight
    @State private var focal = 400.0
    @State private var crop = 1.0
    @State private var tripod = false
    @State private var review = false
    private var advice: PhotographyAdvice {
        PhotographyAdvisor.advice(subject: subject, focalMM: focal, crop: crop, tripod: tripod,
            iso: Double(camera.iso), whitePercent: analysis.result?.metrics.highlightClippingPercent,
            blackPercent: analysis.result?.metrics.shadowClippingPercent)
    }
    var body: some View {
        Form {
            Section("Preparar a fotografia") {
                Picker("Assunto", selection: $subject) { ForEach(PhotographySubject.allCases) { Text($0.rawValue).tag($0) } }
                HStack { Text("Focal real (mm)"); TextField("400", value: $focal, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
                Picker("Sensor / recorte", selection: $crop) { Text("Full frame").tag(1.0); Text("APS-C 1,6×").tag(1.6); Text("APS-C 1,5×").tag(1.5); Text("2×").tag(2.0) }
                Toggle("Tripé ou apoio estável", isOn: $tripod)
            }
            Section("Orientações para esta situação") {
                ForEach(Array(advice.paragraphs.enumerated()), id: \.offset) { _, text in Text(text).font(.subheadline) }
                Text("Orientações locais baseadas nas informações selecionadas e nas medições disponíveis. Não são uma identificação da cena nem garantia de nitidez.").font(.caption).foregroundStyle(.secondary)
            }
            if let result = analysis.result {
                Section("Referência de imagem") {
                    Text(result.sourceName).font(.caption)
                    Text(result.isPreview ? "Os dados de exposição acima usam uma prévia JPEG." : "Os dados de exposição acima usam a imagem analisada no iPhone.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Section {
                Button("Revisar perfil na câmera") { camera.profile = advice.profile; review = true }
                    .disabled(camera.active || CameraControl.shared.busy)
                if camera.active { Text("Pause a sessão para rever os ajustes da câmera.").font(.caption).foregroundStyle(.secondary) }
                NavigationLink("Planejar a luz e os horários") { LightPlanningView() }
                NavigationLink("Calcular profundidade de campo") { EquipmentLabView() }
            }
        }.navigationTitle("Assistente fotográfico")
            .sheet(isPresented: $review) {
                NavigationStack {
                    CameraControlsView(address: camera.address, profile: advice.profile).navigationTitle("Revisar na câmera")
                        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Concluir") { review = false } } }
                }
            }
    }
}
