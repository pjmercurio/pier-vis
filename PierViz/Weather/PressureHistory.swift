import Charts
import CoreLocation
import SwiftUI

/// Hourly sea-level pressure, UV index, visibility and wind from Open-Meteo: the past week plus a
/// couple of days ahead. One request serves all four popovers.
enum PressureHistoryService {
    struct Point: Identifiable, Equatable {
        let date: Date
        let hPa: Double
        var id: Date { date }
    }
    struct UVPoint: Identifiable, Equatable {
        let date: Date
        let uv: Double
        var id: Date { date }
    }
    struct VisPoint: Identifiable, Equatable {
        let date: Date
        let meters: Double
        var id: Date { date }
    }

    struct WindPoint: Identifiable, Equatable {
        let date: Date
        let kmh: Double
        let gustKmh: Double?
        let dir: Double?
        var id: Date { date }
    }

    private struct Rows { var pressure: [Point]; var uv: [UVPoint]; var visibility: [VisPoint]; var wind: [WindPoint] }
    @MainActor private static var cache: (fetched: Date, loc: CLLocation, rows: Rows)?

    @MainActor private static func hit(_ loc: CLLocation, fresh: Bool) -> Rows? {
        guard let c = cache, c.loc.distance(from: loc) < 5000,
              !fresh || Date().timeIntervalSince(c.fetched) < 15 * 60 else { return nil }
        return c.rows
    }

    /// Last fetched points near `loc`, so reopening draws immediately.
    @MainActor static func cached(near loc: CLLocation) -> [Point] { hit(loc, fresh: false)?.pressure ?? [] }
    @MainActor static func cachedUV(near loc: CLLocation) -> [UVPoint] { hit(loc, fresh: false)?.uv ?? [] }
    @MainActor static func cachedVisibility(near loc: CLLocation) -> [VisPoint] { hit(loc, fresh: false)?.visibility ?? [] }
    @MainActor static func cachedWind(near loc: CLLocation) -> [WindPoint] { hit(loc, fresh: false)?.wind ?? [] }

    @MainActor static func points(at loc: CLLocation) async throws -> [Point] { try await rows(at: loc).pressure }
    @MainActor static func uv(at loc: CLLocation) async throws -> [UVPoint] { try await rows(at: loc).uv }
    @MainActor static func visibility(at loc: CLLocation) async throws -> [VisPoint] { try await rows(at: loc).visibility }
    @MainActor static func wind(at loc: CLLocation) async throws -> [WindPoint] { try await rows(at: loc).wind }

    @MainActor
    private static func rows(at loc: CLLocation) async throws -> Rows {
        if let r = hit(loc, fresh: true) { return r }
        var comps = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        comps.queryItems = [
            .init(name: "latitude", value: String(format: "%.4f", loc.coordinate.latitude)),
            .init(name: "longitude", value: String(format: "%.4f", loc.coordinate.longitude)),
            .init(name: "hourly", value: "pressure_msl,uv_index,visibility,wind_speed_10m,wind_gusts_10m,wind_direction_10m"),
            .init(name: "past_days", value: "7"),
            .init(name: "forecast_days", value: "2"),
            .init(name: "timeformat", value: "unixtime"),
        ]
        struct Response: Decodable {
            struct Hourly: Decodable { let time: [Double]; let pressure_msl: [Double?]; let uv_index: [Double?]; let visibility: [Double?]
                                     let wind_speed_10m: [Double?]; let wind_gusts_10m: [Double?]; let wind_direction_10m: [Double?] }
            let hourly: Hourly
        }
        let (data, _) = try await URLSession.shared.data(from: comps.url!)
        let h = try JSONDecoder().decode(Response.self, from: data).hourly
        let dates = h.time.map { Date(timeIntervalSince1970: $0) }
        let r = Rows(pressure: zip(dates, h.pressure_msl).compactMap { d, p in p.map { Point(date: d, hPa: $0) } },
                     uv: zip(dates, h.uv_index).compactMap { d, u in u.map { UVPoint(date: d, uv: max(0, $0)) } },
                     visibility: zip(dates, h.visibility).compactMap { d, v in v.map { VisPoint(date: d, meters: $0) } },
                     wind: dates.indices.compactMap { i in
                         h.wind_speed_10m[i].map { WindPoint(date: dates[i], kmh: $0, gustKmh: h.wind_gusts_10m[i], dir: h.wind_direction_10m[i]) }
                     })
        cache = (Date(), loc, r)
        return r
    }
}

