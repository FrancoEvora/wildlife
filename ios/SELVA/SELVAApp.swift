import SwiftUI
import UIKit
import Combine

@main struct SELVAApp: App {
    var body: some Scene { WindowGroup { WildlifeRootView().preferredColorScheme(.dark) } }
}

struct WildlifeRootView: View {
    @State private var selectedTab = 0
    @State private var cameraAddress = "192.168.1.2:8080"
    @State private var cameraProfile = "Aves em voo"
    @State private var showCamera = false
    @State private var showAnalysis = false
    @ObservedObject private var journal = FieldJournal.shared
    private let accent = Color(red: 0.8, green: 0, blue: 0)

    var body: some View {
        TabView(selection: $selectedTab) {
            NavigationStack { Dashboard(onOpenCamera: { showCamera = true }) }
                .tabItem { Label("Sessão", systemImage: "waveform") }.tag(0)
            NavigationStack {
                CameraGalleryView(address: cameraAddress, onAnalyze: { image, name, isPreview in
                    ImageAnalysisStore.shared.analyze(image: image, sourceName: name, isPreview: isPreview)
                    selectedTab = 3; showAnalysis = true
                }, onAnalyzeOriginal: { url, name in
                    ImageAnalysisStore.shared.analyze(fileURL: url, sourceName: name)
                    selectedTab = 3; showAnalysis = true
                }).navigationTitle("Fotografias")
            }.tabItem { Label("Fotos", systemImage: "photo.on.rectangle") }.tag(1)
            NavigationStack { FieldJournalView().navigationTitle("Campo") }
                .tabItem { Label("Campo", systemImage: "map") }.tag(2)
            NavigationStack {
                WildlifeToolsView(address: cameraAddress, profile: cameraProfile)
                    .navigationDestination(isPresented: $showAnalysis) { AnalysisView().navigationTitle("Análise de imagem") }
            }.tabItem { Label("Ferramentas", systemImage: "square.grid.2x2") }.tag(3)
        }.tint(accent)
            .onReceive(CameraSession.shared.$address.removeDuplicates()) { cameraAddress = $0 }
            .onReceive(CameraSession.shared.$profile.removeDuplicates()) { cameraProfile = $0 }
            .onChange(of: journal.isReady) { _, ready in if ready { Task { await TrailSafetyMonitor.shared.reload() } } }
            .task { if journal.isReady { await TrailSafetyMonitor.shared.reload() } }
            .sheet(isPresented: $showCamera) {
                NavigationStack {
                    CameraControlsView(address: cameraAddress, profile: cameraProfile).navigationTitle("Câmera")
                        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Concluir") { showCamera = false } } }
                }
            }
    }
}

