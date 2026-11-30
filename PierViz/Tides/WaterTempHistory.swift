import Charts
import SwiftUI

/// One point on the water-temperature history chart. For the 1-year view each
/// point is a day, with that day's low and high.
struct WaterSample: Identifiable, Equatable {
    let date: Date
    let celsius: Double
    var low: Double? = nil
    var high: Double? = nil
    var segment = 0          // increments across gaps in the record, so lines break there
    var id: Date { date }
}

enum WaterHistoryRange: String, CaseIterable, Identifiable {
    case day = "24H", week = "7D", month = "30D", year = "1Y"
    var id: String { rawValue }
    var hours: Int {
        switch self { case .day: 24; case .week: 168; case .month: 720; case .year: 8784 }
    }
    /// Open-Meteo's marine API only keeps about three months.
    var modelAvailable: Bool { self != .year }
}

extension WaterTemperatureService {
    private static var historyCache: [String: (fetched: Date, samples: [WaterSample])] = [:]

    /// History for the same source as the current reading: the NOAA sensor's
    /// observations (6-minute for 24 h, hourly beyond), else the model's hourly values.
    @MainActor
    static func history(for w: WaterTemperature, range: WaterHistoryRange) async throws -> [WaterSample] {
        let key = "\(w.stationID ?? "model")-\(range.rawValue)"
        if let hit = historyCache[key], Date().timeIntervalSince(hit.fetched) < 15 * 60 { return hit.samples }
        var samples: [WaterSample]
        if let id = w.stationID { samples = try await noaaHistory(station: id, range: range) }
        else { samples = try await modelHistory(lat: w.latitude, lon: w.longitude, range: range) }
        // Break the line where the sensor was offline.
        let maxGap: TimeInterval = range == .day ? 3600 : range == .year ? 3 * 86400 : 6 * 3600
        var seg = 0
        for i in samples.indices {
            if i > 0, samples[i].date.timeIntervalSince(samples[i - 1].date) > maxGap { seg += 1 }
            samples[i].segment = seg
        }
        historyCache[key] = (Date(), samples)
        return samples
    }

    private static func noaaHistory(station: String, range: WaterHistoryRange) async throws -> [WaterSample] {
        var comps = URLComponents(string: TideService.dataURL)!
        var items = [
            URLQueryItem(name: "product", value: "water_temperature"),
            URLQueryItem(name: "station", value: station),
            URLQueryItem(name: "units", value: "metric"),
            URLQueryItem(name: "time_zone", value: "gmt"),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "application", value: "PierVis"),
        ]
        if range == .year {
            // `range` is capped below a year; ask for explicit dates instead.
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.timeZone = TimeZone(identifier: "GMT")
            f.dateFormat = "yyyyMMdd HH:mm"
            items += [URLQueryItem(name: "begin_date", value: f.string(from: Date().addingTimeInterval(-365 * 86400))),
                      URLQueryItem(name: "end_date", value: f.string(from: Date())),
                      URLQueryItem(name: "interval", value: "h")]
        } else {
            items.append(URLQueryItem(name: "range", value: String(range.hours)))
            if range != .day { items.append(URLQueryItem(name: "interval", value: "h")) }
        }
        comps.queryItems = items
        struct Response: Decodable {
            struct D: Decodable { let t: String; let v: String }
            let data: [D]?
        }
        let (data, _) = try await URLSession.shared.data(from: comps.url!)
        let rows = try JSONDecoder().decode(Response.self, from: data).data ?? []
        let samples = rows.compactMap { r -> WaterSample? in
            guard let c = Double(r.v), let d = gmt.date(from: r.t) else { return nil }
            return WaterSample(date: d, celsius: c)
        }
        return range == .year ? daily(samples) : samples
    }

    private static func modelHistory(lat: Double, lon: Double, range: WaterHistoryRange) async throws -> [WaterSample] {
        let days = max(1, Int((Double(range.hours) / 24).rounded(.up)))
        let url = URL(string: "https://marine-api.open-meteo.com/v1/marine?latitude=\(lat)&longitude=\(lon)&hourly=sea_surface_temperature&past_days=\(days)&forecast_days=1&timeformat=unixtime")!
        struct Response: Decodable {
            struct Hourly: Decodable { let time: [Double]; let sea_surface_temperature: [Double?] }
            let hourly: Hourly
        }
        let (data, _) = try await URLSession.shared.data(from: url)
        let h = try JSONDecoder().decode(Response.self, from: data).hourly
        let start = Date().addingTimeInterval(-Double(range.hours) * 3600), now = Date()
        return zip(h.time, h.sea_surface_temperature).compactMap { t, v in
            let d = Date(timeIntervalSince1970: t)
            guard let v, d >= start, d <= now else { return nil }
            return WaterSample(date: d, celsius: v)
        }
    }

    /// Hourly → one sample per local day (mean, with low and high).
    private static func daily(_ s: [WaterSample]) -> [WaterSample] {
        let cal = Calendar.current
        let groups = Dictionary(grouping: s) { cal.startOfDay(for: $0.date) }
        return groups.map { day, v in
            let c = v.map(\.celsius)
            return WaterSample(date: day.addingTimeInterval(12 * 3600), celsius: c.reduce(0, +) / Double(c.count),
                               low: c.min(), high: c.max())
        }
        .sorted { $0.date < $1.date }
    }
}

