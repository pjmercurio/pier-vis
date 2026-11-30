import CoreLocation
import Foundation

enum WeatherService {
    private static let userAgent = "PierVis (macOS menu bar app)"

    static func fetch(at loc: CLLocation) async throws -> WeatherSnapshot {
        async let om = openMeteo(loc)
        async let nws = try? nationalWeatherService(loc)
        let (model, gov) = try await (om, nws)

        // Current conditions: prefer a recent real observation; adjust "feels like" by
        // the model's apparent-temperature offset so the two sources stay consistent.
        var current = model.current
        if let obs = gov?.observation, let t = obs.tempC,
           let at = obs.time, Date().timeIntervalSince(at) < 2 * 3600 {
            current.feelsC = t + (model.current.feelsC - model.current.tempC)
            current.tempC = t
            current.humidity = obs.humidity ?? current.humidity
            current.dewPointC = obs.dewC ?? current.dewPointC
            current.windKmh = obs.windKmh ?? current.windKmh
            current.windDir = obs.windDir ?? current.windDir
            current.gustKmh = obs.gustKmh ?? current.gustKmh
            current.visibilityM = obs.visibilityM ?? current.visibilityM
            if let text = obs.text, let sym = Condition.symbol(forNWS: text, isDay: current.isDay) {
                current.condition = text
                current.symbol = sym
            }
            current.observedAt = at
            current.stationName = obs.station
        }

        var days = model.days
        // In the US, the official NWS forecast drives each day's text, high, rain
        // chance and icon so they agree with each other; Open-Meteo fills the rest.
        if let periods = gov?.periods {
            let cal = Calendar.current
            for i in days.indices {
                let same = periods.filter { cal.isDate($0.start, inSameDayAs: days[i].date) }
                let day = same.first { $0.isDay }, night = same.first { !$0.isDay }
                guard let main = day ?? night else { continue }
                days[i].text = main.text
                if day != nil { days[i].nightText = night?.text }
                days[i].symbol = Condition.symbol(forNWS: main.short, isDay: true)
                if let f = day?.tempF { days[i].hiC = (f - 32) * 5 / 9 }
                let pops = same.compactMap(\.pop)
                if !pops.isEmpty { days[i].precip = pops.max()! }
            }
        }
        if !days.isEmpty {
            // Keep today's range consistent with what's been observed.
            let d = days[0]
            var today = WeatherDay(date: d.date, code: d.code, hiC: max(d.hiC, current.tempC), loC: min(d.loC, current.tempC),
                                   precip: d.precip, sunrise: d.sunrise, sunset: d.sunset, uvMax: d.uvMax, text: d.text)
            today.symbol = d.symbol
            today.nightText = d.nightText
            days[0] = today
        }

        let moreInfo = gov != nil
            ? URL(string: "https://forecast.weather.gov/MapClick.php?lat=\(loc.coordinate.latitude)&lon=\(loc.coordinate.longitude)")!
            : URL(string: "https://open-meteo.com/en/docs")!

        var place = gov?.place
        if place == nil { place = await reverseGeocode(loc) }

        // Shift the model's temperature curve so it passes through the observed
        // temperature now, blending back to the model over ±6 hours.
        var chartHours = model.allHours
        if let modelNow = interpolate(chartHours, at: Date()) {
            let delta = current.tempC - modelNow
            chartHours = chartHours.map { h in
                let w = max(0, 1 - abs(h.date.timeIntervalSinceNow) / (6 * 3600))
                return WeatherHour(date: h.date, tempC: h.tempC + delta * w, code: h.code, precip: h.precip, isDay: h.isDay,
                                   precipMM: h.precipMM)
            }
        }

        return WeatherSnapshot(place: place, current: current, hours: model.hours, chartHours: chartHours, days: days,
                               alerts: gov?.alerts ?? [], pressureTrendHPa: model.pressureTrend,
                               summary: summary(current: current, hours: model.hours),
                               rain: rainOutlook(current: current, hours: model.hours),
                               location: loc, moreInfoURL: moreInfo, fetched: Date())
    }

