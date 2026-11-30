import Charts
import SwiftUI

/// Hourly visibility reports for the pier from lajollaviz.com
/// (`{"yyyy-MM-dd HH": {"visibility_ft": Double?}}`, Pacific time).
enum VisibilityHistoryService {
    static let url = URL(string: "https://haraschax.github.io/underwaterviz/visibility.json")!

    struct Point: Identifiable, Equatable {
        let date: Date
        let feet: Double
        var segment = 0          // increments across overnight gaps, so the line breaks there
        var id: Date { date }
    }

    @MainActor private static var cache: (fetched: Date, points: [Point])?
    /// Last fetched points, so reopening the tab draws immediately.
    @MainActor static var cached: [Point] { cache?.points ?? [] }

    @MainActor
    static func points() async throws -> [Point] {
        if let c = cache, Date().timeIntervalSince(c.fetched) < 15 * 60 { return c.points }
        let (data, _) = try await URLSession.shared.data(from: url)
        struct Entry: Decodable { let visibility_ft: Double? }
        let raw = try JSONDecoder().decode([String: Entry].self, from: data)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "America/Los_Angeles")
        f.dateFormat = "yyyy-MM-dd HH"
        var pts = raw.compactMap { k, v -> Point? in
            // 0 ft shows up mostly at dusk, when the camera is too dark to judge; skip it.
            guard let ft = v.visibility_ft, ft > 0, let d = f.date(from: k) else { return nil }
            return Point(date: d, feet: ft)
        }
        .sorted { $0.date < $1.date }
        var seg = 0
        for i in pts.indices {
            if i > 0, pts[i].date.timeIntervalSince(pts[i - 1].date) > 12 * 3600 { seg += 1 }
            pts[i].segment = seg
        }
        cache = (Date(), pts)
        return pts
    }
}

enum VisibilityHistoryRange: String, CaseIterable, Identifiable {
    case day = "Day", week = "Week", month = "Month", quarter = "3 Months"
    var id: String { rawValue }
    var seconds: TimeInterval {
        switch self { case .day: 86_400; case .week: 7 * 86_400; case .month: 30 * 86_400; case .quarter: 91 * 86_400 }
    }
}

/// Chart of reported visibility under the Pier Cam estimate.
struct VisibilityHistoryView: View {
    var preview: SnapshotPreview? = nil
    @AppStorage("unitsMetric") private var unitsMetric = false
    @AppStorage("visibilityHistoryRange") private var range: VisibilityHistoryRange = .week
    @State private var all: [VisibilityHistoryService.Point] = VisibilityHistoryService.cached
    @State private var failed = false
    @State private var hover: Date?

    private var factor: Double { unitsMetric ? 0.3048 : 1 }
    private var unit: String { unitsMetric ? "m" : "ft" }
    private func v(_ ft: Double) -> Double { ft * factor }
    private func label(_ ft: Double) -> String {
        unitsMetric ? String(format: "%.1f m", ft * 0.3048) : "\(Int(ft.rounded())) ft"
    }
    private func color(_ ft: Double) -> Color {
        Color(nsColor: VisibilityEstimator.ratingColor(VisibilityEstimator.rating(ft * 0.3048)))
    }

    private var window: ClosedRange<Date> {
        let now = Date()
        return now.addingTimeInterval(-range.seconds)...now
    }

