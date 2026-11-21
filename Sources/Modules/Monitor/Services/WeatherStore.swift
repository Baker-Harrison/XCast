import Foundation
import XCastKit
import Combine

struct WeatherCurrent: Equatable {
    var temperature: Double
    var apparent: Double
    var humidity: Double
    var windSpeed: Double
    var windDirection: Double
    var pressure: Double
    var precipitation: Double
    var uvIndex: Double?
    var code: Int
    var isDay: Bool
}

struct HourForecast: Identifiable, Equatable {
    let time: Date
    let temperature: Double
    let code: Int
    let precipitationChance: Int
    let isDay: Bool
    var id: Date { time }
}

struct DayForecast: Identifiable, Equatable {
    let date: Date
    let high: Double
    let low: Double
    let code: Int
    let precipitationChance: Int
    let sunrise: Date?
    let sunset: Date?
    var id: Date { date }
}

enum WeatherCode {
    static func symbol(_ code: Int, isDay: Bool = true) -> String {
        switch code {
        case 0: return isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51, 53, 55, 56, 57: return "cloud.drizzle.fill"
        case 61, 63, 66: return "cloud.rain.fill"
        case 65, 67: return "cloud.heavyrain.fill"
        case 71, 73, 75, 77, 85, 86: return "cloud.snow.fill"
        case 80, 81, 82: return isDay ? "cloud.sun.rain.fill" : "cloud.moon.rain.fill"
        case 95, 96, 99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }

    static func description(_ code: Int) -> String {
        switch code {
        case 0: return "Clear"
        case 1: return "Mostly Clear"
        case 2: return "Partly Cloudy"
        case 3: return "Overcast"
        case 45, 48: return "Fog"
        case 51, 53, 55: return "Drizzle"
        case 56, 57: return "Freezing Drizzle"
        case 61: return "Light Rain"
        case 63: return "Rain"
        case 65: return "Heavy Rain"
        case 66, 67: return "Freezing Rain"
        case 71: return "Light Snow"
        case 73: return "Snow"
        case 75: return "Heavy Snow"
        case 77: return "Snow Grains"
        case 80, 81: return "Showers"
        case 82: return "Heavy Showers"
        case 85, 86: return "Snow Showers"
        case 95: return "Thunderstorm"
        case 96, 99: return "Thunderstorm, Hail"
        default: return "—"
        }
    }
}

@MainActor
final class WeatherStore: ObservableObject {
    private unowned let services: MonitorServices

    init(services: MonitorServices) {
        self.services = services
    }

    @Published var current: WeatherCurrent?
    @Published var hourly: [HourForecast] = []
    @Published var daily: [DayForecast] = []
    @Published var placeName: String = ""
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
        let full = services.config
        let inMenuBar = full.statusItem && full.menuBar.metrics.contains(.weather)
        timer?.invalidate()
        timer = nil
        guard inMenuBar else { return }
        refresh()
        timer = MainThread.repeating(every: 15 * 60, tolerance: 60) { [weak self] in self?.refresh() }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        cancellable = nil
    }

    var hasLocation: Bool {
        let cfg = services.config.weather
        return cfg.useCurrentLocation || cfg.location != nil
    }

    func refresh(force: Bool = false) {
        let full = services.config
        let cfg = full.weather
        let inMenuBar = full.statusItem && full.menuBar.metrics.contains(.weather)
        let wanted = inMenuBar || (force && (cfg.enabled || hasLocation))
        guard wanted, !loading else { return }
        loading = true
        Task { await load(cfg) }
    }

    @MainActor
    private func finish(_ error: String?) {
        self.error = error
        loading = false
    }

