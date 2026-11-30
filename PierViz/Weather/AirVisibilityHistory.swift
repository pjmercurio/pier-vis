import Charts
import CoreLocation
import SwiftUI

/// Popover from the Weather tab's visibility tile: how far you can see through
/// the air, hourly, with fog and haze bands. Values above 20 mi / 30 km are
/// drawn at the top (the model's long-range numbers aren't meaningful).
struct AirVisibilityHistoryView: View {
    let location: CLLocation
    let currentMeters: Double?
    let units: Units

    @AppStorage("airVisibilityRange") private var range: PressureRange = .threeDays
    @State private var points: [PressureHistoryService.VisPoint]
    @State private var failed = false
    @State private var hover: Date?

    init(location: CLLocation, currentMeters: Double?, units: Units) {
        self.location = location
        self.currentMeters = currentMeters
        self.units = units
        _points = State(initialValue: PressureHistoryService.cachedVisibility(near: location))
    }

    private var perUnit: Double { units.isMetric ? 1000 : 1609.344 }
    private var unit: String { units.isMetric ? "km" : "mi" }
    private var cap: Double { units.isMetric ? 30 : 20 }
    private func v(_ m: Double) -> Double { min(m / perUnit, cap) }
    private func fmt(_ m: Double) -> String {
        let x = m / perUnit
        if x >= cap { return "\(Int(cap))+ \(unit)" }
        return x < 10 ? String(format: "%.1f %@", x, unit) : "\(Int(x.rounded())) \(unit)"
    }

    /// Plain-language reading (fog under 1 km, mist/haze to 5 km, …).
    private static func describe(_ m: Double) -> (String, Color) {
        switch m {
        case ..<1000: return ("Fog", Color(white: 0.75))
        case ..<5000: return ("Mist / haze", Color(red: 0.75, green: 0.75, blue: 0.55))
        case ..<10000: return ("Moderate", Color(red: 0.55, green: 0.8, blue: 0.95))
        default: return ("Clear", Color(red: 0.35, green: 0.8, blue: 1.0))
        }
    }

    var body: some View {
        let now = Date()
        let win = now.addingTimeInterval(-range.past)...now.addingTimeInterval(range.ahead)
        let pts = points.filter { win.contains($0.date) }
        let past = pts.filter { $0.date <= now }
        let current = currentMeters ?? past.last?.meters
        let foggy = past.filter { $0.meters < 1000 }

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("VISIBILITY").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(current.map(fmt) ?? "—")
                            .font(.system(size: 26, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                        if let current {
                            let d = Self.describe(current)
                            Text(d.0).font(.callout.weight(.semibold)).foregroundStyle(d.1)
                        }
                    }
                }
                Spacer()
                if let next = pts.first(where: { $0.date > now && $0.meters < 1000 }) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Fog possible").font(.caption).foregroundStyle(.secondary)
                        Text(next.date.formatted(.dateTime.weekday(.abbreviated).hour()))
                            .font(.callout.weight(.semibold))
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
                    Label("Visibility history unavailable", systemImage: "exclamationmark.triangle")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .frame(height: 160)

            if !past.isEmpty {
                let avg = past.map { v($0.meters) }.reduce(0, +) / Double(past.count)
                let lo = past.min { $0.meters < $1.meters }!
                HStack(spacing: 8) {
                    stat("Lowest", fmt(lo.meters), lo.date.formatted(.dateTime.weekday(.abbreviated).hour()))
                    stat("Average", units.isMetric ? "\(Int(avg.rounded())) km" : "\(Int(avg.rounded())) mi", "past \(range.rawValue)")
                    stat("Fog", foggy.isEmpty ? "None" : "\(foggy.count) h", "under 1 km")
                }
            }

            Text("How far you can see through the air. Shaded: fog (under 1 km / 0.6 mi) and mist or haze (under 5 km). Dashed line: forecast. Open-Meteo model; the tile shows the nearest station's reading when available.")
                .font(.caption2).foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(width: 360)
        .task { await load() }
    }

    private func chart(_ pts: [PressureHistoryService.VisPoint], win: ClosedRange<Date>, now: Date) -> some View {
        let fogTop = 1000 / perUnit, hazeTop = 5000 / perUnit
        let selected = hover.flatMap { h in pts.min { abs($0.date.timeIntervalSince(h)) < abs($1.date.timeIntervalSince(h)) } }
        let line = Color(red: 0.4, green: 0.8, blue: 1.0)
        let fill = LinearGradient(colors: [line.opacity(0.35), line.opacity(0.03)], startPoint: .top, endPoint: .bottom)

        return Chart {
            RectangleMark(xStart: .value("S", win.lowerBound), xEnd: .value("E", win.upperBound),
                          yStart: .value("Lo", 0), yEnd: .value("Hi", fogTop))
                .foregroundStyle(Color.gray.opacity(0.22))
            RectangleMark(xStart: .value("S", win.lowerBound), xEnd: .value("E", win.upperBound),
                          yStart: .value("Lo", fogTop), yEnd: .value("Hi", hazeTop))
                .foregroundStyle(Color.gray.opacity(0.09))
            ForEach(pts) { p in
                if p.date <= now {
                    AreaMark(x: .value("Time", p.date), yStart: .value("Base", 0), yEnd: .value("Vis", v(p.meters)))
                        .foregroundStyle(fill)
                        .interpolationMethod(.monotone)
                }
                LineMark(x: .value("Time", p.date), y: .value("Vis", v(p.meters)),
                         series: .value("Part", p.date <= now ? "past" : "forecast"))
                    .foregroundStyle(line.opacity(p.date <= now ? 1 : 0.7))
                    .lineStyle(p.date <= now ? StrokeStyle(lineWidth: 1.8, lineCap: .round)
                                             : StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [3, 3]))
                    .interpolationMethod(.monotone)
            }
            RuleMark(x: .value("Now", now))
                .foregroundStyle(Color.primary.opacity(0.4))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
            if let s = selected {
                RuleMark(x: .value("Selected", s.date))
                    .foregroundStyle(Color.primary.opacity(0.3))
                    .annotation(position: .top, spacing: 2, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        VStack(spacing: 0) {
                            Text("\(fmt(s.meters)) · \(Self.describe(s.meters).0)").font(.caption.weight(.semibold))
                            Text(s.date.formatted(.dateTime.weekday(.abbreviated).hour()) + (s.date > now ? " · forecast" : ""))
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        .monospacedDigit()
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                    }
                PointMark(x: .value("Selected", s.date), y: .value("Vis", v(s.meters)))
                    .symbolSize(36).foregroundStyle(line)
            }
        }
        .chartXScale(domain: win)
        .chartYScale(domain: 0...cap * 1.05)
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
            AxisMarks(position: .leading, values: units.isMetric ? [0, 10, 20, 30] : [0, 5, 10, 15, 20]) { val in
                AxisGridLine().foregroundStyle(.secondary.opacity(0.15))
                AxisValueLabel {
                    if let d = val.as(Double.self) { Text(d >= cap ? "\(Int(d))+" : "\(Int(d))") }
                }
            }
        }
    }

    private func stat(_ title: String, _ value: String, _ sub: String) -> some View {
        VStack(spacing: 2) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(value).font(.callout.weight(.medium))
            Text(sub).font(.caption2).foregroundStyle(.secondary)
        }
        .monospacedDigit()
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
    }

    private func load() async {
        do {
            points = try await PressureHistoryService.visibility(at: location)
            failed = false
        } catch {
            if points.isEmpty { failed = true }
        }
    }
}