    var body: some View {
        let win = window
        let pts = all.filter { win.contains($0.date) }
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("VISIBILITY HISTORY").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Picker("Range", selection: $range) {
                    ForEach(VisibilityHistoryRange.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .fixedSize()
            }
            ZStack {
                if !pts.isEmpty {
                    chart(pts, win)
                } else if failed {
                    Label("History unavailable", systemImage: "exclamationmark.triangle")
                        .font(.callout).foregroundStyle(.secondary)
                } else if all.isEmpty {
                    ProgressView().controlSize(.small)
                } else {
                    Text("No reports in the last \(range.rawValue.lowercased())")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            .frame(height: 150)
            .frame(maxWidth: .infinity)
            HStack {
                if !pts.isEmpty {
                    let avg = pts.map(\.feet).reduce(0, +) / Double(pts.count)
                    Text("Avg \(label(avg)) · best \(label(pts.map(\.feet).max() ?? 0)) · \(pts.count) reports")
                        .monospacedDigit()
                }
                Spacer()
                Link("lajollaviz.com", destination: URL(string: "https://lajollaviz.com")!)
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .task { await load() }
        .task(id: range) { if preview != nil { SnapshotPreview.prefetch(pts) } }
        .onChange(of: hover) { _, h in
            guard let preview else { return }
            preview.show(h.flatMap { h in
                pts.min { abs($0.date.timeIntervalSince(h)) < abs($1.date.timeIntervalSince(h)) }
            })
        }
        .onDisappear { preview?.show(nil) }
    }

    private func chart(_ pts: [VisibilityHistoryService.Point], _ win: ClosedRange<Date>) -> some View {
        let top = max(35, (pts.map(\.feet).max() ?? 0) + 3)
        let selected = hover.flatMap { h in pts.min { abs($0.date.timeIntervalSince(h)) < abs($1.date.timeIntervalSince(h)) } }
        let line = Color(red: 0.25, green: 0.65, blue: 0.95)
        // Faint bands for the four ratings (Poor < 8, Fair < 16, Good < 30 ft).
        let bands: [(Double, Double, Double)] = [(0, 8, 2), (8, 16, 4), (16, 30, 7), (30, top, 12)]

        return Chart {
            ForEach(bands, id: \.0) { lo, hi, sample in
                RectangleMark(xStart: .value("Start", win.lowerBound), xEnd: .value("End", win.upperBound),
                              yStart: .value("Lo", v(lo)), yEnd: .value("Hi", v(hi)))
                    .foregroundStyle(color(sample).opacity(0.07))
            }
            ForEach(pts) { p in
                LineMark(x: .value("Time", p.date), y: .value("Visibility", v(p.feet)),
                         series: .value("Segment", p.segment))
                    .foregroundStyle(line.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round))
                PointMark(x: .value("Time", p.date), y: .value("Visibility", v(p.feet)))
                    .foregroundStyle(color(p.feet))
                    .symbolSize(range == .quarter ? 7 : range == .month ? 10 : range == .week ? 22 : 36)
            }
            if let s = selected {
                RuleMark(x: .value("Selected", s.date))
                    .foregroundStyle(Color.primary.opacity(0.35))
                    .annotation(position: .top, spacing: 2,
                                overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        VStack(spacing: 0) {
                            Text(label(s.feet)).font(.caption.weight(.semibold))
                            Text(s.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour()))
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        .monospacedDigit()
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                    }
            }
        }
        .chartXScale(domain: win)
        .chartYScale(domain: 0...v(top))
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
                    AxisValueLabel(format: .dateTime.weekday(.abbreviated))
                }
            case .month:
                AxisMarks(values: .stride(by: .day, count: 7)) { _ in
                    AxisGridLine().foregroundStyle(.secondary.opacity(0.15))
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                }
            case .quarter:
                AxisMarks(values: .stride(by: .month)) { _ in
                    AxisGridLine().foregroundStyle(.secondary.opacity(0.15))
                    AxisValueLabel(format: .dateTime.month(.abbreviated))
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: unitsMetric ? [0, 2.5, 5, 9] : [0, 8, 16, 30]) { val in
                AxisGridLine().foregroundStyle(.secondary.opacity(0.15))
                AxisValueLabel {
                    if let d = val.as(Double.self) {
                        Text(unitsMetric ? (d == d.rounded() ? "\(Int(d)) m" : String(format: "%.1f m", d)) : "\(Int(d)) ft")
                    }
                }
            }
        }
    }

    private func load() async {
        do {
            all = try await VisibilityHistoryService.points()
            failed = false
            if preview != nil { SnapshotPreview.prefetch(all.filter { window.contains($0.date) }) }
        } catch {
            if all.isEmpty { failed = true }
        }
    }
}