    private func load(_ cfg: WeatherConfig) async {
        var lat: Double, lon: Double, name: String
        if cfg.useCurrentLocation {
            guard let loc = await services.location.requestLocation() else {
                finish("Location unavailable. Allow location access in System Settings, or choose a city.")
                return
            }
            lat = loc.coordinate.latitude
            lon = loc.coordinate.longitude
            let place = await services.location.placeName(for: loc)
            name = place.map { $0.1.isEmpty ? $0.0 : "\($0.0), \($0.1)" } ?? "Current Location"
        } else if let l = cfg.location {
            lat = l.latitude; lon = l.longitude; name = l.displayName
        } else {
            finish("Choose a location in System Monitor settings.")
            return
        }

        var comps = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        comps.queryItems = [
            .init(name: "latitude", value: String(format: "%.4f", lat)),
            .init(name: "longitude", value: String(format: "%.4f", lon)),
            .init(name: "current", value: "temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m,wind_direction_10m,precipitation,pressure_msl,uv_index,is_day"),
            .init(name: "hourly", value: "temperature_2m,weather_code,precipitation_probability,is_day"),
            .init(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,precipitation_probability_max"),
            .init(name: "timezone", value: "auto"),
            .init(name: "forecast_days", value: "7"),
            .init(name: "timeformat", value: "unixtime"),
        ]
        do {
            let (data, _) = try await URLSession.shared.data(from: comps.url!)
            let r = try JSONDecoder().decode(OpenMeteoResponse.self, from: data)
            let now = Date()
            let cur = WeatherCurrent(
                temperature: r.current.temperature_2m,
                apparent: r.current.apparent_temperature,
                humidity: r.current.relative_humidity_2m,
                windSpeed: r.current.wind_speed_10m,
                windDirection: r.current.wind_direction_10m,
                pressure: r.current.pressure_msl,
                precipitation: r.current.precipitation,
                uvIndex: r.current.uv_index,
                code: r.current.weather_code,
                isDay: r.current.is_day == 1
            )
            var hours: [HourForecast] = []
            for i in r.hourly.time.indices {
                let t = Date(timeIntervalSince1970: r.hourly.time[i])
                guard t > now.addingTimeInterval(-3600) else { continue }
                hours.append(HourForecast(time: t, temperature: r.hourly.temperature_2m[i] ?? 0,
                                          code: r.hourly.weather_code[i] ?? 0,
                                          precipitationChance: r.hourly.precipitation_probability[i] ?? 0,
                                          isDay: (r.hourly.is_day[i] ?? 1) == 1))
                if hours.count >= 24 { break }
            }
            var days: [DayForecast] = []
            for i in r.daily.time.indices {
                days.append(DayForecast(
                    date: Date(timeIntervalSince1970: r.daily.time[i]),
                    high: r.daily.temperature_2m_max[i] ?? 0,
                    low: r.daily.temperature_2m_min[i] ?? 0,
                    code: r.daily.weather_code[i] ?? 0,
                    precipitationChance: r.daily.precipitation_probability_max[i] ?? 0,
                    sunrise: r.daily.sunrise[i].map { Date(timeIntervalSince1970: $0) },
                    sunset: r.daily.sunset[i].map { Date(timeIntervalSince1970: $0) }
                ))
            }
            let (h, d, place) = (hours, days, name)
            await MainActor.run {
                self.current = cur
                self.hourly = h
                self.daily = d
                self.placeName = place
                self.lastUpdated = now
            }
            finish(nil)
        } catch {
            finish("Couldn't load weather: \(error.localizedDescription)")
        }
    }

    static func search(_ query: String) async -> [WeatherLocation] {
        var comps = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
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
    struct Current: Decodable {
        let temperature_2m: Double
        let apparent_temperature: Double
        let relative_humidity_2m: Double
        let weather_code: Int
        let wind_speed_10m: Double
        let wind_direction_10m: Double
        let precipitation: Double
        let pressure_msl: Double
        let uv_index: Double?
        let is_day: Int
    }
    struct Hourly: Decodable {
        let time: [Double]
        let temperature_2m: [Double?]
        let weather_code: [Int?]
        let precipitation_probability: [Int?]
        let is_day: [Int?]
    }
    struct Daily: Decodable {
        let time: [Double]
        let weather_code: [Int?]
        let temperature_2m_max: [Double?]
        let temperature_2m_min: [Double?]
        let sunrise: [Double?]
        let sunset: [Double?]
        let precipitation_probability_max: [Int?]
    }
    let current: Current
    let hourly: Hourly
    let daily: Daily
}

private struct GeocodeResponse: Decodable {
    struct Result: Decodable {
        let name: String
        let latitude: Double
        let longitude: Double
        let country: String?
        let admin1: String?
    }
    let results: [Result]?
}
