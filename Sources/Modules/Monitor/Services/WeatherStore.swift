import Foundation
import XCastKit
import Combine

struct WeatherCurrent: Equatable, Sendable {
    var temperature: Double, apparent: Double, windSpeed: Double, windDirection: Double, code: Int, isDay: Bool
}

struct HourForecast: Identifiable, Equatable, Sendable {
    let time: Date, temperature: Double, code: Int, isDay: Bool
    var id: Date { time }
}

struct DayForecast: Identifiable, Equatable, Sendable {
    let date: Date, high: Double, low: Double, code: Int, precipitationChance: Int
    var id: Date { date }
}

enum WeatherCode {
    static func symbol(_ code: Int, isDay: Bool = true) -> String {
        switch code {
        case 0: isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: "cloud.fill"
        case 45, 48: "cloud.fog.fill"
        case 51, 53, 55, 56, 57: "cloud.drizzle.fill"
        case 61, 63, 66: "cloud.rain.fill"
        case 65, 67: "cloud.heavyrain.fill"
        case 71, 73, 75, 77, 85, 86: "cloud.snow.fill"
        case 80, 81, 82: isDay ? "cloud.sun.rain.fill" : "cloud.moon.rain.fill"
        case 95, 96, 99: "cloud.bolt.rain.fill"
        default: "cloud.fill"
        }
    }

    private static let descriptions: [Int: String] = [
        0: "Clear", 1: "Mostly Clear", 2: "Partly Cloudy", 3: "Overcast", 45: "Fog", 48: "Fog",
        51: "Drizzle", 53: "Drizzle", 55: "Drizzle", 56: "Freezing Drizzle", 57: "Freezing Drizzle",
        61: "Light Rain", 63: "Rain", 65: "Heavy Rain", 66: "Freezing Rain", 67: "Freezing Rain",
        71: "Light Snow", 73: "Snow", 75: "Heavy Snow", 77: "Snow Grains",
        80: "Showers", 81: "Showers", 82: "Heavy Showers", 85: "Snow Showers", 86: "Snow Showers",
        95: "Thunderstorm", 96: "Thunderstorm, Hail", 99: "Thunderstorm, Hail",
    ]

    static func description(_ code: Int) -> String { descriptions[code] ?? "—" }
}

@MainActor
final class WeatherStore: ObservableObject {
    private unowned let services: MonitorServices
    init(services: MonitorServices) { self.services = services }

    @Published var current: WeatherCurrent?
    @Published var hourly: [HourForecast] = []
    @Published var daily: [DayForecast] = []
    @Published var placeName = ""
    @Published var lastUpdated: Date?
    @Published var error: String?
    @Published var loading = false

    private var timer: Timer?
    private var cancellable: AnyCancellable?

