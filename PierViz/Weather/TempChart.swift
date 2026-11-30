import Charts
import SwiftUI

/// Tides-style hourly temperature chart: gradient line and fill, "now" marker,
/// labelled high and low, weather icons every 3 hours along the top.
struct TempChart: View {
    let hours: [WeatherHour]
    let now: Date
    let currentC: Double
    let units: Units

    /// The rain hour under the pointer, when it's over the rain curve.
    @State private var rainHover: WeatherHour?

    private func v(_ c: Double) -> Double { units.isMetric ? c : c * 9 / 5 + 32 }

    var body: some View {
        let start = now.addingTimeInterval(-3.5 * 3600)
        let end = now.addingTimeInterval(24 * 3600)
        let window = start...end
        // One extra hour either side so the curve runs off the edges cleanly.
        let pts = hours.filter { $0.date >= start.addingTimeInterval(-3600) && $0.date <= end.addingTimeInterval(3600) }
        let inWin = pts.filter { window.contains($0.date) }

        if let hiP = inWin.max(by: { $0.tempC < $1.tempC }), let loP = inWin.min(by: { $0.tempC < $1.tempC }) {
            chart(pts: pts, inWin: inWin, hiP: hiP, loP: loP, window: window)
        } else {
            Text("No hourly data").font(.caption).foregroundStyle(.white.opacity(0.7)).frame(height: 124)
        }
    }

