import Charts
import CoreLocation
import SwiftUI

/// Hour-by-hour detail for one forecast day, from Open-Meteo.
struct DayDetail {
    struct Hour: Identifiable {
        let date: Date
        let tempC: Double
        let feelsC: Double?
        let pop: Int
        let precipMM: Double
        let code: Int
        let isDay: Bool
        let windKmh: Double?
        let gustKmh: Double?
        let windDir: Double?
        let humidity: Double?
        let cloud: Double?
        let uv: Double?
        var id: Date { date }
    }
    var hours: [Hour]
    var precipSumMM: Double?
    var precipHours: Double?
    var windMaxKmh: Double?
    var gustMaxKmh: Double?
    var windDominant: Double?
    var sunshineS: Double?
    var daylightS: Double?
}

enum DayDetailService {
    @MainActor private static var cache: [String: (Date, DayDetail)] = [:]

    @MainActor
    static func detail(for day: Date, at loc: CLLocation) async throws -> DayDetail {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        let ds = f.string(from: day)
        let key = "\(ds)-\(Int(loc.coordinate.latitude * 100))-\(Int(loc.coordinate.longitude * 100))"
        if let (t, d) = cache[key], Date().timeIntervalSince(t) < 15 * 60 { return d }

        var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        c.queryItems = [
            .init(name: "latitude", value: String(format: "%.4f", loc.coordinate.latitude)),
            .init(name: "longitude", value: String(format: "%.4f", loc.coordinate.longitude)),
            .init(name: "hourly", value: "temperature_2m,apparent_temperature,precipitation_probability,precipitation,weather_code,is_day,wind_speed_10m,wind_gusts_10m,wind_direction_10m,relative_humidity_2m,cloud_cover,uv_index"),
            .init(name: "daily", value: "precipitation_sum,precipitation_hours,wind_speed_10m_max,wind_gusts_10m_max,wind_direction_10m_dominant,sunshine_duration,daylight_duration"),
            .init(name: "start_date", value: ds),
            .init(name: "end_date", value: ds),
            .init(name: "timezone", value: "auto"),
            .init(name: "timeformat", value: "unixtime"),
        ]
        struct R: Decodable {
            struct H: Decodable {
                let time: [Double]
                let temperature_2m: [Double?]; let apparent_temperature: [Double?]
                let precipitation_probability: [Int?]; let precipitation: [Double?]
                let weather_code: [Int?]; let is_day: [Int?]
                let wind_speed_10m: [Double?]; let wind_gusts_10m: [Double?]; let wind_direction_10m: [Double?]
                let relative_humidity_2m: [Double?]; let cloud_cover: [Double?]; let uv_index: [Double?]
            }
            struct D: Decodable {
                let precipitation_sum: [Double?]; let precipitation_hours: [Double?]
                let wind_speed_10m_max: [Double?]; let wind_gusts_10m_max: [Double?]
                let wind_direction_10m_dominant: [Double?]
                let sunshine_duration: [Double?]; let daylight_duration: [Double?]
            }
            let hourly: H
            let daily: D
        }
        let (data, _) = try await URLSession.shared.data(from: c.url!)
        let r = try JSONDecoder().decode(R.self, from: data)
        let h = r.hourly
        let hours: [DayDetail.Hour] = h.time.indices.compactMap { i in
            guard let t = h.temperature_2m[i] else { return nil }
            return .init(date: Date(timeIntervalSince1970: h.time[i]), tempC: t, feelsC: h.apparent_temperature[i],
                         pop: h.precipitation_probability[i] ?? 0, precipMM: h.precipitation[i] ?? 0,
                         code: h.weather_code[i] ?? 3, isDay: (h.is_day[i] ?? 1) == 1,
                         windKmh: h.wind_speed_10m[i], gustKmh: h.wind_gusts_10m[i], windDir: h.wind_direction_10m[i],
                         humidity: h.relative_humidity_2m[i], cloud: h.cloud_cover[i], uv: h.uv_index[i])
        }
        let d = r.daily
        let detail = DayDetail(hours: hours, precipSumMM: d.precipitation_sum.first ?? nil,
                               precipHours: d.precipitation_hours.first ?? nil,
                               windMaxKmh: d.wind_speed_10m_max.first ?? nil, gustMaxKmh: d.wind_gusts_10m_max.first ?? nil,
                               windDominant: d.wind_direction_10m_dominant.first ?? nil,
                               sunshineS: d.sunshine_duration.first ?? nil, daylightS: d.daylight_duration.first ?? nil)
        cache[key] = (Date(), detail)
        return detail
    }

    @MainActor static func cached(for day: Date, at loc: CLLocation) -> DayDetail? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        let key = "\(f.string(from: day))-\(Int(loc.coordinate.latitude * 100))-\(Int(loc.coordinate.longitude * 100))"
        return cache[key]?.1
    }
}

