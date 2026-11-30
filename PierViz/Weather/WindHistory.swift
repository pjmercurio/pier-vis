import Charts
import CoreLocation
import SwiftUI

/// Popover from the Weather tab's wind tile: a compass for right now, then hourly
/// wind speed with a gust band and direction arrows, past days plus the forecast.
struct WindHistoryView: View {
    let location: CLLocation
    let current: WeatherCurrent
    let units: Units

    @AppStorage("windHistoryRange") private var range: PressureRange = .threeDays
    @State private var points: [PressureHistoryService.WindPoint]
    @State private var failed = false
    @State private var hover: Date?

    init(location: CLLocation, current: WeatherCurrent, units: Units) {
        self.location = location
        self.current = current
        self.units = units
        _points = State(initialValue: PressureHistoryService.cachedWind(near: location))
    }

    private let line = Color(red: 0.45, green: 0.85, blue: 0.75)

    private func v(_ kmh: Double) -> Double { units.isMetric ? kmh : kmh / 1.609344 }
    private var unit: String { units.isMetric ? "km/h" : "mph" }

    /// Beaufort description for a speed in km/h.
    static func beaufort(_ kmh: Double) -> String {
        switch kmh {
        case ..<2: return "Calm"
        case ..<6: return "Light air"
        case ..<12: return "Light breeze"
        case ..<20: return "Gentle breeze"
        case ..<29: return "Moderate breeze"
        case ..<39: return "Fresh breeze"
        case ..<50: return "Strong breeze"
        case ..<62: return "Near gale"
        case ..<75: return "Gale"
        case ..<89: return "Strong gale"
        default: return "Storm"
        }
    }

