import Combine
import CoreLocation
import Foundation
import Observation
import XCastKit

struct WeatherCurrent: Equatable, Sendable { var temperature, apparent, windSpeed, windDirection: Double; var code: Int; var isDay: Bool }
struct HourForecast: Identifiable, Equatable, Sendable { let time: Date, temperature: Double, code: Int, isDay: Bool; var id: Date { time } }
struct DayForecast: Identifiable, Equatable, Sendable { let date: Date, high: Double, low: Double, code: Int, precipitationChance: Int; var id: Date { date } }

enum WeatherCode {
    static func symbol(_ code: Int, isDay: Bool = true) -> String {
        switch code {
        case 0: isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: isDay ? "cloud.sun.fill" : "cloud.moon.fill"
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
        71: "Light Snow", 73: "Snow", 75: "Heavy Snow", 77: "Snow Grains", 80: "Showers", 81: "Showers", 82: "Heavy Showers",
        85: "Snow Showers", 86: "Snow Showers", 95: "Thunderstorm", 96: "Thunderstorm, Hail", 99: "Thunderstorm, Hail",
    ]
    static func description(_ code: Int) -> String { descriptions[code] ?? "—" }
}

@MainActor
final class LocationProvider: NSObject, @preconcurrency CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuations: [CheckedContinuation<CLLocation?, Never>] = [], timeoutTask: Task<Void, Never>?
    var status: CLAuthorizationStatus { manager.authorizationStatus }
    override init() { super.init(); manager.delegate = self; manager.desiredAccuracy = kCLLocationAccuracyKilometer }