    func start() {
        cancellable = services.settings.$value
            .map { [($0.statusItem && $0.menuBar.metrics.contains(.weather)) ? "1" : "0", $0.weather.useCurrentLocation ? "1" : "0", $0.weather.location?.id ?? ""] }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.syncTimerAndRefresh() }
        syncTimerAndRefresh()
    }

    private func syncTimerAndRefresh() {
        timer?.invalidate(); timer = nil
        let full = services.config
        guard full.statusItem && full.menuBar.metrics.contains(.weather) else { return }
        refresh()
        timer = MainThread.repeating(every: 15 * 60, tolerance: 60) { [weak self] in self?.refresh() }
    }

    func stop() { timer?.invalidate(); timer = nil; cancellable = nil }

    var hasLocation: Bool { services.config.weather.useCurrentLocation || services.config.weather.location != nil }

    func refresh(force: Bool = false) {
        let full = services.config, cfg = full.weather
        let inMenuBar = full.statusItem && full.menuBar.metrics.contains(.weather)
        guard inMenuBar || (force && (cfg.enabled || hasLocation)), !loading else { return }
        loading = true
        Task { await load(cfg) }
    }

    private func finish(_ error: String?) { self.error = error; loading = false }

    private func load(_ cfg: WeatherConfig) async {
        let lat: Double, lon: Double, name: String
        if cfg.useCurrentLocation {
            guard let loc = await services.location.requestLocation() else {
                finish("Location unavailable. Allow location access in System Settings, or choose a city."); return
            }
            lat = loc.coordinate.latitude; lon = loc.coordinate.longitude
            let place = await services.location.placeName(for: loc)
            name = place.map { $0.1.isEmpty ? $0.0 : "\($0.0), \($0.1)" } ?? "Current Location"
        } else if let l = cfg.location {
            lat = l.latitude; lon = l.longitude; name = l.displayName
        } else {
            finish("Choose a location in System Monitor settings."); return
        }

        do {
            let (cur, hours, days, now) = try await Self.fetchForecast(lat: lat, lon: lon)
            current = cur; hourly = hours; daily = days; placeName = name; lastUpdated = now
            finish(nil)
        } catch {
            finish("Couldn't load weather: \(error.localizedDescription)")
        }
    }

    nonisolated private static func fetchForecast(lat: Double, lon: Double) async throws -> (WeatherCurrent, [HourForecast], [DayForecast], Date) {
        guard var comps = URLComponents(string: "https://api.open-meteo.com/v1/forecast") else { throw URLError(.badURL) }
        comps.queryItems = [
            .init(name: "latitude", value: String(format: "%.4f", lat)),
            .init(name: "longitude", value: String(format: "%.4f", lon)),
            .init(name: "current", value: "temperature_2m,apparent_temperature,weather_code,wind_speed_10m,wind_direction_10m,is_day"),
            .init(name: "hourly", value: "temperature_2m,weather_code,is_day"),
            .init(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max"),
            .init(name: "timezone", value: "auto"),
            .init(name: "forecast_days", value: "7"),
            .init(name: "timeformat", value: "unixtime"),
        ]
        guard let url = comps.url else { throw URLError(.badURL) }
        let (data, _) = try await URLSession.shared.data(from: url)
        let r = try JSONDecoder().decode(OpenMeteoResponse.self, from: data)
        let now = Date()
        let cur = WeatherCurrent(temperature: r.current.temperature_2m, apparent: r.current.apparent_temperature,
                                 windSpeed: r.current.wind_speed_10m, windDirection: r.current.wind_direction_10m,
                                 code: r.current.weather_code, isDay: r.current.is_day == 1)
        func at<T>(_ xs: [T?], _ i: Int, _ fallback: T) -> T { (i < xs.count ? xs[i] : nil) ?? fallback }
        let cutoff = now.addingTimeInterval(-3600)
        var hours: [HourForecast] = []
        for i in r.hourly.time.indices {
            let t = Date(timeIntervalSince1970: r.hourly.time[i])
            guard t > cutoff else { continue }
            hours.append(HourForecast(time: t, temperature: at(r.hourly.temperature_2m, i, 0),
                                      code: at(r.hourly.weather_code, i, 0), isDay: at(r.hourly.is_day, i, 1) == 1))
            if hours.count >= 24 { break }
        }
        let days = r.daily.time.indices.map { i in
            DayForecast(date: Date(timeIntervalSince1970: r.daily.time[i]),
                        high: at(r.daily.temperature_2m_max, i, 0), low: at(r.daily.temperature_2m_min, i, 0),
                        code: at(r.daily.weather_code, i, 0), precipitationChance: at(r.daily.precipitation_probability_max, i, 0))
        }
        return (cur, hours, days, now)
    }

    nonisolated static func search(_ query: String) async -> [WeatherLocation] {
        guard var comps = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search") else { return [] }
        comps.queryItems = [.init(name: "name", value: query), .init(name: "count", value: "8"), .init(name: "language", value: "en")]
        guard let url = comps.url, let (data, _) = try? await URLSession.shared.data(from: url),
            let r = try? JSONDecoder().decode(GeocodeResponse.self, from: data) else { return [] }
        return (r.results ?? []).map {
            WeatherLocation(name: $0.name, region: [$0.admin1, $0.country].compactMap { $0 }.joined(separator: ", "),
                            latitude: $0.latitude, longitude: $0.longitude)
        }
    }
}

private struct OpenMeteoResponse: Decodable {
    struct Current: Decodable { let temperature_2m, apparent_temperature, wind_speed_10m, wind_direction_10m: Double; let weather_code, is_day: Int }
    struct Hourly: Decodable { let time: [Double]; let temperature_2m: [Double?]; let weather_code, is_day: [Int?] }
    struct Daily: Decodable { let time: [Double]; let weather_code, precipitation_probability_max: [Int?]; let temperature_2m_max, temperature_2m_min: [Double?] }
    let current: Current, hourly: Hourly, daily: Daily
}

private struct GeocodeResponse: Decodable {
    struct Result: Decodable { let name: String; let latitude, longitude: Double; let country, admin1: String? }
    let results: [Result]?
}