enum PressureRange: String, CaseIterable, Identifiable {
    case day = "24H", threeDays = "3D", week = "7D"
    var id: String { rawValue }
    var past: TimeInterval {
        switch self { case .day: 86_400; case .threeDays: 3 * 86_400; case .week: 7 * 86_400 }
    }
    /// How far ahead the dashed forecast runs.
    var ahead: TimeInterval { self == .day ? 12 * 3600 : 24 * 3600 }
}

/// Popover from the Weather tab's pressure tile.
struct PressureHistoryView: View {
    let location: CLLocation
    let currentHPa: Double?
    let units: Units

    @AppStorage("pressureHistoryRange") private var range: PressureRange = .threeDays
    @State private var points: [PressureHistoryService.Point]
    @State private var failed = false
    @State private var hover: Date?

    private let line = Color(red: 0.55, green: 0.55, blue: 1.0)

    init(location: CLLocation, currentHPa: Double?, units: Units) {
        self.location = location
        self.currentHPa = currentHPa
        self.units = units
        _points = State(initialValue: PressureHistoryService.cached(near: location))
    }

    private func v(_ hPa: Double) -> Double { units.isMetric ? hPa : hPa * 0.0295300 }
    private func fmt(_ hPa: Double) -> String {
        units.isMetric ? "\(Int(hPa.rounded())) hPa" : String(format: "%.2f inHg", hPa * 0.0295300)
    }
    private func fmtDelta(_ d: Double) -> String {
        units.isMetric ? String(format: "%+.1f hPa", d) : String(format: "%+.2f inHg", d * 0.0295300)
    }

