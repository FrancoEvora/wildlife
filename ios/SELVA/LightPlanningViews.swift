import SwiftUI
import Charts
import Combine

struct LightPlanningView: View {
    @ObservedObject private var journal = FieldJournal.shared
    @StateObject private var weather = LightWeatherStore()
    @AppStorage("wildlife.lightLatitude") private var latitude = ""
    @AppStorage("wildlife.lightLongitude") private var longitude = ""
    @AppStorage("wildlife.lightTimeZone") private var timeZoneID = TimeZone.current.identifier
    @State private var date = Date()
    @State private var result: AstroDay?
    @State private var calculating = false
    @State private var waitingGPS = false
    @State private var locationStatus = "Escolha um ponto da trilha, use o GPS ou informe as coordenadas."
    @State private var showTimeZones = false
    private var location: AstroLocation? {
        guard let lat = Double(latitude.replacingOccurrences(of: ",", with: ".")), let lon = Double(longitude.replacingOccurrences(of: ",", with: ".")) else { return nil }
        let value = AstroLocation(latitude: lat, longitude: lon)
        return value.isValid ? value : nil
    }
    private var zone: TimeZone { TimeZone(identifier: timeZoneID) ?? .current }
    private var calculationKey: String {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = zone
        return "\(latitude)|\(longitude)|\(timeZoneID)|\(calendar.startOfDay(for: date).timeIntervalSince1970)"
    }
    var body: some View {
        List {
            Section("Planejar a luz") {
                NavigationLink { IPhoneLightMeterView() } label: { Label("Fotômetro do iPhone", systemImage: "camera.metering.center.weighted") }
                Text("Sol, Lua e janelas de luz são calculados no iPhone, inclusive sem internet.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("Local e data") {
                HStack {
                    TextField("Latitude", text: $latitude).keyboardType(.numbersAndPunctuation)
                    TextField("Longitude", text: $longitude).keyboardType(.numbersAndPunctuation)
                }.textInputAutocapitalization(.never).autocorrectionDisabled().font(.subheadline.monospaced())
                HStack {
                    Button { useGPS() } label: { Label("Usar GPS", systemImage: "location") }
                    Spacer()
                    Button("Ponto da trilha") { useTrail() }
                        .disabled(journal.displayedSession?.points.first == nil && journal.displayedSession?.events.first(where: { $0.coordinate != nil }) == nil)
                }.buttonStyle(.borderless)
                Text(locationStatus).font(.caption).foregroundStyle(.secondary)
                DatePicker("Dia", selection: $date, in: supportedDates, displayedComponents: .date)
                DatePicker("Horário de referência", selection: $date, displayedComponents: .hourAndMinute)
                Button { showTimeZones = true } label: {
                    HStack { Text("Fuso do local"); Spacer(); Text(zone.identifier).font(.caption).foregroundStyle(.secondary) }
                }.buttonStyle(.plain)
                Text("Ao planejar outro local, escolha o fuso correspondente. O GPS não altera o fuso automaticamente.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let location, let result {
                positionSection(location: location)
                sunSection(result)
                windowsSection(result)
                moonSection(result)
                chartSection(result)
                weatherSection(result, location: location)
            } else if calculating {
                Section { ProgressView("Calculando o dia…") }
            } else {
                Section { ContentUnavailableView("Escolha um local", systemImage: "sun.horizon", description: Text("Latitude entre −90 e 90; longitude entre −180 e 180. Datas de 1900 a 2100.")) }
            }
            Section("Como interpretar") {
                Text("Horários aproximados para horizonte livre ao nível do mar. Relevo, prédios, altitude e atmosfera alteram a observação. A elevação apresentada é geométrica; os horários de nascer/pôr incluem a refração padrão e o tamanho aparente do astro.")
                Text("Luz dourada: Sol entre −4° e +6°. Hora azul: entre −6° e −4°. Essas faixas são referências fotográficas; nuvens e a direção do assunto determinam a luz disponível. Não representam garantia de avistamento de animais.")
                NavigationLink("Fontes e créditos") { LightSourcesView() }
            }.font(.footnote).foregroundStyle(.secondary)
        }.navigationTitle("Luz, Sol e Lua")
            .environment(\.timeZone, zone)
            .sheet(isPresented: $showTimeZones) { LightTimeZonePicker(selection: $timeZoneID) }
            .task(id: calculationKey) { await calculate() }
            .onReceive(journal.$lastLocation) { point in
                guard waitingGPS, let point, point.isFresh(at: Date()) else { return }
                setLocation(point, source: "GPS atualizado · precisão ±\(Int(point.horizontalAccuracy)) m")
                waitingGPS = false
            }
    }
    private var supportedDates: ClosedRange<Date> {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = zone
        let start = calendar.date(from: DateComponents(year: 1900, month: 1, day: 1))!
        let end = calendar.date(from: DateComponents(year: 2100, month: 12, day: 31, hour: 23, minute: 59))!
        return start...end
    }
    private func calculate() async {
        result = nil
        guard let location else { calculating = false; return }
        let selectedDate = date, timeZone = zone
        calculating = true
        let day = await Task.detached(priority: .userInitiated) { WildlifeAstronomy.day(containing: selectedDate, location: location, timeZone: timeZone) }.value
        guard !Task.isCancelled else { return }
        result = day; calculating = false
    }
    private func useGPS() {
        if let point = journal.lastLocation, point.isFresh(at: Date()) {
            setLocation(point, source: "GPS atualizado · precisão ±\(Int(point.horizontalAccuracy)) m"); return
        }
        waitingGPS = true; locationStatus = "Solicitando posição. Confira a permissão de localização se não houver resposta."
        journal.requestPosition()
    }
    private func useTrail() {
        guard let session = journal.displayedSession,
              let point = session.points.first?.coordinate ?? session.events.compactMap(\.coordinate).first else { return }
        setLocation(point, source: "Primeiro ponto de \(session.name)")
    }
    private func setLocation(_ point: FieldCoordinate, source: String) {
        latitude = String(format: "%.6f", locale: Locale(identifier: "en_US_POSIX"), point.latitude)
        longitude = String(format: "%.6f", locale: Locale(identifier: "en_US_POSIX"), point.longitude)
        locationStatus = source
    }
    private func stamp(_ date: Date) -> String {
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "pt_BR"); formatter.timeZone = zone; formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
    private func crossingLabel(_ dates: [Date]) -> String { dates.isEmpty ? "Não ocorre neste dia" : dates.map(stamp).joined(separator: " / ") }
    private func degrees(_ number: Double) -> String { String(format: "%.1f°", number) }
    @ViewBuilder private func positionSection(location: AstroLocation) -> some View {
        let sun = WildlifeAstronomy.sunPosition(at: date, location: location)
        let moon = WildlifeAstronomy.moonPosition(at: date, location: location)
        Section("Posição às \(stamp(date))") {
            HStack(alignment: .top, spacing: 16) {
                AstroDirectionDial(sunAzimuth: sun.azimuth, moonAzimuth: moon.azimuth)
                    .frame(width: 112, height: 112).accessibilityLabel("Bússola orientada pelo norte verdadeiro")
                VStack(alignment: .leading, spacing: 8) {
                    Label("Sol · azimute \(degrees(sun.azimuth))", systemImage: "sun.max.fill").foregroundStyle(.orange)
                    Text("Elevação \(degrees(sun.elevation))")
                    Label("Lua · azimute \(degrees(moon.azimuth))", systemImage: "moon.fill").foregroundStyle(.cyan)
                    Text("Elevação \(degrees(moon.elevation))")
                }.font(.caption).monospacedDigit()
            }.padding(.vertical, 6)
            Text("Azimute contado do norte verdadeiro: N 0°, L 90°, S 180°, O 270°. O desenho não gira com o telefone.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
    private func sunSection(_ day: AstroDay) -> some View {
        Section("Sol e crepúsculos") {
            LabeledContent("Nascer do sol", value: crossingLabel(day.sunrise.rises))
            LabeledContent("Pôr do sol", value: crossingLabel(day.sunrise.sets))
            LabeledContent("Maior elevação", value: stamp(day.solarNoon))
            LabeledContent("Luz do dia", value: "\(Int(day.daylightSeconds / 3600)) h \(Int(day.daylightSeconds.truncatingRemainder(dividingBy: 3600) / 60)) min")
            if day.sunrise.alwaysAbove { Text("Sol acima do horizonte durante todo este dia.").font(.caption) }
            if day.sunrise.alwaysBelow { Text("Sol abaixo do horizonte durante todo este dia.").font(.caption) }
            DisclosureGroup("Limites dos crepúsculos") {
                LabeledContent("Civil · manhã", value: crossingLabel(day.civil.rises))
                LabeledContent("Civil · noite", value: crossingLabel(day.civil.sets))
                LabeledContent("Náutico · manhã", value: crossingLabel(day.nautical.rises))
                LabeledContent("Náutico · noite", value: crossingLabel(day.nautical.sets))
                LabeledContent("Astronômico · manhã", value: crossingLabel(day.astronomical.rises))
                LabeledContent("Astronômico · noite", value: crossingLabel(day.astronomical.sets))
            }.font(.subheadline)
        }
    }
    private func windowsSection(_ day: AstroDay) -> some View {
        Section("Janelas fotográficas do dia") {
            if day.windows.isEmpty {
                Text("O Sol não atravessa as faixas de hora azul ou dourada neste dia.").font(.footnote)
            } else {
                ForEach(day.windows) { window in
                    HStack {
                        Image(systemName: window.title == "Luz dourada" ? "sun.haze.fill" : "moon.haze.fill")
                            .foregroundStyle(window.title == "Luz dourada" ? Color.orange : Color.blue)
                        VStack(alignment: .leading) {
                            Text(window.title).font(.subheadline.bold())
                            Text(window.title == "Luz dourada" ? "Luz baixa para relevo, textura e contraluz." : "Luz ambiente suave; avalie tripé e movimento.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(stamp(window.start))–\(stamp(window.end))").font(.caption.monospacedDigit())
                    }
                }
            }
        }
    }
    private func moonSection(_ day: AstroDay) -> some View {
        let moon = WildlifeAstronomy.illumination(at: date)
        return Section("Lua") {
            LabeledContent("Fase aproximada", value: moon.phaseName)
            LabeledContent("Disco iluminado às \(stamp(date))", value: String(format: "%.0f%%", moon.fraction * 100))
            LabeledContent("Nascer da lua", value: crossingLabel(day.moon.rises))
            LabeledContent("Pôr da lua", value: crossingLabel(day.moon.sets))
            if day.moon.alwaysAbove { Text("Lua acima do horizonte durante todo este dia.").font(.caption) }
            if day.moon.alwaysBelow { Text("Lua abaixo do horizonte durante todo este dia.").font(.caption) }
            Text("Uma data pode ter somente nascer ou somente pôr da Lua. A fase é calculada para o horário de referência selecionado.").font(.caption).foregroundStyle(.secondary)
        }
    }
    private func chartSection(_ day: AstroDay) -> some View {
        Section("Altura no céu") {
            Chart {
                ForEach(day.samples) { sample in
                    LineMark(x: .value("Hora", sample.date), y: .value("Elevação", sample.sun), series: .value("Astro", "Sol"))
                        .foregroundStyle(by: .value("Astro", "Sol"))
                    LineMark(x: .value("Hora", sample.date), y: .value("Elevação", sample.moon), series: .value("Astro", "Lua"))
                        .foregroundStyle(by: .value("Astro", "Lua"))
                }
                RuleMark(y: .value("Horizonte", 0)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4])).foregroundStyle(.secondary)
                RuleMark(x: .value("Horário", date)).lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3])).foregroundStyle(.secondary)
            }.chartForegroundStyleScale(["Sol": Color.orange, "Lua": Color.cyan])
                .chartXScale(domain: day.start...day.end).chartYScale(domain: -90...90)
                .chartXAxis { AxisMarks(values: .stride(by: .hour, count: 6)) { value in
                    AxisGridLine(); AxisTick(); AxisValueLabel { if let date = value.as(Date.self) { Text(stamp(date)).font(.caption2) } }
                } }
                .chartYAxisLabel("Graus").frame(height: 200)
            Text("Curvas geométricas calculadas a cada 15 minutos. Horizonte livre representado pela linha de 0°.").font(.caption).foregroundStyle(.secondary)
        }
    }
    @ViewBuilder private func weatherSection(_ day: AstroDay, location: AstroLocation) -> some View {
        Section("Previsão e qualidade da luz") {
            Button { Task { await weather.fetch(location: location) } } label: {
                Label(weather.busy ? "Consultando…" : "Consultar previsão", systemImage: "cloud.sun")
            }.disabled(weather.busy)
            Text("A consulta envia coordenadas arredondadas a 0,01° ao Open-Meteo. Requer internet; nenhum registro, foto ou áudio é enviado.")
                .font(.caption).foregroundStyle(.secondary)
            Text(weather.message).font(.caption).foregroundStyle(.secondary)
            if let forecast = weather.snapshot, forecast.matches(location) {
                let hours = forecast.hours.filter { $0.date >= day.start && $0.date < day.end }
                Text("Consulta de \(forecast.fetchedAt.formatted(date: .abbreviated, time: .shortened)) · previsão por modelo, não medição local.")
                    .font(.caption).foregroundStyle(.secondary)
                if hours.isEmpty {
                    Text("Não há previsão guardada para o dia selecionado. A consulta cobre os próximos sete dias.").font(.footnote)
                } else {
                    if let nearest = hours.min(by: { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }) {
                        Text("Às \(stamp(nearest.date)): \(nearest.photographicNote)").font(.subheadline)
                    }
                    DisclosureGroup("Previsão por hora") {
                        ForEach(hours) { hour in
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(stamp(hour.date)) · \(number(hour.temperature, suffix: "°C")) · vento \(number(hour.windSpeed, suffix: " km/h"))").font(.subheadline.bold())
                                Text("Nuvens \(number(hour.cloudCover, suffix: "%")) · chuva \(number(hour.rainProbability, suffix: "%")) · \(number(hour.precipitation, suffix: " mm", decimals: 1))").font(.caption).foregroundStyle(.secondary)
                            }.padding(.vertical, 4)
                        }
                    }
                }
            }
            Link("Dados Open-Meteo · CC BY 4.0", destination: URL(string: "https://open-meteo.com/")!).font(.caption)
        }
    }
    private func number(_ value: Double?, suffix: String, decimals: Int = 0) -> String {
        value.map { String(format: "%.*f", decimals, $0) + suffix } ?? "—"
    }
}