    var body: some View {
        let now = Date()
        let win = now.addingTimeInterval(-range.past)...now.addingTimeInterval(range.ahead)
        let pts = points.filter { win.contains($0.date) }
        let past = pts.filter { $0.date <= now }

        VStack(alignment: .leading, spacing: 12) {
            header
            Picker("Range", selection: $range) {
                ForEach(PressureRange.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            ZStack {
                if pts.count > 1 {
                    chart(pts, win: win, now: now)
                } else if failed {
                    Label("Wind history unavailable", systemImage: "exclamationmark.triangle")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .frame(height: 180)

            if !past.isEmpty {
                let avg = past.map(\.kmh).reduce(0, +) / Double(past.count)
                let gust = past.max { ($0.gustKmh ?? $0.kmh) < ($1.gustKmh ?? $1.kmh) }!
                HStack(spacing: 8) {
                    stat("Average", units.speed(avg), Self.beaufort(avg))
                    stat("Strongest gust", units.speed(gust.gustKmh ?? gust.kmh),
                         gust.date.formatted(.dateTime.weekday(.abbreviated).hour()))
                    stat("Mostly from", prevailing(past).map(Condition.compass) ?? "—", "past \(range.rawValue)")
                }
            }

            Text("Line: sustained wind; shaded band up to gusts. Arrows point the way the wind blows. Dashed: forecast. Open-Meteo, 10 m above ground.")
                .font(.caption2).foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(width: 380)
        .task { await load() }
    }

    // MARK: Header with compass

    private var header: some View {
        HStack(spacing: 16) {
            Compass(fromDegrees: current.windDir, tint: line)
                .frame(width: 76, height: 76)
            VStack(alignment: .leading, spacing: 3) {
                Text("WIND").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                Text(current.windKmh.map(units.speed) ?? "—")
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text([current.windKmh.map(Self.beaufort),
                      current.windDir.map { "from the \(Self.longCompass($0))" }].compactMap { $0 }.joined(separator: " "))
                    .font(.callout).foregroundStyle(.secondary)
                if let g = current.gustKmh {
                    Text("Gusts \(units.speed(g))").font(.callout.weight(.medium)).monospacedDigit()
                }
            }
            Spacer(minLength: 0)
        }
    }

    static func longCompass(_ deg: Double) -> String {
        let names = ["north", "north-northeast", "northeast", "east-northeast", "east", "east-southeast", "southeast",
                     "south-southeast", "south", "south-southwest", "southwest", "west-southwest", "west",
                     "west-northwest", "northwest", "north-northwest"]
        return names[Int((deg / 22.5).rounded()) % 16]
    }

    /// Vector-mean direction the wind came from, weighted by speed.
    private func prevailing(_ p: [PressureHistoryService.WindPoint]) -> Double? {
        var x = 0.0, y = 0.0
        for w in p { if let d = w.dir { x += sin(d * .pi / 180) * w.kmh; y += cos(d * .pi / 180) * w.kmh } }
        guard x != 0 || y != 0 else { return nil }
        let d = atan2(x, y) * 180 / .pi
        return d < 0 ? d + 360 : d
    }

    // MARK: Chart

    private func chart(_ pts: [PressureHistoryService.WindPoint], win: ClosedRange<Date>, now: Date) -> some View {
        let top = max(units.isMetric ? 20 : 12, (pts.map { v($0.gustKmh ?? $0.kmh) }.max() ?? 0) * 1.3)
        let selected = hover.flatMap { h in pts.min { abs($0.date.timeIntervalSince(h)) < abs($1.date.timeIntervalSince(h)) } }
        let arrowEvery = range == .day ? 3 : range == .threeDays ? 6 : 12
        let arrows = pts.filter { Calendar.current.component(.hour, from: $0.date) % arrowEvery == 0 }

        return Chart {
            ForEach(pts) { p in
                AreaMark(x: .value("Time", p.date), yStart: .value("Speed", v(p.kmh)),
                         yEnd: .value("Gust", v(max(p.gustKmh ?? p.kmh, p.kmh))))
                    .foregroundStyle(line.opacity(p.date <= now ? 0.22 : 0.12))
                    .interpolationMethod(.monotone)
            }
            ForEach(pts) { p in
                LineMark(x: .value("Time", p.date), y: .value("Speed", v(p.kmh)),
                         series: .value("Part", p.date <= now ? "past" : "forecast"))
                    .foregroundStyle(line.opacity(p.date <= now ? 1 : 0.75))
                    .lineStyle(p.date <= now ? StrokeStyle(lineWidth: 2, lineCap: .round)
                                             : StrokeStyle(lineWidth: 1.8, lineCap: .round, dash: [3, 3]))
                    .interpolationMethod(.monotone)
            }
            RuleMark(x: .value("Now", now))
                .foregroundStyle(Color.primary.opacity(0.4))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
            if let s = selected {
                RuleMark(x: .value("Selected", s.date))
                    .foregroundStyle(Color.primary.opacity(0.3))
                    .annotation(position: .top, spacing: 2, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        VStack(spacing: 0) {
                            Text("\(units.speed(s.kmh))\(s.dir.map { " " + Condition.compass($0) } ?? "")")
                                .font(.caption.weight(.semibold))
                            if let g = s.gustKmh { Text("gusts \(units.speed(g))").font(.caption2) }
                            Text(s.date.formatted(.dateTime.weekday(.abbreviated).hour()) + (s.date > now ? " · forecast" : ""))
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        .monospacedDigit()
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                    }
                PointMark(x: .value("Selected", s.date), y: .value("Speed", v(s.kmh)))
                    .symbolSize(36).foregroundStyle(line)
            }
        }
        .chartXScale(domain: win)
        .chartYScale(domain: 0...top)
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
                AxisValueLabel { if let d = val.as(Double.self) { Text("\(Int(d))") } }
            }
        }
        // Direction arrows along the top of the plot.
        .chartOverlay { proxy in
            GeometryReader { geo in
                if let plot = proxy.plotFrame {
                    let r = geo[plot]
                    ForEach(arrows) { p in
                        if let x = proxy.position(forX: p.date), let d = p.dir {
                            Image(systemName: "location.north.fill")
                                .font(.system(size: 8))
                                .rotationEffect(.degrees(d + 180))
                                .foregroundStyle(.secondary.opacity(p.date <= now ? 0.9 : 0.5))
                                .position(x: r.minX + x, y: r.minY + 7)
                                .allowsHitTesting(false)
                        }
                    }
                }
            }
        }
        .overlay(alignment: .topLeading) {
            Text(unit).font(.system(size: 8)).foregroundStyle(.tertiary).offset(y: -12)
        }
    }

    private func stat(_ title: String, _ value: String, _ sub: String) -> some View {
        VStack(spacing: 2) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(value).font(.callout.weight(.medium))
            Text(sub).font(.caption2).foregroundStyle(.secondary)
        }
        .monospacedDigit()
        .lineLimit(1)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
    }

    private func load() async {
        do {
            points = try await PressureHistoryService.wind(at: location)
            failed = false
        } catch {
            if points.isEmpty { failed = true }
        }
    }
}

/// A small compass dial with an arrow showing where the wind is blowing to.
private struct Compass: View {
    let fromDegrees: Double?
    let tint: Color

    var body: some View {
        ZStack {
            Circle().fill(Color.primary.opacity(0.05))
            Circle().strokeBorder(Color.primary.opacity(0.18), lineWidth: 1)
            ForEach(0..<36) { i in
                Rectangle()
                    .fill(Color.primary.opacity(i % 9 == 0 ? 0.5 : 0.2))
                    .frame(width: 1, height: i % 9 == 0 ? 6 : 3)
                    .offset(y: -34)
                    .rotationEffect(.degrees(Double(i) * 10))
            }
            ForEach(Array(["N", "E", "S", "W"].enumerated()), id: \.offset) { i, l in
                Text(l).font(.system(size: 8, weight: .semibold)).foregroundStyle(.secondary)
                    .offset(x: [0, 24, 0, -24][i], y: [-24, 0, 24, 0][i])
            }
            if let d = fromDegrees {
                // Points downwind: the wind comes from `d`.
                Image(systemName: "arrow.down")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(tint)
                    .rotationEffect(.degrees(d))
            } else {
                Text("Calm").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}
