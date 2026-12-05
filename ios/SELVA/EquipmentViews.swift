import SwiftUI
import Charts

struct EquipmentLabView: View {
    @ObservedObject private var store = EquipmentStore.shared
    @State private var editing: EquipmentItem?
    @State private var deleting: EquipmentItem?
    @State private var search = ""
    @State private var exportURL: URL?
    var body: some View {
        List {
            Section {
                NavigationLink { OpticsCalculatorView() } label: { Label("Profundidade de campo e enquadramento", systemImage: "viewfinder") }
                NavigationLink { LensHistoryView(equipmentID: nil) } label: { Label("Histórico das medições", systemImage: "chart.xyaxis.line") }
                NavigationLink { BurstReviewView() } label: { Label("Comparar sequência de fotos", systemImage: "square.stack.3d.up") }
            }
            Section("Meu equipamento") {
                if filtered.isEmpty { Text("Cadastre lentes, câmeras, extensores e filtros, inclusive os manuais.").foregroundStyle(.secondary) }
                ForEach(filtered) { item in
                    NavigationLink { EquipmentDetailView(item: item) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.name).font(.headline)
                            Text(item.kind.title + (item.manualFocus ? " · manual" : "")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .swipeActions {
                        Button(role: .destructive) { deleting = item } label: { Label("Excluir", systemImage: "trash") }
                        Button { editing = item } label: { Label("Editar", systemImage: "pencil") }.tint(.blue)
                    }
                    .contextMenu {
                        Button("Editar") { editing = item }
                        Button("Excluir equipamento", role: .destructive) { deleting = item }
                    }
                }
                Button { editing = EquipmentItem(name: "") } label: { Label("Cadastrar equipamento", systemImage: "plus") }
                    .disabled(!store.ready || store.busy)
            }
            Section {
                Text(store.status).font(.caption).foregroundStyle(.secondary)
                if !store.ready { Button("Tentar carregar novamente") { Task { await store.reload() } } }
                Button("Exportar catálogo e medições") { Task { exportURL = await store.export() } }.disabled(!store.ready)
                if let exportURL { ShareLink(item: exportURL) { Label("Compartilhar JSON", systemImage: "square.and.arrow.up") } }
                Text("O laboratório reúne medições das suas imagens e cálculos geométricos. Textura, ruído, foco, movimento e processamento influenciam os índices; eles não substituem testes ópticos controlados.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Lentes e equipamento")
        .searchable(text: $search, prompt: "Buscar equipamento")
        .sheet(item: $editing) { item in NavigationStack { EquipmentEditor(item: item) } }
        .confirmationDialog("Excluir equipamento?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("Excluir cadastro", role: .destructive) { if let item = deleting { Task { _ = await store.remove(item) } }; deleting = nil }
            Button("Cancelar", role: .cancel) { deleting = nil }
        } message: { Text("As fotos e as medições já salvas serão preservadas.") }
    }
    private var filtered: [EquipmentItem] {
        store.equipment.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) || $0.notes.localizedCaseInsensitiveContains(search) }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

private struct EquipmentDetailView: View {
    let item: EquipmentItem
    @ObservedObject private var store = EquipmentStore.shared
    @State private var edit = false
    private var current: EquipmentItem { store.equipment.first { $0.id == item.id } ?? item }
    var body: some View {
        List {
            Section("Cadastro") {
                LabeledContent("Categoria", value: current.kind.title)
                LabeledContent("Foco manual", value: current.manualFocus ? "Sim" : "Não")
                if let value = current.focalMinimumMM { LabeledContent("Focal mínima", value: String(format: "%.1f mm", value)) }
                if let value = current.focalMaximumMM { LabeledContent("Focal máxima", value: String(format: "%.1f mm", value)) }
                if let value = current.maximumAperture { LabeledContent("Abertura máxima", value: String(format: "f/%.1f", value)) }
                if let value = current.extenderFactor { LabeledContent("Multiplicador", value: String(format: "%.2f×", value)) }
                if !current.notes.isEmpty { Text(current.notes) }
                Button("Editar cadastro") { edit = true }
            }
            Section {
                NavigationLink { LensHistoryView(equipmentID: current.id) } label: { Label("Desempenho observado nas fotos", systemImage: "chart.xyaxis.line") }
                NavigationLink { OpticsCalculatorView(initialFocal: current.focalMaximumMM ?? current.focalMinimumMM ?? 400, initialAperture: current.maximumAperture ?? 5.6) } label: { Label("Calcular profundidade e campo", systemImage: "viewfinder") }
            }
        }.navigationTitle(current.name)
            .sheet(isPresented: $edit) { NavigationStack { EquipmentEditor(item: current) } }
    }
}

private struct EquipmentEditor: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = EquipmentStore.shared
    @State var item: EquipmentItem
    @State private var focalMin = ""
    @State private var focalMax = ""
    @State private var aperture = ""
    @State private var multiplier = ""
    @State private var error: String?
    var body: some View {
        Form {
            Section("Equipamento") {
                TextField("Nome / modelo", text: $item.name)
                Picker("Categoria", selection: $item.kind) { ForEach(EquipmentKind.allCases) { kind in Text(kind.title).tag(kind) } }
                Toggle("Lente de foco manual", isOn: $item.manualFocus)
            }
            Section("Dados opcionais") {
                numeric("Focal mínima (mm)", text: $focalMin)
                numeric("Focal máxima (mm)", text: $focalMax)
                numeric("Abertura máxima (número f)", text: $aperture)
                numeric("Extensor (1,4 ou 2, por exemplo)", text: $multiplier)
                TextField("Notas, filtros, adaptadores…", text: $item.notes, axis: .vertical).lineLimit(3...8)
            }
            if let error { Text(error).foregroundStyle(.red) }
            Text(store.status).font(.caption).foregroundStyle(.secondary)
        }.navigationTitle("Equipamento")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() }.disabled(store.busy) }
                ToolbarItem(placement: .confirmationAction) { Button("Salvar") { save() }.disabled(!store.ready || store.busy || item.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
            }
            .onAppear {
                focalMin = item.focalMinimumMM.map { String($0) } ?? ""
                focalMax = item.focalMaximumMM.map { String($0) } ?? ""
                aperture = item.maximumAperture.map { String($0) } ?? ""
                multiplier = item.extenderFactor.map { String($0) } ?? ""
            }
    }
    private func numeric(_ title: String, text: Binding<String>) -> some View { TextField(title, text: text).keyboardType(.decimalPad) }
    private func save() {
        let fields = [focalMin, focalMax, aperture, multiplier]
        let parsed = fields.map { Double($0.replacingOccurrences(of: ",", with: ".")) }
        guard zip(fields, parsed).allSatisfy({ $0.0.isEmpty || ($0.1?.isFinite == true && ($0.1 ?? 0) > 0) }) else { error = "Use números positivos ou deixe o campo vazio."; return }
        if let a = parsed[0], let b = parsed[1], a > b { error = "A focal mínima deve ser menor ou igual à máxima."; return }
        item.focalMinimumMM = parsed[0]; item.focalMaximumMM = parsed[1]; item.maximumAperture = parsed[2]; item.extenderFactor = parsed[3]
        Task { if await store.save(item) { dismiss() } else { error = store.status } }
    }
}

struct OpticsCalculatorView: View {
    @State private var input = OpticsInput()
    var initialFocal = 400.0
    var initialAperture = 5.6
    @State private var sensor = "Full frame"
    var body: some View {
        Form {
            Section("Lente e cena") {
                number("Focal sem extensor (mm)", value: $input.focalMM)
                number("Abertura sem extensor (f)", value: $input.aperture)
                number("Distância ao assunto (m)", value: $input.distanceM)
                Picker("Extensor", selection: $input.extender) { Text("Nenhum").tag(1.0); Text("1,4×").tag(1.4); Text("2×").tag(2.0) }
                Picker("Sensor", selection: $sensor) { Text("Full frame").tag("Full frame"); Text("Canon APS-C").tag("Canon APS-C"); Text("Personalizado").tag("Personalizado") }
                if sensor == "Personalizado" {
                    number("Largura do sensor (mm)", value: $input.sensorWidthMM)
                    number("Altura do sensor (mm)", value: $input.sensorHeightMM)
                }
                number("Círculo de confusão (mm)", value: $input.circleOfConfusionMM)
                number("Largura do assunto (m)", value: $input.subjectWidthM)
                number("Largura da imagem (pixels)", value: $input.pixelWidth)
            }
            if let result = OpticsMath.estimate(input) { resultSection(result) }
            else { Text("Informe números positivos e uma distância maior que a distância focal.").foregroundStyle(.orange) }
            Section("Como interpretar") {
                Text("Modelo de lente fina: não inclui foco respirante, distorção, pupilas, distância mínima de foco nem a redução de desempenho de um extensor. A distância é geométrica em relação ao plano principal da lente. Em macro, use uma medição específica de ampliação.")
                Text("Círculo de confusão inicial: 0,030 mm para full frame e 0,019 mm para APS-C Canon. A escolha depende do tamanho de saída e da distância de visualização. O enquadramento equivalente não muda a abertura física.")
                Text("Pixels sobre o assunto é somente ocupação geométrica da imagem; não mede resolução óptica ou detalhes efetivamente resolvidos.")
            }.font(.caption).foregroundStyle(.secondary)
        }.navigationTitle("Calculadora óptica")
            .onAppear { input.focalMM = initialFocal; input.aperture = initialAperture }
            .onChange(of: sensor) { _, value in
                if value == "Full frame" { input.sensorWidthMM = 36; input.sensorHeightMM = 24; input.circleOfConfusionMM = 0.03 }
                if value == "Canon APS-C" { input.sensorWidthMM = 22.3; input.sensorHeightMM = 14.9; input.circleOfConfusionMM = 0.019 }
            }
    }
    private func number(_ title: String, value: Binding<Double>) -> some View {
        HStack { Text(title); Spacer(); TextField(title, value: value, format: .number.precision(.fractionLength(0...3))).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 105) }
    }
    private func resultSection(_ r: OpticsEstimate) -> some View {
        Section("Estimativas") {
            LabeledContent("Conjunto lente + extensor", value: String(format: "%.0f mm · f/%.1f", r.effectiveFocalMM, r.effectiveAperture))
            LabeledContent("Equivalente full frame", value: String(format: "%.0f mm", r.equivalentFocalMM))
            LabeledContent("Perda geométrica do extensor", value: String(format: "%.2f EV", r.extenderLightLossStops))
            LabeledContent("Ângulo horizontal × vertical", value: String(format: "%.1f° × %.1f°", r.horizontalAngleDegrees, r.verticalAngleDegrees))
            LabeledContent("Campo na distância", value: String(format: "%.2f × %.2f m", r.fieldWidthM, r.fieldHeightM))
            LabeledContent("Hiperfocal", value: String(format: "%.2f m", r.hyperfocalM))
            LabeledContent("Limite próximo", value: String(format: "%.3f m", r.nearM))
            LabeledContent("Limite distante", value: r.farM.map { String(format: "%.3f m", $0) } ?? "Infinito")
            LabeledContent("Profundidade estimada", value: r.farM.map { String(format: "%.3f m", $0 - r.nearM) } ?? "Até infinito")
            LabeledContent("Assunto na largura da imagem", value: String(format: "%.0f px", r.subjectPixels))
        }
    }
}