private struct AstroDirectionDial: View {
    var sunAzimuth: Double
    var moonAzimuth: Double
    var body: some View {
        ZStack {
            Circle().stroke(.secondary.opacity(0.5), lineWidth: 1)
            ForEach(Array(["N", "L", "S", "O"].enumerated()), id: \.offset) { index, label in
                Text(label).font(.caption2.bold()).offset(y: -46).rotationEffect(.degrees(Double(index) * 90))
            }
            Image(systemName: "location.north.fill").font(.system(size: 33)).foregroundStyle(.orange)
                .rotationEffect(.degrees(sunAzimuth))
            Image(systemName: "moon.fill").font(.system(size: 13)).foregroundStyle(.cyan)
                .offset(y: -32).rotationEffect(.degrees(moonAzimuth))
        }.accessibilityElement(children: .ignore)
    }
}

private struct LightTimeZonePicker: View {
    @Binding var selection: String
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss
    private var zones: [String] {
        TimeZone.knownTimeZoneIdentifiers.filter { search.isEmpty || $0.localizedCaseInsensitiveContains(search) }.sorted()
    }
    var body: some View {
        NavigationStack {
            List {
                Button("Fuso do iPhone: \(TimeZone.current.identifier)") { selection = TimeZone.current.identifier; dismiss() }
                ForEach(zones, id: \.self) { value in
                    Button { selection = value; dismiss() } label: {
                        HStack { Text(value); Spacer(); if selection == value { Image(systemName: "checkmark") } }
                    }
                }
            }.navigationTitle("Fuso do local").searchable(text: $search, prompt: "Cidade ou região, como Sao_Paulo")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }
        }
    }
}