    /// Rain now or likely within 4 hours (≥40% chance or ≥0.25 mm in an hour).
    static func rainOutlook(current: WeatherCurrent, hours: [WeatherHour]) -> RainOutlook? {
        let now = Date()
        let wetNow = ["rain", "drizzle", "bolt", "snow", "sleet"].contains { current.symbol.contains($0) }
        let soon = hours.filter { $0.date <= now.addingTimeInterval(4 * 3600) }
        let isWet: (WeatherHour) -> Bool = { $0.precip >= 40 || $0.precipMM >= 0.25 }
        let firstWet = soon.first(where: isWet)
        guard wetNow || firstWet != nil else { return nil }

        let start = wetNow ? now : firstWet!.date
        let window = hours.filter { $0.date >= start.addingTimeInterval(-3600) && $0.date <= start.addingTimeInterval(12 * 3600) }
        let peak = window.max { $0.precipMM < $1.precipMM }
        let chance = max(firstWet?.precip ?? 0, soon.map(\.precip).max() ?? 0)
        let snow = window.contains { Condition.category($0.code) == "snow" }
        let noun = snow ? "snow" : "rain"
        let hour: (Date) -> String = { $0.formatted(.dateTime.hour()) }
        func intensity(_ mm: Double) -> String { mm < 2.5 ? "light" : mm < 7.6 ? "moderate" : "heavy" }

        var summary: String
        let headline: String
        if wetNow {
            headline = snow ? "Snowing now" : "Raining now"
            if let end = hours.first(where: { $0.date > now && !isWet($0) && $0.precipMM < 0.1 }) {
                summary = "\(noun.capitalized) now, easing around \(hour(end.date))."
            } else {
                summary = "\(noun.capitalized) continuing for the next several hours."
            }
        } else {
            headline = "\(noun.capitalized) around \(hour(start))"
            let startMM = firstWet?.precipMM ?? 0
            summary = "\(intensity(startMM).capitalized) \(noun) likely from about \(hour(start))"
            if let peak, peak.date > start, intensity(peak.precipMM) != intensity(startMM) {
                summary += intensity(peak.precipMM) == "heavy"
                    ? ", with a heavy burst around \(hour(peak.date))"
                    : ", becoming \(intensity(peak.precipMM)) around \(hour(peak.date))"
            }
            summary += "."
        }
        return RainOutlook(rainingNow: wetNow, startsAt: start, chance: chance,
                           peakMM: peak?.precipMM ?? 0, peakAt: peak?.date ?? start,
                           headline: headline, summary: summary)
    }

    private static func interpolate(_ hours: [WeatherHour], at date: Date) -> Double? {
        guard let i = hours.firstIndex(where: { $0.date >= date }), i > 0 else { return nil }
        let a = hours[i - 1], b = hours[i]
        let f = date.timeIntervalSince(a.date) / b.date.timeIntervalSince(a.date)
        return a.tempC + (b.tempC - a.tempC) * f
    }

    private static func summary(current: WeatherCurrent, hours: [WeatherHour]) -> String {
        let next = hours.prefix(12)
        guard !next.isEmpty else { return current.condition }
        if !["rain", "snow", "storm"].contains(Condition.category(symbol: current.symbol)),
           let wet = next.dropFirst().first(where: { $0.precip >= 40 }) {
            let kind = Condition.category(wet.code) == "snow" ? "snow" : "rain"
            return "\(wet.precip)% chance of \(kind) around \(wet.date.formatted(date: .omitted, time: .shortened))."
        }
        let cat = Condition.category(symbol: current.symbol)
        if let change = next.dropFirst().first(where: { Condition.category($0.code) != cat }) {
            let phrase: String
            switch Condition.category(change.code) {
            case "clear": phrase = "Clearing"
            case "partly": phrase = "Partly cloudy"
            case "cloudy": phrase = "Clouds moving in"
            case "fog": phrase = "Fog developing"
            case "rain": phrase = "Rain likely"
            case "snow": phrase = "Snow likely"
            default: phrase = "Thunderstorms possible"
            }
            return "\(phrase) around \(change.date.formatted(date: .omitted, time: .shortened))."
        }
        return "\(current.condition) for the next several hours."
    }

    // MARK: Open-Meteo

    private struct OMResponse: Decodable {
        struct Current: Decodable {
            let temperature_2m: Double?, apparent_temperature: Double?, relative_humidity_2m: Double?
            let is_day: Int?, weather_code: Int?
            let wind_speed_10m: Double?, wind_direction_10m: Double?, wind_gusts_10m: Double?
            let pressure_msl: Double?, uv_index: Double?, dew_point_2m: Double?, visibility: Double?
        }
        struct Hourly: Decodable {
            let time: [Double]
            let temperature_2m: [Double?], weather_code: [Int?], precipitation_probability: [Int?]
            let is_day: [Int?], pressure_msl: [Double?]
            let precipitation: [Double?]?
        }
        struct Daily: Decodable {
            let time: [Double]
            let weather_code: [Int?], temperature_2m_max: [Double?], temperature_2m_min: [Double?]
            let precipitation_probability_max: [Int?], sunrise: [Double?], sunset: [Double?], uv_index_max: [Double?]
        }
        let current: Current, hourly: Hourly, daily: Daily
    }