struct LensHistoryView: View {
    var equipmentID: UUID?
    @ObservedObject private var store = EquipmentStore.shared
    @State private var search = ""
    @State private var previews = false
    @State private var groupBy = LensGroupDimension.aperture
    @State private var deleting: LensObservation?
    private var items: [LensObservation] {
        store.observations.filter {
            (equipmentID == nil || $0.equipmentID == equipmentID) && (previews || !$0.isPreview) &&
            (search.isEmpty || store.label(for: $0).localizedCaseInsensitiveContains(search) || $0.sourceName.localizedCaseInsensitiveContains(search))
        }
    }
    var body: some View {
        List {
            summarySection
            if !items.isEmpty { comparisonSection }
            observationsSection
        }
        .navigationTitle("Desempenho observado")
        .searchable(text: $search, prompt: "Lente ou arquivo")
        .confirmationDialog("Excluir medição?", isPresented: deletionPresented, titleVisibility: .visible) {
            Button("Excluir medição", role: .destructive) { deleteSelected() }
            Button("Cancelar", role: .cancel) { deleting = nil }
        } message: {
            Text("O arquivo da fotografia será preservado.")
        }
    }

    private var deletionPresented: Binding<Bool> {
        Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
    }
    private func deleteSelected() {
        guard let item = deleting else { return }
        deleting = nil
        Task { _ = await store.removeObservation(item.id) }
    }
    private var summarySection: some View {
        Section {
            Toggle("Incluir prévias JPEG", isOn: $previews)
            Text("\(items.count) medições salvas").font(.headline)
            Text("Histórico das fotos escolhidas em Análise → Salvar medição. Compare apenas cena, enquadramento, escala, iluminação e processamento semelhantes. Centro e periferia podem conter assuntos com detalhes diferentes.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
    private var comparisonSection: some View {
        let groups = LensStatistics.groups(items, by: groupBy)
        return Section("Detalhe observado por configuração") {
            Picker("Comparar por", selection: $groupBy) {
                ForEach(LensGroupDimension.allCases) { dimension in
                    Text(dimension.title).tag(dimension)
                }
            }
            if groups.isEmpty {
                Text("Não há valores informados para esta configuração.").foregroundStyle(.secondary)
            } else {
                LensDetailChart(groups: groups, dimensionTitle: groupBy.title)
                ForEach(groups) { row in LensMeasurementGroupRow(group: row) }
            }
            Text("A curva descreve esta amostra e não determina a melhor configuração da lente. Selecionar várias lentes, focais ou assuntos mistura condições de captura.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
    private var observationsSection: some View {
        Section("Medições") {
            ForEach(items) { item in
                observationRow(item)
            }
        }
    }
    private func observationRow(_ item: LensObservation) -> some View {
        NavigationLink {
            LensObservationDetail(item: item)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                Text((item.sourceName as NSString).lastPathComponent).lineLimit(1)
                Text(store.label(for: item)).font(.caption).foregroundStyle(.secondary)
                Text(String(format: "Centro %.1f · periferia %.1f", item.centerDetail, item.peripheryDetail))
                    .font(.caption.monospacedDigit())
            }
        }
        .swipeActions {
            Button(role: .destructive) { deleting = item } label: { Label("Excluir medição", systemImage: "trash") }
        }
    }
}

private struct LensMeasurementGroupRow: View {
    let group: LensMeasurementGroup
    var body: some View {
        Text(String(format: "%@ · %d medições · centro %.1f · periferia %.1f", group.label, group.count, group.center, group.periphery))
            .font(.caption.monospacedDigit())
    }
}

private struct LensDetailChartPoint: Identifiable {
    let id: String
    let label: String
    let region: String
    let value: Double
}
private struct LensDetailChart: View {
    let groups: [LensMeasurementGroup]
    let dimensionTitle: String
    private var points: [LensDetailChartPoint] {
        groups.flatMap { group in
            [LensDetailChartPoint(id: "\(group.id)-center", label: group.label, region: "Centro", value: group.center),
             LensDetailChartPoint(id: "\(group.id)-periphery", label: group.label, region: "Periferia", value: group.periphery)]
        }
    }
    var body: some View {
        Chart(points) { point in
            LineMark(x: .value("Configuração", point.label), y: .value("Detalhe", point.value))
                .foregroundStyle(by: .value("Região", point.region))
            PointMark(x: .value("Configuração", point.label), y: .value("Detalhe", point.value))
                .foregroundStyle(by: .value("Região", point.region))
        }
        .frame(height: 200)
        .chartXAxisLabel { Text(dimensionTitle) }
        .chartYAxisLabel("Mediana do índice de detalhe")
    }
}

private struct LensObservationDetail: View {
    let item: LensObservation
    @ObservedObject private var store = EquipmentStore.shared
    var body: some View {
        List {
            Section("Fotografia") {
                Text(item.sourceName).textSelection(.enabled)
                LabeledContent("Medição", value: item.measuredAt.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Lente", value: store.label(for: item))
                LabeledContent("Câmera", value: item.metadata.camera ?? "Não informada")
                if let value = item.metadata.focalMM { LabeledContent("Distância focal", value: String(format: "%.1f mm", value)) }
                if let value = item.metadata.aperture { LabeledContent("Abertura", value: String(format: "f/%.1f", value)) }
                if let value = item.metadata.iso { LabeledContent("ISO", value: String(format: "%.0f", value)) }
                if let value = item.metadata.shutterSeconds { LabeledContent("Velocidade", value: exposureTimeText(value)) }
                if let value = item.extenderFactor { LabeledContent("Extensor informado", value: String(format: "%.2f×", value)) }
                Text(item.isPreview ? "Prévia JPEG" : "Imagem local").foregroundStyle(.secondary)
                Text("Fonte \(item.width)×\(item.height) · amostra \(item.sampleWidth)×\(item.sampleHeight)").font(.caption)
            }
            Section("Resultados") {
                LabeledContent("Detalhe no centro", value: String(format: "%.1f", item.centerDetail))
                LabeledContent("Detalhe na periferia", value: String(format: "%.1f", item.peripheryDetail))
                LabeledContent("Detalhe total", value: String(format: "%.1f", item.wholeDetail))
                LabeledContent("Brancos ≥ 253", value: String(format: "%.2f%%", item.whitePercent))
                LabeledContent("Pretos ≤ 2", value: String(format: "%.2f%%", item.blackPercent))
            }
            if !item.notes.isEmpty { Section("Notas de captura") { Text(item.notes) } }
        }.navigationTitle("Medição salva")
    }
}


struct SaveLensObservationView: View {
    let result: ImageAnalysisResult
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = EquipmentStore.shared
    @State private var equipmentID: UUID?
    @State private var notes = ""
    @State private var focal = ""
    @State private var aperture = ""
    @State private var extender = 1.0
    @State private var error: String?
    var body: some View {
        Form {
            Section("Associar ao equipamento") {
                Picker("Lente", selection: $equipmentID) {
                    Text(result.metadata.lens ?? "Somente metadados da foto").tag(UUID?.none)
                    ForEach(store.equipment.filter { $0.kind == .lens }) { item in Text(item.name).tag(Optional(item.id)) }
                }
                TextField("Focal efetiva em mm (opcional)", text: $focal).keyboardType(.decimalPad)
                TextField("Abertura efetiva f (opcional)", text: $aperture).keyboardType(.decimalPad)
                Picker("Extensor usado", selection: $extender) { Text("Não informado").tag(0.0); Text("Nenhum").tag(1.0); Text("1,4×").tag(1.4); Text("2×").tag(2.0) }
                TextField("Cena, distância, tripé, foco, filtro…", text: $notes, axis: .vertical).lineLimit(4...10)
                Text("Preencha focal e abertura somente para completar ou corrigir uma lente manual. Use os valores efetivos do conjunto, com extensor; os campos não multiplicam o EXIF.").font(.caption).foregroundStyle(.secondary)
            }
            if let error { Text(error).foregroundStyle(.red) }
            Text(store.status).font(.caption).foregroundStyle(.secondary)
        }.navigationTitle("Salvar medição")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() }.disabled(store.busy) }
                ToolbarItem(placement: .confirmationAction) { Button("Salvar") { save() }.disabled(!store.ready || store.busy) }
            }
            .onAppear {
                focal = result.metadata.focalMM.map { String($0) } ?? ""
                aperture = result.metadata.aperture.map { String($0) } ?? ""
            }
    }
    private func save() {
        let f = Double(focal.replacingOccurrences(of: ",", with: "."))
        let a = Double(aperture.replacingOccurrences(of: ",", with: "."))
        guard (focal.isEmpty || (f?.isFinite == true && (f ?? 0) > 0 && (f ?? 0) <= 8000)),
              (aperture.isEmpty || (a?.isFinite == true && (a ?? 0) > 0 && (a ?? 0) <= 256)) else { error = "Revise os valores de focal e abertura."; return }
        Task {
            if await store.saveObservation(result, equipmentID: equipmentID, notes: notes, manualFocal: f, manualAperture: a, extender: extender > 0 ? extender : nil) { dismiss() }
            else { error = store.status }
        }
    }
}