/// Popover for a row of the 8-day forecast.
struct DayDetailView: View {
    let day: WeatherDay
    let isToday: Bool
    let location: CLLocation
    let units: Units

    @State private var detail: DayDetail?
    @State private var failed = false
    /// The rain hour under the pointer, when it's over the rain curve.
    @State private var rainHover: Date?

    init(day: WeatherDay, isToday: Bool, location: CLLocation, units: Units) {
        self.day = day
        self.isToday = isToday
        self.location = location
        self.units = units
        _detail = State(initialValue: DayDetailService.cached(for: day.date, at: location))
    }

    private let warm = Color(red: 1, green: 0.70, blue: 0.25)
    private let cool = Color(red: 0.39, green: 0.82, blue: 1)

    private func t(_ c: Double) -> Double { units.isMetric ? c : c * 9 / 5 + 32 }
    private func rainAmount(_ mm: Double) -> String {
        units.isMetric ? String(format: "%.1f mm", mm) : String(format: "%.2f in", mm / 25.4)
    }
    private var dayStart: Date { Calendar.current.startOfDay(for: day.date) }
    private func hrs(_ s: Double) -> String { "\(Int(s) / 3600)h \(Int(s) % 3600 / 60)m" }

    var body: some View {
        ScrollView { content }
            .frame(width: 400, height: 600)
            .task { await load() }
    }