    private struct ModelData {
        var current: WeatherCurrent
        var hours: [WeatherHour]
        var allHours: [WeatherHour]
        var days: [WeatherDay]
        var pressureTrend: Double?
    }

    private static func openMeteo(_ loc: CLLocation) async throws -> ModelData {
        var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        c.queryItems = [
            .init(name: "latitude", value: String(format: "%.4f", loc.coordinate.latitude)),
            .init(name: "longitude", value: String(format: "%.4f", loc.coordinate.longitude)),
            .init(name: "current", value: "temperature_2m,apparent_temperature,relative_humidity_2m,is_day,weather_code,wind_speed_10m,wind_direction_10m,wind_gusts_10m,pressure_msl,uv_index,dew_point_2m,visibility"),
            .init(name: "hourly", value: "temperature_2m,weather_code,precipitation_probability,precipitation,is_day,pressure_msl"),
            .init(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,sunrise,sunset,uv_index_max"),
            .init(name: "timeformat", value: "unixtime"),
            .init(name: "timezone", value: "auto"),
            .init(name: "forecast_days", value: "8"),
            .init(name: "past_hours", value: "5"),
            .init(name: "forecast_hours", value: "27"),
        ]
        let (data, _) = try await URLSession.shared.data(from: c.url!)
        let r = try JSONDecoder().decode(OMResponse.self, from: data)

        let cur = r.current
        let isDay = (cur.is_day ?? 1) == 1
        let cond = Condition.wmo(cur.weather_code ?? 3, isDay: isDay)
        guard let temp = cur.temperature_2m else { throw TideService.APIError(message: "Weather data unavailable.") }
        let current = WeatherCurrent(tempC: temp, feelsC: cur.apparent_temperature ?? temp,
                                     humidity: cur.relative_humidity_2m, dewPointC: cur.dew_point_2m,
                                     windKmh: cur.wind_speed_10m, windDir: cur.wind_direction_10m, gustKmh: cur.wind_gusts_10m,
                                     pressureHPa: cur.pressure_msl, uv: cur.uv_index, visibilityM: cur.visibility,
                                     condition: cond.text, symbol: cond.symbol, isDay: isDay)

        let h = r.hourly
        var allHours: [(Date, Double?, Int?, Int?, Int?, Double?)] = []
        for i in h.time.indices {
            allHours.append((Date(timeIntervalSince1970: h.time[i]), h.temperature_2m[i], h.weather_code[i],
                             h.precipitation_probability[i], h.is_day[i], h.pressure_msl[i]))
        }
        let amounts = h.precipitation ?? []
        let everyHour: [WeatherHour] = allHours.enumerated().compactMap { i, row in
            let (t, temp, code, p, day, _) = row
            guard let temp, let code else { return nil }
            return WeatherHour(date: t, tempC: temp, code: code, precip: p ?? 0, isDay: (day ?? 1) == 1,
                               precipMM: (i < amounts.count ? amounts[i] : nil) ?? 0)
        }
        let hourStart = Date().addingTimeInterval(-3600)
        let hours = everyHour.filter { $0.date > hourStart }
        var trend: Double?
        let threeHoursAgo = Date().addingTimeInterval(-3 * 3600)
        if let now = cur.pressure_msl,
           let past = allHours.min(by: { abs($0.0.timeIntervalSince(threeHoursAgo)) < abs($1.0.timeIntervalSince(threeHoursAgo)) })?.5 {
            trend = now - past
        }

        let d = r.daily
        var days: [WeatherDay] = []
        for i in d.time.indices {
            guard let hi = d.temperature_2m_max[i], let lo = d.temperature_2m_min[i],
                  let sr = d.sunrise[i], let ss = d.sunset[i] else { continue }
            days.append(WeatherDay(date: Date(timeIntervalSince1970: d.time[i]), code: d.weather_code[i] ?? 3,
                                   hiC: hi, loC: lo, precip: d.precipitation_probability_max[i] ?? 0,
                                   sunrise: Date(timeIntervalSince1970: sr), sunset: Date(timeIntervalSince1970: ss),
                                   uvMax: d.uv_index_max[i], text: nil))
        }
        return ModelData(current: current, hours: hours, allHours: everyHour, days: days, pressureTrend: trend)
    }

    // MARK: National Weather Service (US only)

    private struct NWSData {
        struct Obs { var tempC, humidity, dewC, windKmh, windDir, gustKmh, visibilityM: Double?; var text: String?; var time: Date?; var station: String? }
        struct Period { let start: Date; let isDay: Bool; let text: String; let short: String; let tempF: Double?; let pop: Int? }
        var place: String?
        var observation: Obs?
        var periods: [Period]
        var alerts: [WeatherAlert]
    }

    private static func json(_ url: URL) async throws -> [String: Any] {
        var req = URLRequest(url: url)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/geo+json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 15
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200,
              let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw TideService.APIError(message: "NWS request failed")
        }
        return obj
    }

