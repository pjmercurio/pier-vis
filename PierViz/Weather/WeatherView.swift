import Charts
import SwiftUI

struct WeatherView: View {
    @EnvironmentObject var weather: WeatherStore
    @AppStorage("unitsMetric") private var unitsMetric = false
    @State private var showAlerts = false
    @State private var showPressure = false
    @State private var showSun = false
    @State private var showUV = false
    @State private var showVisibility = false
    @State private var showWind = false
    @State private var openDay: Date?
    @State private var hoverDay: Date?
    private var units: Units { unitsMetric ? .meters : .feet }

    private let secondary = Color.white.opacity(0.78)

    var body: some View {
        Group {
            if let s = weather.snapshot {
                ScrollView {
                    VStack(spacing: 12) {
                        topRow(s)
                        if let rain = s.rain {
                            RadarCard(snapshot: s, units: units)
                            Text(rain.summary)
                                .font(.callout)
                                .foregroundStyle(.white.opacity(0.92))
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 12)
                        } else {
                            hero(s)
                        }
                        if showAlerts {
                            ForEach(s.alerts) { AlertCard(alert: $0) }
                        }
                        chartCard(s)
                        tiles(s)
                        daily(s)
                        sourceLine(s)
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 12)
                }
                .scrollIndicators(.never)
            } else if let err = weather.error {
                placeholder(icon: "exclamationmark.triangle", text: err)
            } else {
                placeholder(icon: nil, text: "Loading weather…")
            }
        }
        .foregroundStyle(.white)
        .frame(height: 520)
    }

    private func placeholder(icon: String?, text: String) -> some View {
        VStack(spacing: 10) {
            if let icon { Image(systemName: icon).font(.title2).foregroundStyle(secondary) }
            else { ProgressView().controlSize(.small) }
            Text(text).font(.callout).foregroundStyle(secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Hero

    private func topRow(_ s: WeatherSnapshot) -> some View {
        HStack {
            if let place = s.place {
                HStack(spacing: 5) {
                    Image(systemName: "location.fill").font(.caption)
                    Text(place)
                }
                .font(.callout.weight(.semibold))
                .foregroundStyle(.white.opacity(0.9))
            }
            Spacer()
            if let a = s.alerts.first {
                Button {
                    withAnimation(.snappy(duration: 0.2)) { showAlerts.toggle() }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "exclamationmark.triangle.fill").symbolRenderingMode(.multicolor)
                        Text(alertTitle(a, more: s.alerts.count - 1)).lineLimit(1)
                    }
                    .font(.caption.weight(.semibold))
                    .padding(.vertical, 4)
                    .padding(.leading, 7)
                    .padding(.trailing, 10)
                    .glass(radius: 20, tint: Color.yellow.opacity(0.22))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(showAlerts ? "Hide alert details" : "Show alert details")
            } else if let rain = s.rain {
                HStack(spacing: 5) {
                    Image(systemName: "cloud.rain.fill").symbolRenderingMode(.multicolor)
                    Text(rain.headline)
                }
                .font(.caption.weight(.semibold))
                .padding(.vertical, 4)
                .padding(.leading, 7)
                .padding(.trailing, 10)
                .glass(radius: 20, tint: Color(red: 0.39, green: 0.82, blue: 1).opacity(0.22))
            }
        }
        .padding(.horizontal, 2)
        .padding(.top, 2)
    }

    private func alertTitle(_ a: WeatherAlert, more: Int) -> String {
        var t = a.event
        if let ends = a.ends { t += " · until \(ends.formatted(.dateTime.weekday(.abbreviated).hour()))" }
        if more > 0 { t += "  +\(more)" }
        return t
    }

    private func hero(_ s: WeatherSnapshot) -> some View {
        let c = s.current
        let today = s.days.first
        var details: [String] = []
        if let today { details += ["H \(units.temp(today.hiC))", "L \(units.temp(today.loC))"] }
        details.append("Feels like \(units.temp(c.feelsC))")

        return VStack(spacing: 2) {
            HStack(spacing: 12) {
                Image(systemName: c.symbol)
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: 52))
                Text(units.temp(c.tempC))
                    .font(.system(size: 76, weight: .thin))
                    .monospacedDigit()
                    .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
            }
            Text(c.condition).font(.title3.weight(.semibold))
            Text(details.joined(separator: "  ·  "))
                .font(.callout)
                .foregroundStyle(.white.opacity(0.82))
            Text(s.summary)
                .font(.callout)
                .foregroundStyle(.white.opacity(0.92))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
                .padding(.horizontal, 12)
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 2)
    }

    // MARK: Chart

    private func chartCard(_ s: WeatherSnapshot) -> some View {
        let upcoming = s.hours.prefix(24)
        let wet = upcoming.first { $0.precip >= 30 || $0.precipMM >= 0.25 }
        let note: String = {
            if let r = s.rain {
                return r.rainingNow ? r.headline.uppercased()
                    : "\(r.chance)% FROM \(r.startsAt.formatted(.dateTime.hour()).uppercased())"
            }
            return wet.map { h in
                let time = "~" + h.date.formatted(.dateTime.hour()).uppercased()
                return h.precip >= 30 ? "\(h.precip)% \(time)" : time
            } ?? "NO RAIN EXPECTED"
        }()
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("NEXT 24 HOURS")
                Spacer()
                if wet != nil || s.rain != nil {
                    HStack(spacing: 6) {
                        RainSwatch()
                        Text("RAIN · " + note)
                    }
                    .foregroundStyle(Color(red: 0.61, green: 0.82, blue: 1))
                } else {
                    Text(note)
                }
            }
            .font(.caption2.weight(.semibold))
            .tracking(0.4)
            .foregroundStyle(secondary)
            // Runs edge to edge: undo the card's side padding, then clip to its corners.
            TempChart(hours: s.chartHours, now: Date(), currentC: s.current.tempC, units: units)
                .padding(.horizontal, -12)
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .glass()
    }

    // MARK: Tiles

    private func tiles(_ s: WeatherSnapshot) -> some View {
        let c = s.current
        let now = Date()
        let today = s.days.first, tomorrow = s.days.dropFirst().first
        let sun: (String, String, Date?) = {
            if let t = today, now < t.sunrise { return ("sunrise.fill", "Sunrise", t.sunrise) }
            if let t = today, now < t.sunset { return ("sunset.fill", "Sunset", t.sunset) }
            return ("sunrise.fill", "Sunrise", tomorrow?.sunrise)
        }()
        let trend: String = {
            guard let d = s.pressureTrendHPa else { return "Pressure" }
            return d > 0.8 ? "Rising" : d < -0.8 ? "Falling" : "Steady"
        }()
        let pressure: String = c.pressureHPa.map { units.isMetric ? "\(Int($0.rounded())) hPa" : String(format: "%.2f in", $0 * 0.02953) } ?? "—"

        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            Button { showSun.toggle() } label: {
                Tile(icon: sun.0, value: sun.2?.formatted(date: .omitted, time: .shortened) ?? "—", label: sun.1)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointingHandOnHover()
            .help("Day and night around the world")
            .anchoredPopover(isPresented: $showSun) {
                SunEarthView(location: s.location)
            }
            Button { showPressure.toggle() } label: {
                Tile(icon: "gauge.with.dots.needle.33percent", value: pressure, label: trend)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointingHandOnHover()
            .help("Pressure history")
            .anchoredPopover(isPresented: $showPressure) {
                PressureHistoryView(location: s.location, currentHPa: c.pressureHPa, units: units)
            }
            Button { showUV.toggle() } label: {
                Tile(icon: "sun.max.fill", value: c.uv.map { "UV \(Int($0.rounded()))" } ?? "UV —",
                     label: c.uv.map { Condition.uvLevel($0.rounded()) } ?? "")
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointingHandOnHover()
            .help("UV index history")
            .anchoredPopover(isPresented: $showUV) {
                UVHistoryView(location: s.location, currentUV: c.uv)
            }
            Button { showWind.toggle() } label: {
                Tile(icon: "wind", value: c.windKmh.map(units.speed) ?? "—", label: windDetail(c))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointingHandOnHover()
            .help("Wind history and forecast")
            .anchoredPopover(isPresented: $showWind) {
                WindHistoryView(location: s.location, current: c, units: units)
            }
            Tile(icon: "humidity.fill", value: c.humidity.map { "\(Int($0.rounded()))%" } ?? "—",
                 label: c.dewPointC.map { "Dew pt \(units.temp($0))" } ?? "Humidity")
            Button { showVisibility.toggle() } label: {
                Tile(icon: "eye.fill", value: c.visibilityM.map(units.distance) ?? "—", label: "Visibility")
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointingHandOnHover()
            .help("Visibility history")
            .anchoredPopover(isPresented: $showVisibility) {
                AirVisibilityHistoryView(location: s.location, currentMeters: c.visibilityM, units: units)
            }
        }
    }

    private func windDetail(_ c: WeatherCurrent) -> String {
        var parts: [String] = []
        if let d = c.windDir { parts.append(Condition.compass(d)) }
        if let g = c.gustKmh, let w = c.windKmh, g > w + 5 { parts.append("gusts \(units.speed(g))") }
        return parts.isEmpty ? "Wind" : parts.joined(separator: " · ")
    }

    // MARK: Daily

    private func daily(_ s: WeatherSnapshot) -> some View {
        let lo = s.days.map(\.loC).min() ?? 0
        let hi = s.days.map(\.hiC).max() ?? 1
        return VStack(alignment: .leading, spacing: 0) {
            Text("8-DAY FORECAST")
                .font(.caption2.weight(.semibold))
                .tracking(0.4)
                .foregroundStyle(secondary)
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, 4)
            ForEach(Array(s.days.enumerated()), id: \.element.id) { i, d in
                if i > 0 { Rectangle().fill(Color.white.opacity(0.16)).frame(height: 0.5).padding(.horizontal, 12) }
                HStack(spacing: 10) {
                    Text(i == 0 ? "Today" : d.date.formatted(.dateTime.weekday(.abbreviated)))
                        .fontWeight(.medium)
                        .frame(width: 46, alignment: .leading)
                    Image(systemName: d.symbol ?? Condition.wmo(d.code, isDay: true).symbol)
                        .symbolRenderingMode(.multicolor)
                        .font(.title3)
                        .frame(width: 30)
                    Text(d.precip >= 10 ? "\(d.precip)%" : "")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color(red: 0.61, green: 0.89, blue: 1))
                        .lineLimit(1)
                        .fixedSize()
                        .frame(width: 34, alignment: .leading)
                    Text(units.temp(d.loC))
                        .foregroundStyle(secondary)
                        .frame(width: 32, alignment: .trailing)
                    TempRangeBar(lo: d.loC, hi: d.hiC, weekLo: lo, weekHi: hi, current: i == 0 ? s.current.tempC : nil)
                    Text(units.temp(d.hiC))
                        .fontWeight(.semibold)
                        .frame(width: 32, alignment: .trailing)
                }
                .font(.callout)
                .monospacedDigit()
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color.white.opacity(hoverDay == d.date || openDay == d.date ? 0.08 : 0))
                .contentShape(Rectangle())
                .onTapGesture { openDay = openDay == d.date ? nil : d.date }
                .onHover { hoverDay = $0 ? d.date : (hoverDay == d.date ? nil : hoverDay) }
                .pointingHandOnHover()
                .help("Details for \(i == 0 ? "today" : d.date.formatted(.dateTime.weekday(.wide)))")
                .anchoredPopover(isPresented: Binding(get: { openDay == d.date },
                                                      set: { if !$0, openDay == d.date { openDay = nil } })) {
                    DayDetailView(day: d, isToday: i == 0, location: s.location, units: units)
                }
            }
        }
        .padding(.bottom, 4)
        .glass()
    }

    private func sourceLine(_ s: WeatherSnapshot) -> some View {
        HStack(spacing: 4) {
            if let station = s.current.stationName, let at = s.current.observedAt {
                Text("Observed at \(station), \(at.formatted(date: .omitted, time: .shortened)).")
            }
            Text("Forecast: \(s.days.contains { $0.text != nil } ? "NWS, " : "")Open-Meteo.\(s.rain != nil ? " Radar: RainViewer." : "")")
        }
        .font(.caption2)
        .foregroundStyle(.white.opacity(0.6))
    }
}
