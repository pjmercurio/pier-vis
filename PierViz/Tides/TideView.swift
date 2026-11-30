import Charts
import SwiftUI

struct TideView: View {
    @EnvironmentObject var store: TideStore
    @AppStorage("unitsMetric") private var unitsMetric = false
    @State private var showMoonInfo = false
    @State private var showWaterHistory = false

    private var units: Units { unitsMetric ? .meters : .feet }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch store.phase {
            case .failed(let msg) where store.curve.isEmpty:
                message(icon: "exclamationmark.triangle", text: msg)
            case _ where store.curve.isEmpty:
                message(icon: nil, text: "Finding your nearest tide station…")
            default:
                header
                chart
                upcoming
                stationLine
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
    }

    private func message(icon: String?, text: String) -> some View {
        VStack(spacing: 10) {
            if let icon { Image(systemName: icon).font(.title2).foregroundStyle(.secondary) }
            else { ProgressView().controlSize(.small) }
            Text(text).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: 300)
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("NOW").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                if let h = store.currentHeight {
                    Text(units.format(h))
                        .font(.system(size: 34, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
            }
            Spacer()
            if let next = store.nextExtreme {
                VStack(alignment: .trailing, spacing: 2) {
                    Text("NEXT \(next.isHigh ? "HIGH" : "LOW")")
                        .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    Text(units.format(next.height))
                        .font(.system(size: 22, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Text("\(next.date.formatted(date: .omitted, time: .shortened)) · in \(countdown(to: next.date))")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(minHeight: 96, alignment: .center)   // room for the moon; sides centred on it
        .overlay(alignment: .top) { moon }
    }

    private var moon: some View {
        let phase = MoonPhase(date: store.now)
        let next = phase.nextMajor
        return VStack(spacing: 5) {
            MoonView(phase: phase, southern: (store.station?.lat ?? 1) < 0)
                .frame(width: 54, height: 54)
            VStack(spacing: 0) {
                Text(phase.name).font(.caption.weight(.semibold))
                Text("\(Int((phase.illumination * 100).rounded()))% lit")
                    .font(.caption2).foregroundStyle(.secondary).monospacedDigit()
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { showMoonInfo.toggle() }
        .pointingHandOnHover()
        .help("\(next.name) \(next.date.formatted(.dateTime.weekday(.wide).month().day())) · click for how the Moon drives the tides")
        .anchoredPopover(isPresented: $showMoonInfo) {
            MoonInfoView(phase: phase, southern: (store.station?.lat ?? 1) < 0)
        }
    }

    private func countdown(to date: Date) -> String {
        let mins = max(0, Int(date.timeIntervalSince(store.now) / 60))
        return mins >= 60 ? "\(mins / 60)h \(mins % 60)m" : "\(mins)m"
    }

    // MARK: Chart

    private var window: ClosedRange<Date> {
        store.now.addingTimeInterval(-6 * 3600)...store.now.addingTimeInterval(30 * 3600)
    }

    private var chart: some View {
        let win = window
        let pts = store.curve.filter { win.contains($0.date) }
        let exts = store.extremes.filter { win.contains($0.date) }
        let heights = pts.map { units.convert($0.height) }
        let lo = heights.min() ?? 0, hi = heights.max() ?? 1
        let pad = (hi - lo) * 0.28
        // Axis ticks every 2 ft (0.5 m). If any tide dips below zero, extend the axis
        // so the first negative tick (-2 ft / -0.5 m) is shown.
        let step = units == .feet ? 2.0 : 0.5
        var yMin = lo - pad * 0.9
        if lo < 0 { yMin = min(yMin, -step - step * 0.15) }
        let yMax = hi + pad
        let ticks = Array(stride(from: (yMin / step).rounded(.up) * step, through: yMax, by: step))
        let midnights = midnightsIn(win)
        let water = LinearGradient(colors: [Color(red: 0.16, green: 0.62, blue: 0.95).opacity(0.75),
                                            Color(red: 0.05, green: 0.25, blue: 0.55).opacity(0.15)],
                                   startPoint: .top, endPoint: .bottom)

        return Chart {
            ForEach(midnights, id: \.self) { m in
                RuleMark(x: .value("Day", m))
                    .foregroundStyle(.secondary.opacity(0.35))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                    .annotation(position: .top, alignment: .leading, spacing: 0) {
                        Text(m.formatted(.dateTime.weekday(.abbreviated)))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.leading, 3)
                    }
            }

            ForEach(pts) { p in
                AreaMark(x: .value("Time", p.date),
                         yStart: .value("Base", yMin),
                         yEnd: .value("Height", units.convert(p.height)))
                    .foregroundStyle(water)
                    .interpolationMethod(.catmullRom)
                LineMark(x: .value("Time", p.date), y: .value("Height", units.convert(p.height)))
                    .foregroundStyle(Color(red: 0.12, green: 0.55, blue: 0.92))
                    .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round))
                    .interpolationMethod(.catmullRom)
            }

            // Faint datum line at 0 (MLLW), drawn over the water.
            if yMin < 0 && yMax > 0 {
                RuleMark(y: .value("Zero", 0))
                    .foregroundStyle(Color.primary.opacity(0.14))
                    .lineStyle(StrokeStyle(lineWidth: 0.75))
            }

            ForEach(exts) { e in
                PointMark(x: .value("Time", e.date), y: .value("Height", units.convert(e.height)))
                    .symbolSize(28)
                    .foregroundStyle(e.isHigh ? Color.teal : Color.orange)
                    .annotation(position: e.isHigh ? .top : .bottom, spacing: 3,
                                overflowResolution: .init(x: .fit(to: .plot), y: .disabled)) {
                        VStack(spacing: 0) {
                            Text(units.format(e.height)).font(.caption2.weight(.semibold))
                            Text(e.date.formatted(date: .omitted, time: .shortened))
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        .monospacedDigit()
                    }
            }

            if let h = store.currentHeight {
                RuleMark(x: .value("Now", store.now))
                    .foregroundStyle(Color.primary.opacity(0.5))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                PointMark(x: .value("Now", store.now), y: .value("Height", units.convert(h)))
                    .symbol {
                        Circle()
                            .fill(.white)
                            .frame(width: 10, height: 10)
                            .overlay(Circle().stroke(Color(red: 0.12, green: 0.55, blue: 0.92), lineWidth: 3))
                            .shadow(radius: 2)
                    }
            }
        }
        .chartXScale(domain: win)
        .chartYScale(domain: yMin...yMax)
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour, count: 6)) { _ in
                AxisGridLine().foregroundStyle(.secondary.opacity(0.15))
                AxisValueLabel(format: .dateTime.hour())
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: ticks) { v in
                AxisGridLine().foregroundStyle(.secondary.opacity(0.15))
                AxisValueLabel {
                    if let d = v.as(Double.self) {
                        Text(d == d.rounded() ? "\(Int(d)) \(units.suffix)" : String(format: "%.1f %@", d, units.suffix))
                    }
                }
            }
        }
        .frame(height: 210)
        .padding(.top, 6)
    }

    private func midnightsIn(_ r: ClosedRange<Date>) -> [Date] {
        let cal = Calendar.current
        var d = cal.startOfDay(for: r.lowerBound)
        var out: [Date] = []
        while d <= r.upperBound {
            if d > r.lowerBound { out.append(d) }
            d = cal.date(byAdding: .day, value: 1, to: d)!
        }
        return out
    }

    // MARK: Upcoming list

    private var upcoming: some View {
        HStack(spacing: 8) {
            ForEach(store.upcomingExtremes(4)) { e in
                VStack(spacing: 3) {
                    HStack(spacing: 3) {
                        Image(systemName: e.isHigh ? "arrow.up" : "arrow.down")
                        Text(e.isHigh ? "High" : "Low")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(e.isHigh ? Color.teal : Color.orange)
                    Text(e.date.formatted(date: .omitted, time: .shortened))
                        .font(.callout.weight(.medium))
                    Text(dayLabel(e.date))
                        .font(.caption2).foregroundStyle(.secondary)
                    Text(units.format(e.height))
                        .font(.caption).foregroundStyle(.secondary)
                }
                .monospacedDigit()
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
            }
        }
    }

    private func dayLabel(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "Today" }
        if cal.isDateInTomorrow(d) { return "Tomorrow" }
        return d.formatted(.dateTime.weekday(.wide))
    }

    private var stationLine: some View {
        HStack(spacing: 5) {
            Image(systemName: store.usingFallbackLocation ? "mappin" : "location.fill")
            if let st = store.station {
                Text(st.displayName).lineLimit(1)
                if store.usingFallbackLocation {
                    Text("· location unavailable")
                } else if let d = store.distance {
                    Text("· \(Measurement(value: d / 1000, unit: UnitLength.kilometers).formatted(.measurement(width: .abbreviated, usage: .road, numberFormatStyle: .number.precision(.fractionLength(0)))))")
                }
            }
            Spacer()
            if store.phase == .loading { ProgressView().controlSize(.mini) }
            if let w = store.waterTemp {
                Button { showWaterHistory.toggle() } label: {
                    Label("Water \(units.temp(w.celsius))", systemImage: "thermometer.medium")
                        .monospacedDigit()
                        .fixedSize()
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .pointingHandOnHover()
                .anchoredPopover(isPresented: $showWaterHistory) {
                    WaterTempHistoryView(current: w, units: units)
                }
                .help((w.observed
                      ? "Measured at \(w.source), \(w.date.formatted(date: .omitted, time: .shortened))"
                      : "Estimated sea-surface temperature (\(w.source))") + " · click for history")

            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

extension View {
    /// Pointing-hand cursor while hovering, for click targets that don't look like buttons.
    func pointingHandOnHover() -> some View {
        onHover { inside in
            if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() }
        }
    }
}