    private func chart(pts: [WeatherHour], inWin: [WeatherHour], hiP: WeatherHour, loP: WeatherHour,
                       window: ClosedRange<Date>) -> some View {
        let lo = v(loP.tempC), hi = v(hiP.tempC)
        let span = max(hi - lo, 4)
        // Rain, when there is any, gets its own band along the bottom of the chart.
        let peakRain = inWin.max { $0.precipMM < $1.precipMM }
        let hasRain = (peakRain?.precipMM ?? 0) >= 0.1
        let yMin = lo - span * (hasRain ? 0.95 : 0.42), yMax = hi + span * 0.85
        let rainScale = max(peakRain?.precipMM ?? 0, 2.5) * 1.1
        let rainY: (Double) -> Double = { yMin + min($0 / rainScale, 1) * (lo - yMin) * 0.9 }
        let iconY = hi + span * 0.6
        let icons = inWin.filter {
            Calendar.current.component(.hour, from: $0.date) % 3 == 0 &&
            $0.date.timeIntervalSince(window.lowerBound) > 1800 && window.upperBound.timeIntervalSince($0.date) > 1800
        }
        let midnights = midnightsIn(window)
        let warm = Color(red: 1, green: 0.70, blue: 0.25)
        let cool = Color(red: 0.39, green: 0.82, blue: 1)
        let line = LinearGradient(colors: [warm, Color(red: 1, green: 0.84, blue: 0.42), cool], startPoint: .top, endPoint: .bottom)
        let fill = LinearGradient(colors: [warm.opacity(0.42), cool.opacity(0.14), cool.opacity(0.02)], startPoint: .top, endPoint: .bottom)

        return Chart {
            ForEach(midnights, id: \.self) { m in
                RuleMark(x: .value("Midnight", m))
                    .foregroundStyle(Color.white.opacity(0.3))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
            }

            ForEach(pts) { p in
                AreaMark(x: .value("Time", p.date), yStart: .value("Base", yMin), yEnd: .value("Temp", v(p.tempC)),
                         series: .value("Series", "temp"))
                    .foregroundStyle(fill)
                    .interpolationMethod(.catmullRom)
            }

            if hasRain {
                ForEach(pts) { p in
                    AreaMark(x: .value("Time", p.date), yStart: .value("Base", yMin), yEnd: .value("Rain", rainY(p.precipMM)),
                             series: .value("Series", "rain"))
                        .foregroundStyle(RainSwatch.stripes)
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("Time", p.date), y: .value("Rain", rainY(p.precipMM)),
                             series: .value("Series", "rainEdge"))
                        .foregroundStyle(Color(red: 0.49, green: 0.76, blue: 1))
                        .lineStyle(StrokeStyle(lineWidth: 1.3))
                        .interpolationMethod(.monotone)
                }

            }

            ForEach(pts) { p in
                LineMark(x: .value("Time", p.date), y: .value("Temp", v(p.tempC)), series: .value("Series", "tempLine"))
                    .foregroundStyle(line)
                    .lineStyle(StrokeStyle(lineWidth: 2.4, lineCap: .round))
                    .interpolationMethod(.catmullRom)
            }

            ForEach(icons) { h in
                PointMark(x: .value("Time", h.date), y: .value("Icon", iconY))
                    .symbolSize(0)
                    .annotation(position: .overlay) {
                        Image(systemName: Condition.wmo(h.code, isDay: h.isDay).symbol)
                            .symbolRenderingMode(.multicolor)
                            .font(.system(size: 14))
                    }
            }

            extreme(hiP, color: warm, above: true)
            extreme(loP, color: cool, above: false)

            RuleMark(x: .value("Now", now))
                .foregroundStyle(Color.white.opacity(0.55))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            PointMark(x: .value("Now", now), y: .value("Temp", v(currentC)))
                .symbol {
                    Circle()
                        .fill(.white)
                        .frame(width: 9, height: 9)
                        .overlay(Circle().stroke(warm, lineWidth: 2.5))
                        .shadow(radius: 2)
                }

            // Drawn last so the badge sits above the temperature line.
            if let pk = rainHover, pk.precipMM > 0 {
                // Shown only while hovering the rain curve, right on top of it.
                PointMark(x: .value("Time", pk.date), y: .value("Rain", rainY(pk.precipMM)))
                    .foregroundStyle(Color(red: 0.61, green: 0.82, blue: 1))
                    .symbolSize(24)
                    .annotation(position: .top, spacing: 4,
                                overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        Text("\(rainRate(pk.precipMM)) · \(pk.date.formatted(.dateTime.hour()))")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color(red: 0.61, green: 0.82, blue: 1))
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(Color(red: 0.08, green: 0.12, blue: 0.22).opacity(0.85), in: Capsule())
                    }
            }
        }
        .chartXScale(domain: window)
        .chartYScale(domain: yMin...yMax)
        .chartYAxis(.hidden)
        .chartXAxis {
            // Ticks at 12 AM, 6 AM, 12 PM and 6 PM, so midnight always gets a label.
            AxisMarks(values: sixHourTicks(window)) { value in
                AxisValueLabel {
                    if let d = value.as(Date.self) {
                        VStack(spacing: 0) {
                            Text(d.formatted(.dateTime.hour()))
                            // The new day's name, small, under midnight.
                            if Calendar.current.component(.hour, from: d) == 0 {
                                Text("(\(d.formatted(.dateTime.weekday(.abbreviated))))")
                                    .font(.system(size: 8, weight: .medium))
                                    .foregroundStyle(Color.white.opacity(0.6))
                                    .padding(.top, -1)
                            }
                        }
                    }
                }
                .foregroundStyle(Color.white.opacity(0.75))
            }
        }
        .chartPlotStyle { $0.clipped() }
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .onContinuousHover { phase in
                        guard hasRain, case .active(let pt) = phase, let plot = proxy.plotFrame else { rainHover = nil; return }
                        let origin = geo[plot].origin
                        guard let date: Date = proxy.value(atX: pt.x - origin.x),
                              let yv: Double = proxy.value(atY: pt.y - origin.y),
                              let h = inWin.min(by: { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }),
                              h.precipMM >= 0.05,
                              yv <= rainY(h.precipMM) + (yMax - yMin) * 0.05 else { rainHover = nil; return }
                        if rainHover?.date != h.date { rainHover = h }
                    }
            }
        }
        .frame(height: 124)
    }

    private func sixHourTicks(_ r: ClosedRange<Date>) -> [Date] {
        var d = Calendar.current.startOfDay(for: r.lowerBound)
        var out: [Date] = []
        while d <= r.upperBound {
            // Skip ticks hugging the edges, where their labels would be clipped.
            if d.timeIntervalSince(r.lowerBound) > 1800, r.upperBound.timeIntervalSince(d) > 1800 { out.append(d) }
            d = Calendar.current.date(byAdding: .hour, value: 6, to: d)!
        }
        return out
    }

    private func rainRate(_ mm: Double) -> String {
        units.isMetric ? String(format: "%.1f mm/hr", mm) : String(format: "%.2f in/hr", mm / 25.4)
    }

    @ChartContentBuilder
    private func extreme(_ h: WeatherHour, color: Color, above: Bool) -> some ChartContent {
        PointMark(x: .value("Time", h.date), y: .value("Temp", v(h.tempC)))
            .foregroundStyle(color)
            .symbolSize(22)
            .annotation(position: above ? .top : .bottom, spacing: 2,
                        overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                Text(units.temp(h.tempC))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white)
                    .monospacedDigit()
            }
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
}
