import Charts
import CoreLocation
import SwiftUI

/// Popover from the Weather tab's UV tile: hourly UV index as bars coloured by
/// the WHO scale, past days plus the forecast ahead.
struct UVHistoryView: View {
    let location: CLLocation
    let currentUV: Double?

    @AppStorage("uvHistoryRange") private var range: PressureRange = .threeDays
    @State private var points: [PressureHistoryService.UVPoint]
    @State private var failed = false
    @State private var hover: Date?

    init(location: CLLocation, currentUV: Double?) {
        self.location = location
        self.currentUV = currentUV
        _points = State(initialValue: PressureHistoryService.cachedUV(near: location))
    }

    static func color(_ uv: Double) -> Color {
        switch uv {
        case ..<3: return Color(red: 0.30, green: 0.78, blue: 0.35)
        case ..<6: return Color(red: 0.98, green: 0.82, blue: 0.20)
        case ..<8: return Color(red: 1.00, green: 0.55, blue: 0.15)
        case ..<11: return Color(red: 0.93, green: 0.25, blue: 0.25)
        default: return Color(red: 0.65, green: 0.35, blue: 0.95)
        }
    }

    private static func advice(_ uv: Double) -> String {
        switch uv {
        case ..<3: return "No protection needed for most people."
        case ..<6: return "Seek shade at midday; sunscreen and a hat."
        case ..<8: return "Protection needed: SPF 30+, hat, sunglasses."
        case ..<11: return "Extra protection: avoid midday sun; burns in ~15 min."
        default: return "Avoid the sun at midday; unprotected skin burns in minutes."
        }
    }

    var body: some View {
        let now = Date()
        let win = now.addingTimeInterval(-range.past)...now.addingTimeInterval(range.ahead)
        let pts = points.filter { win.contains($0.date) }
        let cal = Calendar.current
        let todayPts = points.filter { cal.isDateInToday($0.date) }
        let peak = todayPts.max { $0.uv < $1.uv }
        let current = currentUV ?? points.min { abs($0.date.timeIntervalSince(now)) < abs($1.date.timeIntervalSince(now)) }?.uv

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("UV INDEX").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(current.map { "\(Int($0.rounded()))" } ?? "—")
                            .font(.system(size: 28, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                        if let current {
                            Text(Condition.uvLevel(current.rounded()))
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(Self.color(current.rounded()))
                        }
                    }
                }
                Spacer()
                if let peak, peak.uv > 0 {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Today's peak").font(.caption).foregroundStyle(.secondary)
                        Text("\(Int(peak.uv.rounded())) at \(peak.date.formatted(.dateTime.hour()))")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(Self.color(peak.uv.rounded()))
                            .monospacedDigit()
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
                    Label("UV history unavailable", systemImage: "exclamationmark.triangle")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .frame(height: 160)

            if let peak, peak.uv > 0 {
                let high = todayPts.filter { $0.uv >= 3 }
                HStack(spacing: 6) {
                    Image(systemName: "sun.max.trianglebadge.exclamationmark")
                        .symbolRenderingMode(.multicolor)
                    if let first = high.first, let last = high.last {
                        Text("UV 3+ today \(first.date.formatted(.dateTime.hour()))–\(last.date.addingTimeInterval(3600).formatted(.dateTime.hour())). \(Self.advice(peak.uv.rounded()))")
                    } else {
                        Text(Self.advice(peak.uv.rounded()))
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 10) {
                ForEach([(1.0, "Low"), (4.0, "Moderate"), (7.0, "High"), (9.0, "Very high"), (11.0, "Extreme")], id: \.0) { uv, name in
                    HStack(spacing: 3) {
                        RoundedRectangle(cornerRadius: 2).fill(Self.color(uv)).frame(width: 8, height: 8)
                        Text(name)
                    }
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(width: 360)
        .task { await load() }
    }

    private func chart(_ pts: [PressureHistoryService.UVPoint], win: ClosedRange<Date>, now: Date) -> some View {
        let top = max(6, (pts.map(\.uv).max() ?? 0) + 1.5)
        let selected = hover.flatMap { h in pts.min { abs($0.date.timeIntervalSince(h)) < abs($1.date.timeIntervalSince(h)) } }
        let barWidth: MarkDimension = range == .day ? .ratio(0.7) : .ratio(0.85)

        return Chart {
            ForEach(pts) { p in
                BarMark(x: .value("Time", p.date, unit: .hour), y: .value("UV", p.uv), width: barWidth)
                    .foregroundStyle(Self.color(p.uv.rounded()).opacity(p.date > now ? 0.4 : 0.95))
                    .cornerRadius(1.5)
            }
            RuleMark(x: .value("Now", now))
                .foregroundStyle(Color.primary.opacity(0.45))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
            if let s = selected {
                RuleMark(x: .value("Selected", s.date))
                    .foregroundStyle(Color.primary.opacity(0.3))
                    .annotation(position: .top, spacing: 2, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        VStack(spacing: 0) {
                            Text("UV \(String(format: "%.1f", s.uv)) · \(Condition.uvLevel(s.uv.rounded()))")
                                .font(.caption.weight(.semibold))
                            Text(s.date.formatted(.dateTime.weekday(.abbreviated).hour()) + (s.date > now ? " · forecast" : ""))
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        .monospacedDigit()
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                    }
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
            AxisMarks(position: .leading, values: [0, 3, 6, 8, 11].filter { $0 <= top }) { v in
                AxisGridLine().foregroundStyle(.secondary.opacity(0.15))
                AxisValueLabel()
            }
        }
    }

    private func load() async {
        do {
            points = try await PressureHistoryService.uv(at: location)
            failed = false
        } catch {
            if points.isEmpty { failed = true }
        }
    }
}