    var content: some View {
            VStack(alignment: .leading, spacing: 14) {
                header
                if let d = detail, d.hours.count > 1 {
                    chart(d)
                    stats(d)
                } else if failed {
                    Label("Hourly detail unavailable", systemImage: "exclamationmark.triangle")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 180)
                }
                forecastText
                Text("Hourly detail: Open-Meteo\(day.text != nil ? ". Forecast text: National Weather Service" : "").")
                    .font(.caption2).foregroundStyle(.tertiary)
            }
            .padding(16)
            .frame(width: 400)
    }

    // MARK: Header

    private var header: some View {
        let cond = Condition.wmo(day.code, isDay: true)
        let feels = detail?.hours.compactMap(\.feelsC)
        return HStack(alignment: .center, spacing: 14) {
            Image(systemName: day.symbol ?? cond.symbol)
                .symbolRenderingMode(.multicolor)
                .font(.system(size: 40))
                .frame(width: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text(isToday ? "Today" : day.date.formatted(.dateTime.weekday(.wide)))
                    .font(.title3.weight(.semibold))
                Text(day.date.formatted(.dateTime.month(.wide).day()) + " · " + cond.text)
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                HStack(spacing: 6) {
                    Text(units.temp(day.hiC)).font(.title2.weight(.semibold))
                    Text(units.temp(day.loC)).font(.title3).foregroundStyle(.secondary)
                }
                .monospacedDigit()
                if let feels, let lo = feels.min(), let hi = feels.max() {
                    Text("Feels \(units.temp(lo))–\(units.temp(hi))").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
            }
        }
    }

    // MARK: Hourly chart

    private func chart(_ d: DayDetail) -> some View {
        let temps = d.hours.map { t($0.tempC) }
        let lo = temps.min()!, hi = temps.max()!
        let span = max(hi - lo, 4)
        let yMin = lo - span * 0.9, yMax = hi + span * 0.75
        // Rain amount as the hero chart draws it: a striped curve along the bottom.
        let peakMM = d.hours.map(\.precipMM).max() ?? 0
        let hasRain = peakMM >= 0.1
        let rainScale = max(peakMM, 2.5) * 1.1
        let rainY: (Double) -> Double = { yMin + min($0 / rainScale, 1) * (lo - yMin) * 0.9 }
        let iconY = hi + span * 0.5
        let hiH = d.hours.max { $0.tempC < $1.tempC }!, loH = d.hours.min { $0.tempC < $1.tempC }!
        let hovered = rainHover.flatMap { r in d.hours.first { $0.date == r } }
        let line = LinearGradient(colors: [warm, Color(red: 1, green: 0.84, blue: 0.42), cool], startPoint: .top, endPoint: .bottom)
        let fill = LinearGradient(colors: [warm.opacity(0.35), cool.opacity(0.10), cool.opacity(0.0)], startPoint: .top, endPoint: .bottom)
        let now = Date()

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("HOURLY").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                if hasRain {
                    HStack(spacing: 6) {
                        RainSwatch()
                        Text("RAIN")
                    }
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color(red: 0.61, green: 0.82, blue: 1))
                }
            }
            Chart {
                ForEach(d.hours) { h in
                    AreaMark(x: .value("Hour", h.date), yStart: .value("Base", yMin), yEnd: .value("Temp", t(h.tempC)),
                             series: .value("S", "fill"))
                        .foregroundStyle(fill)
                        .interpolationMethod(.catmullRom)
                }
                if hasRain {
                    ForEach(d.hours) { h in
                        AreaMark(x: .value("Hour", h.date), yStart: .value("Base", yMin), yEnd: .value("Rain", rainY(h.precipMM)),
                                 series: .value("S", "rain"))
                            .foregroundStyle(RainSwatch.stripes)
                            .interpolationMethod(.monotone)
                        LineMark(x: .value("Hour", h.date), y: .value("Rain", rainY(h.precipMM)), series: .value("S", "rainEdge"))
                            .foregroundStyle(Color(red: 0.49, green: 0.76, blue: 1))
                            .lineStyle(StrokeStyle(lineWidth: 1.3))
                            .interpolationMethod(.monotone)
                    }
                }
                ForEach(d.hours) { h in
                    LineMark(x: .value("Hour", h.date), y: .value("Temp", t(h.tempC)), series: .value("S", "line"))
                        .foregroundStyle(line)
                        .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round))
                        .interpolationMethod(.catmullRom)
                }
                ForEach(d.hours.filter { Calendar.current.component(.hour, from: $0.date) % 3 == 0 }) { h in
                    PointMark(x: .value("Hour", h.date), y: .value("Icon", iconY))
                        .symbolSize(0)
                        .annotation(position: .overlay) {
                            Image(systemName: Condition.wmo(h.code, isDay: h.isDay).symbol)
                                .symbolRenderingMode(.multicolor)
                                .font(.system(size: 13))
                        }
                }
                if isToday, let first = d.hours.first?.date, let last = d.hours.last?.date, now > first, now < last {
                    RuleMark(x: .value("Now", now))
                        .foregroundStyle(Color.primary.opacity(0.4))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                }
                extreme(hiH, color: warm, above: true)
                extreme(loH, color: cool, above: false)
                // Drawn last so the badge sits above the temperature line.
                if let h = hovered, h.precipMM > 0 {
                    PointMark(x: .value("Hour", h.date), y: .value("Rain", rainY(h.precipMM)))
                        .foregroundStyle(Color(red: 0.61, green: 0.82, blue: 1))
                        .symbolSize(24)
                        .annotation(position: .top, spacing: 4,
                                    overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                            Text("\(rainRate(h.precipMM)) · \(h.date.formatted(.dateTime.hour()))")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Color(red: 0.61, green: 0.82, blue: 1))
                                .padding(.horizontal, 5).padding(.vertical, 2)
                                .background(Color(red: 0.08, green: 0.12, blue: 0.22).opacity(0.85), in: Capsule())
                        }
                }
            }
            .chartXScale(domain: dayStart.addingTimeInterval(-1800)...dayStart.addingTimeInterval(23.5 * 3600))
            .chartYScale(domain: yMin...yMax)
            .chartYAxis(.hidden)
            .chartXAxis {
                // 3 AM … 9 PM (midnight at the edges would be clipped).
                AxisMarks(values: (1...7).map { dayStart.addingTimeInterval(Double($0) * 3 * 3600) }) { _ in
                    AxisGridLine().foregroundStyle(.secondary.opacity(0.12))
                    AxisValueLabel(format: .dateTime.hour(), anchor: .top)
                }
            }
            // Wind arrows every 3 hours, placed under their hours on the time axis.
            .chartOverlay { proxy in
                GeometryReader { geo in
                    // Hovering the rain curve shows that hour's rain rate.
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        .onContinuousHover { phase in
                            guard hasRain, case .active(let pt) = phase, let plot = proxy.plotFrame else { rainHover = nil; return }
                            let origin = geo[plot].origin
                            guard let date: Date = proxy.value(atX: pt.x - origin.x),
                                  let yv: Double = proxy.value(atY: pt.y - origin.y),
                                  let h = d.hours.min(by: { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }),
                                  h.precipMM >= 0.05,
                                  yv <= rainY(h.precipMM) + (yMax - yMin) * 0.05 else { rainHover = nil; return }
                            if rainHover != h.date { rainHover = h.date }
                        }
                    if let plot = proxy.plotFrame {
                        let r = geo[plot]
                        ForEach(d.hours.filter { Calendar.current.component(.hour, from: $0.date) % 3 == 0 }) { h in
                            if let x = proxy.position(forX: h.date) {
                                windMark(h).position(x: r.minX + x, y: r.maxY + 40)
                            }
                        }
                    }
                }
            }
            .frame(height: 170)
            .padding(.bottom, 34)
            .overlay(alignment: .bottomTrailing) {
                Text(units.isMetric ? "km/h" : "mph").font(.system(size: 8)).foregroundStyle(.tertiary).offset(y: -2)
            }
            .help("Wind arrows point the way the wind blows; numbers are speed")
        }
    }

    @ChartContentBuilder
    private func extreme(_ h: DayDetail.Hour, color: Color, above: Bool) -> some ChartContent {
        PointMark(x: .value("Hour", h.date), y: .value("Temp", t(h.tempC)))
            .foregroundStyle(color)
            .symbolSize(22)
            .annotation(position: above ? .top : .bottom, spacing: 2,
                        overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                Text(units.temp(h.tempC))
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
            }
    }

    private func rainRate(_ mm: Double) -> String {
        units.isMetric ? String(format: "%.1f mm/hr", mm) : String(format: "%.2f in/hr", mm / 25.4)
    }

    private func windMark(_ h: DayDetail.Hour) -> some View {
        VStack(spacing: 1) {
            Image(systemName: "location.north.fill")
                .font(.system(size: 9))
                .rotationEffect(.degrees((h.windDir ?? 0) + 180))
                .foregroundStyle(.secondary)
            Text(h.windKmh.map { units.isMetric ? "\(Int($0.rounded()))" : "\(Int(($0 / 1.609344).rounded()))" } ?? "–")
                .font(.system(size: 9)).foregroundStyle(.secondary).monospacedDigit()
        }
    }

    // MARK: Stats

    private func stats(_ d: DayDetail) -> some View {
        let hum = d.hours.compactMap(\.humidity)
        let cloud = d.hours.compactMap(\.cloud)
        let uvMax = d.hours.compactMap(\.uv).max() ?? day.uvMax
        let maxPop = d.hours.map(\.pop).max() ?? day.precip
        let wet = d.hours.filter { $0.pop >= 40 }
        return Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            GridRow {
                cell("cloud.rain.fill", "Rain",
                     "\(max(maxPop, day.precip))% · \(rainAmount(d.precipSumMM ?? 0))",
                     wet.isEmpty ? "No likely rain hours"
                                 : "Likeliest \(wet.first!.date.formatted(.dateTime.hour()))–\(wet.last!.date.addingTimeInterval(3600).formatted(.dateTime.hour()))")
                cell("wind", "Wind",
                     d.windMaxKmh.map { "Up to \(units.speed($0))" } ?? "—",
                     [d.windDominant.map { "From \(Condition.compass($0))" }, d.gustMaxKmh.map { "gusts \(units.speed($0))" }]
                        .compactMap { $0 }.joined(separator: ", "))
            }
            GridRow {
                cell("sun.max.fill", "UV index",
                     uvMax.map { "\(Int($0.rounded())) · \(Condition.uvLevel($0.rounded()))" } ?? "—",
                     d.hours.filter { ($0.uv ?? 0) >= 3 }.first.map { first in
                         "3+ from \(first.date.formatted(.dateTime.hour()))"
                     } ?? "Low all day")
                cell("humidity.fill", "Humidity",
                     hum.isEmpty ? "—" : "\(Int(hum.min()!.rounded()))–\(Int(hum.max()!.rounded()))%",
                     cloud.isEmpty ? "" : "Cloud cover \(Int((cloud.reduce(0, +) / Double(cloud.count)).rounded()))% avg")
            }
            GridRow {
                cell("sunrise.fill", "Sun", "\(day.sunrise.formatted(date: .omitted, time: .shortened)) – \(day.sunset.formatted(date: .omitted, time: .shortened))",
                     d.daylightS.map { "\(hrs($0)) of daylight" } ?? "")
                cell("sun.haze.fill", "Sunshine", d.sunshineS.map { hrs($0) } ?? "—",
                     (d.sunshineS.flatMap { s in d.daylightS.map { "\(Int((s / max($0, 1) * 100).rounded()))% of daylight" } }) ?? "")
            }
        }
    }

    private func cell(_ icon: String, _ title: String, _ value: String, _ sub: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon).symbolRenderingMode(.multicolor).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text(value).font(.callout.weight(.medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                if !sub.isEmpty { Text(sub).font(.caption2).foregroundStyle(.secondary).lineLimit(2) }
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(maxWidth: .infinity, minHeight: 62, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
    }

    // MARK: NWS text

    @ViewBuilder private var forecastText: some View {
        if day.text != nil || day.nightText != nil {
            VStack(alignment: .leading, spacing: 8) {
                Text("FORECAST").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                if let text = day.text {
                    textBlock(day.nightText == nil ? nil : (isToday ? "Today" : "Day"), "sun.max.fill", text)
                }
                if let night = day.nightText {
                    textBlock(isToday ? "Tonight" : "Night", "moon.stars.fill", night)
                }
            }
        }
    }

    private func textBlock(_ title: String?, _ icon: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if let title {
                Label(title, systemImage: icon).font(.caption.weight(.semibold)).symbolRenderingMode(.multicolor)
            }
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func load() async {
        do {
            detail = try await DayDetailService.detail(for: day.date, at: location)
            failed = false
        } catch {
            if detail == nil { failed = true }
        }
    }
}