struct LightSourcesView: View {
    var body: some View {
        List {
            Section("Astronomia offline") {
                Text("Coordenadas solares e lunares: séries de Meeus adaptadas do SunCalc, com crédito a Volodymyr Agafonkin. Busca dos eventos dentro do dia civil, fuso e janelas fotográficas implementados no Wildlife.")
                Link("SunCalc — código e licença", destination: URL(string: "https://github.com/mourner/suncalc")!)
                Link("USNO — definições de nascer, pôr e crepúsculo", destination: URL(string: "https://aa.usno.navy.mil/faq/RST_defs")!)
                Link("NOAA — hipóteses de refração e horizonte", destination: URL(string: "https://gml.noaa.gov/grad/solcalc/calcdetails.html")!)
                DisclosureGroup("Licença SunCalc — BSD 2-Clause") {
                    Text(license).font(.caption).textSelection(.enabled)
                }
            }
            Section("Tempo e fotometria") {
                Text("Previsão fornecida pelo Open-Meteo, com atribuição CC BY 4.0. O endpoint gratuito é destinado a uso não comercial. Os dados guardados mantêm a data da consulta e podem estar desatualizados.")
                Link("Open-Meteo — fontes e termos", destination: URL(string: "https://open-meteo.com/en/terms")!)
                Text("EV₁₀₀ = log₂(N²/t) − log₂(ISO/100). O fotômetro lê os valores efetivos de exposição via AVFoundation e permite correção de calibração. A estimativa não é uma medição de iluminância incidente.")
                Link("Apple — exposureDuration", destination: URL(string: "https://developer.apple.com/documentation/avfoundation/avcapturedevice/exposureduration")!)
            }
        }.font(.footnote).navigationTitle("Fontes de luz")
    }
    private var license: String {
        guard let url = Bundle.main.url(forResource: "Astronomy-LICENSE", withExtension: "txt"), let value = try? String(contentsOf: url, encoding: .utf8) else {
            return "Licença BSD 2-Clause — Copyright (c) 2026, Volodymyr Agafonkin. Texto completo em github.com/mourner/suncalc/blob/master/LICENSE."
        }
        return value
    }
}