    var body: some View {
        let now = Date()
        let win = now.addingTimeInterval(-range.past)...now.addingTimeInterval(range.ahead)
        let pts = points.filter { win.contains($0.date) }
        let past = pts.filter { $0.date <= now }
        let current = currentHPa ?? past.last?.hPa

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("PRESSURE").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    Text(current.map(fmt) ?? "—")
                        .font(.system(size: 26, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
                Spacer()
                if let t = trend(now) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Label(t.word, systemImage: t.symbol)
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(t.color)
                        Text("\(fmtDelta(t.delta)) in 3 h").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
            }

            Picker("Range", selection: $range) {
                ForEach(PressureRange.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            ZStack {
                if pts.count > 1 {
                    chart(pts, win: win, now: now)
                } else if failed {
                    Label("Pressure history unavailable", systemImage: "exclamationmark.triangle")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .frame(height: 160)

            if let lo = past.min(by: { $0.hPa < $1.hPa }), let hi = past.max(by: { $0.hPa < $1.hPa }) {
                HStack(spacing: 8) {
                    stat("Low", fmt(lo.hPa), lo.date)
                    stat("High", fmt(hi.hPa), hi.date)
                    if let f = pts.last, f.date > now, let c = current {
                        stat("In \(Int((f.date.timeIntervalSince(now) / 3600).rounded())) h", fmt(f.hPa), nil,
                             sub: fmtDelta(f.hPa - c))
                    }
                }
            }

            Text("Falling pressure usually means clouds, wind or rain are on the way; rising pressure means settling, clearer weather. Dashed line: forecast. Open-Meteo, sea-level.")
                .font(.caption2).foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(width: 360)
        .task { await load() }
    }

    private func trend(_ now: Date) -> (word: String, symbol: String, color: Color, delta: Double)? {
        guard let a = nearest(now.addingTimeInterval(-3 * 3600)), let b = currentHPa ?? nearest(now)?.hPa else { return nil }
        let d = b - a.hPa
        if d > 0.8 { return ("Rising", "arrow.up.right", .teal, d) }
        if d < -0.8 { return ("Falling", "arrow.down.right", .orange, d) }
        return ("Steady", "arrow.right", .secondary, d)
    }

    private func nearest(_ d: Date) -> PressureHistoryService.Point? {
        points.min { abs($0.date.timeIntervalSince(d)) < abs($1.date.timeIntervalSince(d)) }
    }

    private func chart(_ pts: [PressureHistoryService.Point], win: ClosedRange<Date>, now: Date) -> some View {
        let vals = pts.map { v($0.hPa) }
        let lo = vals.min()!, hi = vals.max()!
        let minSpan = units.isMetric ? 6.0 : 0.18
        let mid = (lo + hi) / 2, half = max(hi - lo, minSpan) / 2 * 1.2
        let yMin = mid - half, yMax = mid + half
        let selected = hover.flatMap { h in pts.min { abs($0.date.timeIntervalSince(h)) < abs($1.date.timeIntervalSince(h)) } }
        let fill = LinearGradient(colors: [line.opacity(0.35), line.opacity(0.02)], startPoint: .top, endPoint: .bottom)

        return Chart {
            ForEach(pts) { p in
                if p.date <= now {
                    AreaMark(x: .value("Time", p.date), yStart: .value("Base", yMin), yEnd: .value("Pressure", v(p.hPa)))
                        .foregroundStyle(fill)
                        .interpolationMethod(.monotone)
                }
            }
            ForEach(pts) { p in
                LineMark(x: .value("Time", p.date), y: .value("Pressure", v(p.hPa)),
                         series: .value("Part", p.date <= now ? "past" : "forecast"))
                    .foregroundStyle(line.opacity(p.date <= now ? 1 : 0.7))
                    .lineStyle(p.date <= now ? StrokeStyle(lineWidth: 2, lineCap: .round)
                                             : StrokeStyle(lineWidth: 1.8, lineCap: .round, dash: [3, 3]))
                    .interpolationMethod(.monotone)
            }
            // Join the solid and dashed parts at "now".
            if let a = pts.last(where: { $0.date <= now }), let b = pts.first(where: { $0.date > now }) {
                ForEach([a, b]) { p in
                    LineMark(x: .value("Time", p.date), y: .value("Pressure", v(p.hPa)), series: .value("Part", "join"))
                        .foregroundStyle(line.opacity(0.7))
                        .lineStyle(StrokeStyle(lineWidth: 1.8, dash: [3, 3]))
                }
            }
            RuleMark(x: .value("Now", now))
                .foregroundStyle(Color.primary.opacity(0.4))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
            if let s = selected {
                RuleMark(x: .value("Selected", s.date))
                    .foregroundStyle(Color.primary.opacity(0.35))
                    .annotation(position: .top, spacing: 2, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        VStack(spacing: 0) {
                            Text(fmt(s.hPa)).font(.caption.weight(.semibold))
                            Text(s.date.formatted(.dateTime.weekday(.abbreviated).hour()) + (s.date > now ? " · forecast" : ""))
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        .monospacedDigit()
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                    }
                PointMark(x: .value("Selected", s.date), y: .value("Pressure", v(s.hPa)))
                    .symbolSize(36).foregroundStyle(line)
            }
        }
        .chartXScale(domain: win)
        .chartYScale(domain: yMin...yMax)
        .chartXSelection(value: $hover)
        .chartXAxis {
            if range == .day {
                AxisMarks(values: .stride(by: .hour, count: 6)) { _ in
                    AxisGridLine().foregroundStyle(.secondary.opacity(0.15))
                    AxisValueLabel(format: .dateTime.hour())
                }
            } else {
                AxisMarks(values: .stride(by: .day)) { _ in
                    AxisGridLine().foregroundStyle(.secondary.opacity(0.15))
                    AxisValueLabel(format: .dateTime.weekday(.abbreviated))
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { val in
                AxisGridLine().foregroundStyle(.secondary.opacity(0.15))
                AxisValueLabel {
                    if let d = val.as(Double.self) {
                        Text(units.isMetric ? "\(Int(d.rounded()))" : String(format: "%.2f", d))
                    }
                }
            }
        }
    }

    private func stat(_ title: String, _ value: String, _ date: Date?, sub: String? = nil) -> some View {
        VStack(spacing: 2) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(value).font(.callout.weight(.medium))
            Text(sub ?? date.map { $0.formatted(.dateTime.weekday(.abbreviated).hour()) } ?? "")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .monospacedDigit()
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
    }

    private func load() async {
        do {
            points = try await PressureHistoryService.points(at: location)
            failed = false
        } catch {
            if points.isEmpty { failed = true }
        }
    }
}