    private static let iso = ISO8601DateFormatter()

    private static func nationalWeatherService(_ loc: CLLocation) async throws -> NWSData {
        let lat = String(format: "%.4f", loc.coordinate.latitude), lon = String(format: "%.4f", loc.coordinate.longitude)
        let points = try await json(URL(string: "https://api.weather.gov/points/\(lat),\(lon)")!)
        guard let props = points["properties"] as? [String: Any] else { throw TideService.APIError(message: "NWS: no data") }

        var place: String?
        if let rl = (props["relativeLocation"] as? [String: Any])?["properties"] as? [String: Any],
           let city = rl["city"] as? String, let state = rl["state"] as? String {
            place = "\(city), \(state)"
        }

        async let periods = forecastPeriods(props["forecast"] as? String)
        async let obs = latestObservation(props["observationStations"] as? String)
        async let alerts = activeAlerts(lat: lat, lon: lon)
        return NWSData(place: place, observation: await obs, periods: await periods, alerts: await alerts)
    }

    private static func forecastPeriods(_ urlString: String?) async -> [NWSData.Period] {
        guard let s = urlString, let url = URL(string: s),
              let obj = try? await json(url),
              let list = (obj["properties"] as? [String: Any])?["periods"] as? [[String: Any]] else { return [] }
        return list.compactMap { p in
            guard let st = p["startTime"] as? String, let start = iso.date(from: st),
                  let text = p["detailedForecast"] as? String else { return nil }
            return .init(start: start, isDay: p["isDaytime"] as? Bool ?? true, text: text,
                         short: p["shortForecast"] as? String ?? "", tempF: (p["temperature"] as? NSNumber)?.doubleValue,
                         pop: ((p["probabilityOfPrecipitation"] as? [String: Any])?["value"] as? NSNumber)?.intValue)
        }
    }

    private static func latestObservation(_ stationsURL: String?) async -> NWSData.Obs? {
        guard let s = stationsURL, let url = URL(string: s + "?limit=3"),
              let obj = try? await json(url),
              let features = obj["features"] as? [[String: Any]] else { return nil }
        // Try the nearest few stations; small ones sometimes report nothing.
        for f in features.prefix(3) {
            guard let p = f["properties"] as? [String: Any], let id = p["stationIdentifier"] as? String,
                  let o = try? await json(URL(string: "https://api.weather.gov/stations/\(id)/observations/latest")!),
                  let op = o["properties"] as? [String: Any] else { continue }
            func v(_ k: String) -> Double? { (op[k] as? [String: Any])?["value"] as? Double }
            guard let temp = v("temperature") else { continue }
            let name = (p["name"] as? String)?.components(separatedBy: ",").first
            return .init(tempC: temp, humidity: v("relativeHumidity"), dewC: v("dewpoint"),
                         windKmh: v("windSpeed"), windDir: v("windDirection"), gustKmh: v("windGust"),
                         visibilityM: v("visibility"), text: op["textDescription"] as? String,
                         time: (op["timestamp"] as? String).flatMap { iso.date(from: $0) }, station: name ?? id)
        }
        return nil
    }

    private static func activeAlerts(lat: String, lon: String) async -> [WeatherAlert] {
        guard let obj = try? await json(URL(string: "https://api.weather.gov/alerts/active?point=\(lat),\(lon)")!),
              let features = obj["features"] as? [[String: Any]] else { return [] }
        return features.compactMap { f in
            guard let p = f["properties"] as? [String: Any], let event = p["event"] as? String else { return nil }
            let ends = (p["ends"] as? String ?? p["expires"] as? String).flatMap { iso.date(from: $0) }
            return WeatherAlert(id: p["id"] as? String ?? UUID().uuidString, event: event,
                                headline: p["headline"] as? String ?? event, severity: p["severity"] as? String ?? "",
                                description: (p["description"] as? String ?? "").replacingOccurrences(of: "\n\n", with: "\u{2029}")
                                    .replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\u{2029}", with: "\n\n"),
                                ends: ends)
        }
    }

    private static func reverseGeocode(_ loc: CLLocation) async -> String? {
        guard let pm = try? await CLGeocoder().reverseGeocodeLocation(loc).first else { return nil }
        return [pm.locality, pm.administrativeArea ?? pm.country].compactMap { $0 }.joined(separator: ", ")
    }
}
