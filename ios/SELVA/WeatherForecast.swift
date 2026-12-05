import Foundation
import Combine

struct LightWeatherHour: Identifiable, Codable, Sendable {
    var date: Date
    var temperature: Double?
    var cloudCover: Double?
    var rainProbability: Double?
    var precipitation: Double?
    var windSpeed: Double?
    var id: Date { date }
    var photographicNote: String {
        if (rainProbability ?? 0) >= 70 { return "Chuva provável: proteja o equipamento e reveja o acesso." }
        if (windSpeed ?? 0) >= 30 { return "Vento forte para macro e teleobjetivas: aumente a estabilidade." }
        if (cloudCover ?? 0) >= 80 { return "Céu encoberto: tende a produzir luz mais difusa." }
        if (cloudCover ?? 100) <= 20 { return "Poucas nuvens: maior chance de luz direta e contraste alto." }
        return "Nebulosidade variável: a direção e o contraste podem mudar." }
}

struct LightWeatherSnapshot: Codable, Sendable {
    var location: AstroLocation
    var fetchedAt: Date
    var hours: [LightWeatherHour]
    func matches(_ location: AstroLocation) -> Bool {
        abs(self.location.latitude - location.latitude) <= 0.006 && abs(self.location.longitude - location.longitude) <= 0.006
    }
}

private actor LightWeatherDisk {
    private var url: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Wildlife", isDirectory: true).appendingPathComponent("light-weather.json")
    }
    func load() -> LightWeatherSnapshot? {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 1_000_000,
              let data = try? Data(contentsOf: url), let value = try? JSONDecoder().decode(LightWeatherSnapshot.self, from: data),
              value.location.isValid, value.hours.count <= 400 else { return nil }
        return value
    }
    func save(_ value: LightWeatherSnapshot) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

@MainActor final class LightWeatherStore: ObservableObject {
    @Published private(set) var snapshot: LightWeatherSnapshot?
    @Published private(set) var busy = false
    @Published private(set) var message = "A previsão é consultada somente quando você solicitar."
    private let disk = LightWeatherDisk()
    private var requestID = UUID()
    init() {
        Task { [weak self] in
            guard let self else { return }
            let saved = await self.disk.load()
            if self.snapshot == nil { self.snapshot = saved }
        }
    }
    func fetch(location: AstroLocation) async {
        guard location.isValid, !busy else { return }
        let approximate = AstroLocation(latitude: (location.latitude * 100).rounded() / 100,
                                        longitude: (location.longitude * 100).rounded() / 100)
        if let snapshot, snapshot.matches(approximate), Date().timeIntervalSince(snapshot.fetchedAt) < 900 {
            message = "Previsão já atualizada nos últimos 15 minutos."; return
        }
        let requestID = UUID(); self.requestID = requestID; busy = true
        defer { if self.requestID == requestID { busy = false } }
        do {
            var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
            components.queryItems = [
                URLQueryItem(name: "latitude", value: String(approximate.latitude)),
                URLQueryItem(name: "longitude", value: String(approximate.longitude)),
                URLQueryItem(name: "hourly", value: "temperature_2m,cloud_cover,precipitation_probability,precipitation,wind_speed_10m"),
                URLQueryItem(name: "forecast_days", value: "7"), URLQueryItem(name: "timeformat", value: "unixtime"),
                URLQueryItem(name: "timezone", value: "UTC"), URLQueryItem(name: "wind_speed_unit", value: "kmh"),
                URLQueryItem(name: "temperature_unit", value: "celsius"), URLQueryItem(name: "precipitation_unit", value: "mm")
            ]
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 15; configuration.timeoutIntervalForResource = 20
            configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
            let session = URLSession(configuration: configuration)
            defer { session.invalidateAndCancel() }
            let (data, response) = try await session.data(from: components.url!)
            try Task.checkCancellation()
            guard self.requestID == requestID else { return }
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  http.url?.host == "api.open-meteo.com", data.count < 1_000_000 else { throw URLError(.badServerResponse) }
            let decoded = try JSONDecoder().decode(OpenMeteoResponse.self, from: data)
            guard decoded.hourly.time.count <= 400 else { throw URLError(.cannotDecodeContentData) }
            let series = decoded.hourly
            func safe(_ values: [Double?], _ index: Int, range: ClosedRange<Double>) -> Double? {
                guard values.indices.contains(index), let value = values[index], value.isFinite, range.contains(value) else { return nil }; return value
            }
            let hours = series.time.enumerated().compactMap { index, timestamp -> LightWeatherHour? in
                guard timestamp.isFinite, timestamp > 0 else { return nil }
                return LightWeatherHour(date: Date(timeIntervalSince1970: timestamp),
                    temperature: safe(series.temperature_2m, index, range: -100...70),
                    cloudCover: safe(series.cloud_cover, index, range: 0...100),
                    rainProbability: safe(series.precipitation_probability, index, range: 0...100),
                    precipitation: safe(series.precipitation, index, range: 0...1000),
                    windSpeed: safe(series.wind_speed_10m, index, range: 0...500))
            }
            guard !hours.isEmpty else { throw URLError(.cannotDecodeContentData) }
            let value = LightWeatherSnapshot(location: approximate, fetchedAt: Date(), hours: hours)
            snapshot = value
            do { try await disk.save(value); message = "Previsão atualizada e guardada para consulta sem internet." }
            catch { message = "Previsão atualizada. Não foi possível guardar a cópia local." }
        } catch is CancellationError { message = "Consulta cancelada." }
        catch { message = "Não foi possível consultar a previsão. A cópia anterior, se houver, continua identificada pela data." }
    }
    private struct OpenMeteoResponse: Decodable {
        var hourly: Series
        struct Series: Decodable {
            var time: [Double]
            var temperature_2m: [Double?]
            var cloud_cover: [Double?]
            var precipitation_probability: [Double?]
            var precipitation: [Double?]
            var wind_speed_10m: [Double?]
        }
    }
}