/// Popover opened from the water temperature on the Tides tab.
struct WaterTempHistoryView: View {
    let current: WaterTemperature
    let units: Units

    @AppStorage("waterHistoryRange") private var range: WaterHistoryRange = .week
    @State private var samples: [WaterSample] = []
    @State private var loading = false
    @State private var failed = false
    @State private var hover: Date?

    private func t(_ c: Double) -> Double { units.isMetric ? c : c * 9 / 5 + 32 }
    private var unit: String { units.isMetric ? "°C" : "°F" }
    private func fmt(_ c: Double, _ decimals: Int = 1) -> String { String(format: "%.\(decimals)f%@", t(c), unit) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            Picker("Range", selection: $range) {
                ForEach(WaterHistoryRange.allCases) { r in
                    Text(r.rawValue).tag(r)
                        .selectionDisabled(!current.observed && !r.modelAvailable)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: .infinity)

            ZStack {
                if !samples.isEmpty { chart }
                if loading && samples.isEmpty { ProgressView().controlSize(.small) }
                if failed && samples.isEmpty {
                    Label("History unavailable", systemImage: "exclamationmark.triangle")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            .frame(height: 190)

            if !samples.isEmpty { stats }

            Text(current.observed
                 ? "NOAA sensor at \(current.source)\(range == .day ? ", 6-minute readings" : range == .year ? ", daily mean with low–high band" : ", hourly readings")."
                 : "No NOAA sensor nearby: Open-Meteo modelled sea-surface temperature, hourly.")
                .font(.caption2).foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(width: 380)
        .task(id: range) { await load() }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("WATER TEMPERATURE").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                Text(fmt(current.celsius))
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(current.source).font(.caption.weight(.medium))
                Text(current.observed ? "Measured \(current.date.formatted(date: .omitted, time: .shortened))" : "Model estimate")
                    .font(.caption).foregroundStyle(.secondary)
                if let delta {
                    Text("\(delta >= 0 ? "▲" : "▼") \(String(format: "%.1f", abs(delta)))° in \(rangeName)")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(delta >= 0 ? Color.orange : Color.cyan)
                        .monospacedDigit()
                }
            }
        }
    }

    private var rangeName: String {
        switch range { case .day: "past 24 h"; case .week: "past 7 days"; case .month: "past 30 days"; case .year: "past year" }
    }

    /// Change from the first sample in the range to the current reading, in display units.
    private var delta: Double? {
        guard let first = samples.first, samples.count > 1 else { return nil }
        return t(current.celsius) - t(first.celsius)
    }

    private var chart: some View {
        let lows = samples.map { t($0.low ?? $0.celsius) }, highs = samples.map { t($0.high ?? $0.celsius) }
        let lo = lows.min() ?? 0, hi = highs.max() ?? 1
        let pad = max((hi - lo) * 0.15, units.isMetric ? 0.3 : 0.5)
        let yMin = lo - pad, yMax = hi + pad
        let selected = hover.flatMap { h in samples.min { abs($0.date.timeIntervalSince(h)) < abs($1.date.timeIntervalSince(h)) } }
        let line = Color(red: 0.95, green: 0.45, blue: 0.25)
        let fill = LinearGradient(colors: [Color(red: 0.98, green: 0.55, blue: 0.25).opacity(0.45),
                                           Color(red: 0.15, green: 0.55, blue: 0.95).opacity(0.10)],
                                  startPoint: .top, endPoint: .bottom)

        return Chart {
            ForEach(samples) { s in
                if let l = s.low, let h = s.high {
                    AreaMark(x: .value("Time", s.date), yStart: .value("Low", t(l)), yEnd: .value("High", t(h)),
                             series: .value("Segment", s.segment))
                        .foregroundStyle(line.opacity(0.22))
                        .interpolationMethod(.monotone)
                } else {
                    AreaMark(x: .value("Time", s.date), yStart: .value("Base", yMin), yEnd: .value("Temp", t(s.celsius)),
                             series: .value("Segment", s.segment))
                        .foregroundStyle(fill)
                        .interpolationMethod(.monotone)
                }
                LineMark(x: .value("Time", s.date), y: .value("Temp", t(s.celsius)),
                         series: .value("Segment", s.segment))
                    .foregroundStyle(line)
                    .lineStyle(StrokeStyle(lineWidth: 1.8, lineCap: .round))
                    .interpolationMethod(.monotone)
            }
            if let s = selected {
                RuleMark(x: .value("Selected", s.date))
                    .foregroundStyle(Color.primary.opacity(0.35))
                    .annotation(position: .top, spacing: 2,
                                overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        VStack(spacing: 0) {
                            Text(s.low != nil
                                 ? "\(fmt(s.celsius)) (\(fmt(s.low!, 0))–\(fmt(s.high!, 0)))"
                                 : fmt(s.celsius))
                                .font(.caption.weight(.semibold))
                            Text(range == .year || range == .month
                                 ? s.date.formatted(.dateTime.month(.abbreviated).day())
                                 : s.date.formatted(.dateTime.weekday(.abbreviated).hour().minute()))
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        .monospacedDigit()
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                    }
                PointMark(x: .value("Selected", s.date), y: .value("Temp", t(s.celsius)))
                    .symbolSize(40).foregroundStyle(line)
            }
        }
        .chartYScale(domain: yMin...yMax)
        .chartXSelection(value: $hover)
        .chartXAxis {
            switch range {
            case .day:
                AxisMarks(values: .stride(by: .hour, count: 6)) { _ in
                    AxisGridLine().foregroundStyle(.secondary.opacity(0.15))
                    AxisValueLabel(format: .dateTime.hour())
                }
            case .week:
                AxisMarks(values: .stride(by: .day)) { _ in
                    AxisGridLine().foregroundStyle(.secondary.opacity(0.15))
                    AxisValueLabel(format: .dateTime.weekday(.narrow))
                }
            case .month:
                AxisMarks(values: .stride(by: .day, count: 7)) { _ in
                    AxisGridLine().foregroundStyle(.secondary.opacity(0.15))
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                }
            case .year:
                AxisMarks(values: .stride(by: .month, count: 2)) { _ in
                    AxisGridLine().foregroundStyle(.secondary.opacity(0.15))
                    AxisValueLabel(format: .dateTime.month(.abbreviated))
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in
                AxisGridLine().foregroundStyle(.secondary.opacity(0.15))
                AxisValueLabel { if let d = v.as(Double.self) { Text("\(Int(d.rounded()))°") } }
            }
        }
        .opacity(loading ? 0.5 : 1)
    }

    private var stats: some View {
        let lo = samples.min { ($0.low ?? $0.celsius) < ($1.low ?? $1.celsius) }!
        let hi = samples.max { ($0.high ?? $0.celsius) < ($1.high ?? $1.celsius) }!
        let avg = samples.map(\.celsius).reduce(0, +) / Double(samples.count)
        let dateFmt: (Date) -> String = { d in
            range == .day ? d.formatted(date: .omitted, time: .shortened)
                          : d.formatted(.dateTime.month(.abbreviated).day())
        }
        return HStack(spacing: 8) {
            stat("Low", fmt(lo.low ?? lo.celsius), dateFmt(lo.date), .cyan)
            stat("Average", fmt(avg), rangeName, .secondary)
            stat("High", fmt(hi.high ?? hi.celsius), dateFmt(hi.date), .orange)
        }
    }

    private func stat(_ title: String, _ value: String, _ sub: String, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(color)
            Text(value).font(.callout.weight(.medium))
            Text(sub).font(.caption2).foregroundStyle(.secondary)
        }
        .monospacedDigit()
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
    }

    private func load() async {
        if !current.observed && !range.modelAvailable { range = .month; return }
        loading = true; failed = false
        defer { loading = false }
        do {
            let s = try await WaterTemperatureService.history(for: current, range: range)
            samples = s
            failed = s.isEmpty
        } catch {
            if !Task.isCancelled { failed = true; samples = [] }
        }
    }
}
