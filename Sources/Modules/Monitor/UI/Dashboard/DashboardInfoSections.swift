import SwiftUI
import AppKit

struct TimeSection: View {
    @EnvironmentObject var settings: MonitorConfig
    @EnvironmentObject var calendar: CalendarStore
    @State private var monthOffset = 0

    var body: some View {
        TimelineView(.everyMinute) { ctx in
            let now = ctx.date
            MetricRow(kind: .time, middle: now.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()),
                      value: now.formatted(date: .omitted, time: .shortened)) {
                let clocks = settings.value.time.worldClocks.compactMap(TimeZone.init(identifier:))
                if !clocks.isEmpty {
                    VStack(spacing: 4) {
                        ForEach(clocks, id: \.identifier) { tz in
                            Row(Self.city(tz), Self.clock(now, tz))
                        }
                    }
                }
                MonthGrid(offset: $monthOffset, today: now)
                if settings.value.time.showEvents {
                    GroupLabel("Upcoming")
                    if !calendar.authorized {
                        Button("Allow Calendar Access") { calendar.requestAccess() }.font(.system(size: 12))
                    } else if calendar.events.isEmpty {
                        Text("Nothing scheduled this week").font(.system(size: 12)).foregroundStyle(.secondary)
                    } else {
                        ForEach(calendar.events.prefix(5)) { EventRow(event: $0) }
                    }
                }
            }
        }
    }

    static func city(_ tz: TimeZone) -> String {
        tz.identifier.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? tz.identifier
    }

    private static var formatters: [String: DateFormatter] = [:]

    static func clock(_ d: Date, _ tz: TimeZone) -> String {
        let f = formatters[tz.identifier] ?? {
            let f = DateFormatter()
            f.timeZone = tz
            f.dateFormat = DateFormatter.dateFormat(fromTemplate: "EEE j:mm", options: 0, locale: .current)
            formatters[tz.identifier] = f
            return f
        }()
        return f.string(from: d)
    }
}

struct WeatherSection: View {
    @EnvironmentObject var services: MonitorServices
    @EnvironmentObject var store: WeatherStore
    @EnvironmentObject var settings: MonitorConfig

    var body: some View {
        let unit = settings.value.tempUnit
        let c = store.current
        let subtitle = c.map {
            let desc = WeatherCode.description($0.code)
            return store.placeName.isEmpty ? desc : "\(desc) · \(store.placeName)"
        } ?? (store.error == nil ? "Loading…" : "Set a location")
        MetricRow(kind: .weather,
                  middle: subtitle,
                  value: c.map { Fmt.temperature($0.temperature, unit: unit) } ?? "—",
                  valueSymbol: c.map { WeatherCode.symbol($0.code, isDay: $0.isDay) }) {
            if let e = store.error {
                Text(e).font(.system(size: 12)).foregroundStyle(Palette.warn).fixedSize(horizontal: false, vertical: true)
            }
            if let c {
                let stats: [StatItem] = {
                    var list = [StatItem("Feels like", Fmt.temperature(c.apparent, unit: unit))]
                    if let d = store.daily.first {
                        list.append(StatItem("High / Low", "\(Fmt.temperature(d.high, unit: unit)) / \(Fmt.temperature(d.low, unit: unit))"))
                        list.append(StatItem("Rain", "\(d.precipitationChance)%"))
                    } else {
                        list.append(StatItem("Wind", Self.wind(c)))
                    }
                    return list
                }()
                StatStrip(items: stats)
                if !store.hourly.isEmpty {
                    GroupLabel("Next Hours")
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 14) {
                            ForEach(store.hourly) { h in
                                VStack(spacing: 4) {
                                    Text(h.time.formatted(.dateTime.hour())).font(.system(size: 10)).foregroundStyle(.secondary)
                                    Image(systemName: WeatherCode.symbol(h.code, isDay: h.isDay))
                                        .symbolRenderingMode(.multicolor).font(.system(size: 13)).frame(height: 16)
                                    Text(Fmt.temperature(h.temperature, unit: unit)).font(.system(size: 11, weight: .medium)).monospacedDigit()
                                }
                            }
                        }
                    }
                }
                if !store.daily.isEmpty {
                    GroupLabel("This Week")
                    VStack(spacing: 5) {
                        ForEach(store.daily) { d in
                            HStack(spacing: 8) {
                                Text(Calendar.current.isDateInToday(d.date) ? "Today" : d.date.formatted(.dateTime.weekday(.abbreviated)))
                                    .frame(width: 44, alignment: .leading)
                                Image(systemName: WeatherCode.symbol(d.code)).symbolRenderingMode(.multicolor).frame(width: 20)
                                Spacer()
                                Text("\(Fmt.temperature(d.high, unit: unit)) / \(Fmt.temperature(d.low, unit: unit))")
                                    .monospacedDigit().foregroundStyle(.secondary)
                            }
                            .font(.system(size: 12))
                        }
                    }
                }
            }
            HStack(spacing: 10) {
                if let u = store.lastUpdated {
                    Text("Updated \(u.formatted(date: .omitted, time: .shortened))")
                        .font(.system(size: 10.5)).foregroundStyle(.tertiary)
                }
                Spacer()
                if store.loading { ProgressView().controlSize(.mini) }
                Button("Refresh") { store.refresh() }.buttonStyle(.link)
                Button("Location…") { services.openSettings() }.buttonStyle(.link)
            }
            .font(.system(size: 11.5))
        }
    }

    static func wind(_ c: WeatherCurrent) -> String {
        let dirs = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        let d = dirs[Int((c.windDirection + 22.5) / 45) % 8]
        if Locale.current.measurementSystem == .us { return String(format: "%.0f mph %@", c.windSpeed * 0.621371, d) }
        return String(format: "%.0f km/h %@", c.windSpeed, d)
    }
}