    func requestLocation() async -> CLLocation? {
        await withCheckedContinuation { cont in
            continuations.append(cont)
            switch manager.authorizationStatus {
            case .denied, .restricted: finish(nil)
            case .notDetermined: scheduleTimeout(); manager.requestWhenInUseAuthorization()
            default: scheduleTimeout(); manager.requestLocation()
            }
        }
    }
    private func scheduleTimeout() { timeoutTask?.cancel(); timeoutTask = MainThread.after(15) { [weak self] in if let self, !self.continuations.isEmpty { self.finish(self.manager.location) } } }
    private func finish(_ loc: CLLocation?) { timeoutTask?.cancel(); timeoutTask = nil; let pending = continuations; continuations.removeAll(); pending.forEach { $0.resume(returning: loc) } }
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard !continuations.isEmpty else { return }
        switch manager.authorizationStatus { case .notDetermined: break; case .denied, .restricted: finish(nil); default: manager.requestLocation() }
    }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) { finish(locations.last) }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) { finish(manager.location) }
    func placeName(for location: CLLocation) async -> String {
        guard let p = try? await CLGeocoder().reverseGeocodeLocation(location).first else { return "Current Location" }
        return [p.locality ?? p.name ?? "Current Location", p.administrativeArea ?? p.country].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

@Observable
@MainActor
final class WeatherStore {
    @ObservationIgnored private unowned let services: MonitorServices
    init(services: MonitorServices) { self.services = services }
    var current: WeatherCurrent?; var hourly: [HourForecast] = []; var daily: [DayForecast] = []
    var placeName = ""; var lastUpdated: Date?; var error: String?; var loading = false
    @ObservationIgnored private var timer: Timer?; @ObservationIgnored private var cancellable: AnyCancellable?
    @ObservationIgnored private var request: Task<Void, Never>?
    var hasLocation: Bool { services.config.weather.useCurrentLocation || services.config.weather.location != nil }

    func start() {
        cancellable = services.settings.$value
            .map { [($0.statusItem && $0.menuBar.metrics.contains(.weather)) ? "1" : "0", $0.weather.useCurrentLocation ? "1" : "0", $0.weather.location?.id ?? ""] }
            .removeDuplicates().dropFirst().receive(on: RunLoop.main).sink { [weak self] _ in self?.syncTimerAndRefresh() }
        syncTimerAndRefresh()
    }
    private func syncTimerAndRefresh() {
        let restart = loading
        cancelRequest()
        current = nil; hourly = []; daily = []; placeName = ""; lastUpdated = nil; error = nil
        timer?.invalidate(); timer = nil
        guard services.config.statusItem && services.config.menuBar.metrics.contains(.weather) else { if restart { refresh(force: true) }; return }
        refresh(); timer = MainThread.repeating(every: 15 * 60, tolerance: 60) { [weak self] in self?.refresh() }
    }
    private func cancelRequest() { request?.cancel(); request = nil; loading = false }
    func stop() { cancelRequest(); timer?.invalidate(); timer = nil; cancellable = nil }
    func refresh(force: Bool = false) {
        let full = services.config, inMenuBar = full.statusItem && full.menuBar.metrics.contains(.weather)
        guard inMenuBar || (force && (full.weather.enabled || hasLocation)), !loading else { return }
        loading = true; request = Task { [weak self] in await self?.load(full.weather) }
    }

    private func load(_ cfg: WeatherConfig) async {
        defer { if !Task.isCancelled { loading = false; request = nil } }
        guard !Task.isCancelled else { return }
        let lat: Double, lon: Double, name: String
        if cfg.useCurrentLocation {
            let location = await services.location.requestLocation()
            guard !Task.isCancelled else { return }
            guard let loc = location else { error = "Location unavailable. Allow location access in System Settings, or choose a city."; return }
            lat = loc.coordinate.latitude; lon = loc.coordinate.longitude; name = await services.location.placeName(for: loc)
        } else if let l = cfg.location { lat = l.latitude; lon = l.longitude; name = l.displayName }
        else { error = "Choose a location in System Monitor settings."; return }
        do {
            try Task.checkCancellation()
            let (cur, hours, days, now) = try await Self.fetchForecast(lat: lat, lon: lon)
            guard !Task.isCancelled, cfg == services.config.weather else { return }
            current = cur; hourly = hours; daily = days; placeName = name; lastUpdated = now; error = nil; services.renderer.refresh()
        } catch { guard !Task.isCancelled else { return }; self.error = "Couldn't load weather: \(error.localizedDescription)" }
    }

    nonisolated private static func fetchForecast(lat: Double, lon: Double) async throws -> (WeatherCurrent, [HourForecast], [DayForecast], Date) {
        guard var comps = URLComponents(string: "https://api.open-meteo.com/v1/forecast") else { throw URLError(.badURL) }
        comps.queryItems = [.init(name: "latitude", value: String(format: "%.4f", lat)), .init(name: "longitude", value: String(format: "%.4f", lon)),
                            .init(name: "current", value: "temperature_2m,apparent_temperature,weather_code,wind_speed_10m,wind_direction_10m,is_day"),
                            .init(name: "hourly", value: "temperature_2m,weather_code,is_day"), .init(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max"),
                            .init(name: "timezone", value: "auto"), .init(name: "forecast_days", value: "7"), .init(name: "timeformat", value: "unixtime")]
        guard let url = comps.url else { throw URLError(.badURL) }
        let (data, _) = try await URLSession.shared.data(from: url)
        let r = try JSONDecoder().decode(OpenMeteoResponse.self, from: data), now = Date(), cutoff = now.addingTimeInterval(-3600)
        let cur = WeatherCurrent(temperature: r.current.temperature_2m, apparent: r.current.apparent_temperature, windSpeed: r.current.wind_speed_10m, windDirection: r.current.wind_direction_10m, code: r.current.weather_code, isDay: r.current.is_day == 1)
        func at<T>(_ xs: [T?], _ i: Int, _ d: T) -> T { (i < xs.count ? xs[i] : nil) ?? d }
        let hours = Array(r.hourly.time.indices.compactMap { i -> HourForecast? in let t = Date(timeIntervalSince1970: r.hourly.time[i]); return t > cutoff ? HourForecast(time: t, temperature: at(r.hourly.temperature_2m, i, 0), code: at(r.hourly.weather_code, i, 0), isDay: at(r.hourly.is_day, i, 1) == 1) : nil }.prefix(24))
        let days = r.daily.time.indices.map { i in DayForecast(date: Date(timeIntervalSince1970: r.daily.time[i]), high: at(r.daily.temperature_2m_max, i, 0), low: at(r.daily.temperature_2m_min, i, 0), code: at(r.daily.weather_code, i, 0), precipitationChance: at(r.daily.precipitation_probability_max, i, 0)) }
        return (cur, hours, days, now)
    }

    nonisolated static func search(_ query: String) async -> [WeatherLocation] {
        guard var comps = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search") else { return [] }
        comps.queryItems = [.init(name: "name", value: query), .init(name: "count", value: "8"), .init(name: "language", value: "en")]
        guard let url = comps.url, let (data, _) = try? await URLSession.shared.data(from: url), let r = try? JSONDecoder().decode(GeocodeResponse.self, from: data) else { return [] }
        return (r.results ?? []).map { WeatherLocation(name: $0.name, region: [$0.admin1, $0.country].compactMap { $0 }.joined(separator: ", "), latitude: $0.latitude, longitude: $0.longitude) }
    }
}

private struct OpenMeteoResponse: Decodable {
    struct Current: Decodable { let temperature_2m, apparent_temperature, wind_speed_10m, wind_direction_10m: Double; let weather_code, is_day: Int }
    struct Hourly: Decodable { let time: [Double]; let temperature_2m: [Double?]; let weather_code, is_day: [Int?] }
    struct Daily: Decodable { let time: [Double]; let weather_code, precipitation_probability_max: [Int?]; let temperature_2m_max, temperature_2m_min: [Double?] }
    let current: Current, hourly: Hourly, daily: Daily
}
private struct GeocodeResponse: Decodable { struct Result: Decodable { let name: String; let latitude, longitude: Double; let country, admin1: String? }; let results: [Result]? }
