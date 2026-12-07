import SwiftUI

struct WildlifeToolsView: View {
    let address: String
    let profile: String
    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("DA CAPTURA AO CAMPO").font(.caption.monospaced().weight(.semibold)).foregroundStyle(.red)
                    Text("Planeje, fotografe e conheça seus resultados.").font(.title2.bold())
                }.padding(.vertical, 6)
            }
            Section("Fotografar") {
                NavigationLink { CameraRemoteView() } label: { tool("Controle remoto R5", "Live View, disparo, foco, vídeo, timelapse e HDR", "camera.shutter.button.fill") }
                NavigationLink { CameraControlsView(address: address, profile: profile).navigationTitle("Câmera") } label: { tool("Controles da câmera", "Consultar, preparar e aplicar ajustes", "camera.aperture") }
                NavigationLink { CameraLensPresetsView() } label: { tool("Presets por lente", "Salvar e recuperar configurações da R5 por equipamento", "camera.filters") }
                NavigationLink { PhotographyAssistantView() } label: { tool("Assistente fotográfico", "Orientações para seu assunto e equipamento", "viewfinder") }
                NavigationLink { SoundSettingsView().navigationTitle("Som do obturador") } label: { tool("Som do obturador", "Beeps e rajadas", "speaker.wave.2") }
            }
            Section("Luz e óptica") {
                NavigationLink { LightPlanningView() } label: { tool("Luz, Sol e Lua", "Horários, direção da luz e previsão", "sun.horizon") }
                NavigationLink { IPhoneLightMeterView() } label: { tool("Fotômetro do iPhone", "Luz refletida, EV e combinações de exposição", "camera.metering.center.weighted") }
                NavigationLink { EquipmentLabView() } label: { tool("Equipamento e lentes", "Inventário e histórico de desempenho observado", "camera.filters") }
                NavigationLink { OpticsCalculatorView() } label: { tool("Calculadora óptica", "Profundidade de campo, alcance e extensores", "function") }
            }
            Section("Revisar fotografias") {
                NavigationLink { AnalysisView().navigationTitle("Análise de imagem") } label: { tool("Análise de imagem", "Histogramas, detalhe e assuntos sugeridos", "chart.bar.xaxis") }
                NavigationLink { BurstReviewView() } label: { tool("Comparar sequências", "Agrupamento temporal e seleção assistida", "square.stack.3d.up") }
            }
            Section("Explorar e registrar") {
                NavigationLink { TrailToolsView() } label: { tool("Minhas trilhas", "Organizar, importar, exportar e refazer", "point.bottomleft.forward.to.point.topright.scurvepath") }
                NavigationLink { SpeciesNotebookView() } label: { tool("Caderno de espécies", "Observações, fotos, habitats e sons", "leaf") }
                NavigationLink { SoundArchiveView() } label: { tool("Biblioteca de sons", "Gravações e espectrogramas", "waveform.path") }
                NavigationLink { FieldStatisticsView() } label: { tool("Estatísticas de campo", "Histórico mensal e relatório anual", "chart.xyaxis.line") }
            }
            Section {
                Text("WILDLIFE 4.0").font(.caption.monospaced().bold())
                Text("Trilhas, caderno, medições e cálculos astronômicos ficam no iPhone. Mapas de fundo, consulta taxonômica e previsão do tempo dependem de conexão. Fotografias da câmera precisam de cópia local ou prévia guardada para abrir sem ela.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.navigationTitle("Ferramentas")
    }
    private func tool(_ title: String, _ subtitle: String, _ symbol: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 3) { Text(title); Text(subtitle).font(.caption).foregroundStyle(.secondary) }
        } icon: { Image(systemName: symbol).foregroundStyle(.red).frame(width: 26) }.padding(.vertical, 4)
    }
}