struct Dashboard: View {
    var onOpenCamera: (() -> Void)? = nil
    @StateObject private var model = CameraSession.shared
    @ObservedObject private var controls = CameraControl.shared
    @State private var field = false
    @State private var previousBrightness: CGFloat = 0.5
    @State private var exportURL: URL?
    @State private var showSounds = false
    @Environment(\.scenePhase) private var scenePhase
    private let red = Color(red: 0.8, green: 0, blue: 0)
    private let surface = Color(white: 0.10)
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 0) { Text("WILD").font(.system(size: 34, weight: .heavy)); Text("LIFE").font(.system(size: 34, weight: .heavy)).foregroundStyle(red) }
                            Text("EOS R5  /  CAMERA CONTROL").font(.caption.monospaced()).foregroundStyle(.secondary)
                        }
                        Spacer(); Image(systemName: "camera.aperture").font(.system(size: 34)).foregroundStyle(red)
                    }
                    panel {
                        HStack { Circle().fill(model.active && model.status.hasPrefix("Conectado") ? Color.green : Color.gray).frame(width: 9,height: 9); Text(model.status).font(.subheadline.weight(.semibold)); Spacer(); Text("\(model.elapsed / 60):\(String(format: "%02d", model.elapsed % 60))").monospacedDigit() }
                        Text(model.backgroundStatus).font(.caption).foregroundStyle(.secondary)
                        HStack(spacing: 15) { metric("Fotos confirmadas", "\(model.photos)"); metric("Sons agendados", "\(model.beeps)") }
                        Button { if model.active { model.stop() } else { model.start() } } label: { Label(model.active ? "Pausar" : "Iniciar sessão", systemImage: model.active ? "pause.fill" : "play.fill").frame(maxWidth:.infinity).padding(6) }.buttonStyle(.borderedProminent).tint(red).disabled(!model.active && controls.busy)
                        HStack { Button { model.preview() } label: { Label("Ouvir som", systemImage:"speaker.wave.2") }; Spacer(); Button { previousBrightness = UIScreen.main.brightness; UIScreen.main.brightness = 0.02; field = true } label: { Label("Modo de campo",systemImage:"moon") }.disabled(!model.active) }.font(.subheadline)
                        Button { showSounds = true } label: { Label("Escolher som do obturador", systemImage: "slider.horizontal.3") }.font(.subheadline)
                    }
                    Text("TELEMETRIA").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:10) {
                        tile("Velocidade", model.tv, "timer"); tile("ISO",model.iso,"sun.max"); tile("Abertura",model.av,"camera.aperture"); tile("Bateria",model.battery,"battery.75percent"); tile("Fotos restantes",model.remaining.map(String.init) ?? "—","photo.on.rectangle"); tile("Espaço livre",model.free.map{String(format:"%.1f GB",$0/1e9)} ?? "—","externaldrive")
                    }
                    panel {
                        Text("Perfil fotográfico").font(.headline)
                        Picker("Perfil", selection:$model.profile) { ForEach(model.profiles.keys.sorted(),id:\.self) { Text($0).tag($0) } }
                        Text(model.profiles[model.profile] ?? "").font(.subheadline).foregroundStyle(.secondary)
                        Text("Para enviar este perfil à câmera, pause a sessão e abra os controles da câmera.")
                            .font(.caption).foregroundStyle(.secondary)
                        if let onOpenCamera {
                            Button(action: onOpenCamera) {
                                Label("Revisar ajustes na câmera", systemImage: "camera.aperture")
                            }.disabled(model.active || controls.busy)
                        }
                        Text("Exposição medida: \(model.exposure) · Lente: \(model.lens)").font(.caption).foregroundStyle(.secondary)
                    }
                    panel {
                        DisclosureGroup("Ajustes") {
                            VStack(alignment:.leading,spacing:12) {
                                TextField("IP:porta",text:$model.address).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.numbersAndPunctuation).disabled(model.active)
                                Picker("Aviso sonoro",selection:$model.mode) { ForEach(["Acompanhar rajada","Três beeps no início","Um beep por atualização","Silencioso"],id:\.self) { Text($0).tag($0) } }.disabled(model.active)
                                Picker("Cadência",selection:$model.fps) { ForEach([8,12,20],id:\.self) { Text("\($0) sons/s").tag($0) } }.disabled(model.active)
                                HStack { Text("Volume"); Slider(value:$model.volume,in:0...1); Text("\(Int(model.volume*100))%") }.font(.caption)
                                Toggle("Solicitar segundo plano",isOn:$model.background).disabled(model.active)
                                Picker("Duração da sessão",selection:$model.minutes) { ForEach([15,30,60],id:\.self) { Text("\($0) min").tag($0) } }.disabled(model.active)
                                Toggle("Alertas falados",isOn:$model.voice)
                                Text("Cadência estimada a partir do contador da câmera. Escolha o timbre em Som do obturador.").font(.caption).foregroundStyle(.secondary)
                            }.padding(.top,12)
                        }
                    }
                    panel {
                        NavigationLink { CameraRemoteView() } label: {
                            Label("Controle remoto da R5", systemImage: "camera.shutter.button.fill")
                        }
                        Text("Live View, disparo, foco, vídeo e timelapse — após pausar o monitor sonoro.")
                            .font(.caption).foregroundStyle(.secondary)
                        NavigationLink { FieldJournalView().navigationTitle("Campo") } label: {
                            Label("Trilhas, fotos no mapa e ocorrências", systemImage: "map")
                        }
                    }
                    panel {
                        DisclosureGroup("Revisão e sessão") {
                            VStack(alignment:.leading,spacing:12) {
                                Text(model.lastPhoto.map{($0 as NSString).lastPathComponent} ?? "Nenhuma foto confirmada").font(.caption)
                                Button("Carregar última miniatura") { Task { await model.loadThumbnail() } }.disabled(model.lastPhoto == nil || model.active)
                                if let image = model.thumbnail { Image(uiImage:image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius:8)) }
                                Button("Preparar relatório JSON") { exportURL = model.export() }
                                if let exportURL { ShareLink(item:exportURL) { Label("Compartilhar relatório",systemImage:"square.and.arrow.up") } }
                            }
                        }
                    }
                    panel {
                        DisclosureGroup("Diagnóstico") {
                            VStack(alignment:.leading,spacing:8) { Text("HTTP: \(model.httpMs) ms · Lacunas: \(model.gaps)"); Text("Reduções estimadas: \(model.estimates) · Sons descartados: \(model.dropped)"); Text(model.audioStatus); ForEach(Array(model.log.suffix(12).enumerated()),id:\.offset) { _,line in Text(line).font(.caption.monospaced()) } }.font(.caption).padding(.top,8)
                        }
                    }
                    Text("Wildlife  ·  Controle local e independente").font(.caption2).foregroundStyle(.secondary)
                }.padding(20)
            }.tint(.white)
            if field {
                Color.black.ignoresSafeArea().overlay {
                    VStack(spacing:20) { Text("WILDLIFE").font(.headline).foregroundStyle(Color(white:0.35)); Text(model.active ? "Monitoramento ativo" : model.status).font(.caption).foregroundStyle(Color(white:0.45)); Text("Segure para voltar").font(.caption).padding(18).foregroundStyle(Color(white:0.55)).overlay(RoundedRectangle(cornerRadius:10).stroke(Color(white:0.25))).onLongPressGesture(minimumDuration:1) { leaveField() } }
                }.statusBarHidden(true)
            }
        }.onChange(of:scenePhase) { _,phase in if phase == .active && field && !model.active { leaveField() } }.onChange(of:model.active) { _,active in if !active && field { leaveField() } }
            .onDisappear { if field { leaveField() } }
            .sheet(isPresented: $showSounds) {
                NavigationStack {
                    SoundSettingsView().navigationTitle("Som do obturador")
                        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Concluir") { showSounds = false } } }
                }.preferredColorScheme(.dark)
            }
    }
    private func leaveField() { UIScreen.main.brightness = previousBrightness; field = false }
    private func panel<C:View>(@ViewBuilder content:()->C) -> some View { VStack(alignment:.leading,spacing:12,content:content).padding(16).frame(maxWidth:.infinity,alignment:.leading).background(surface,in:RoundedRectangle(cornerRadius:16)) }
    private func metric(_ title:String,_ number:String)->some View { VStack(alignment:.leading,spacing:3) { Text(title).font(.caption).foregroundStyle(.secondary); Text(number).font(.system(size:30,weight:.semibold,design:.rounded)).monospacedDigit() }.frame(maxWidth:.infinity,alignment:.leading) }
    private func tile(_ title:String,_ value:String,_ icon:String)->some View { panel { Label(title,systemImage:icon).font(.caption).foregroundStyle(.secondary); Text(value).font(.title2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.65) } }
}
