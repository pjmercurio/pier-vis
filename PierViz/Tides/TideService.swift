import CoreLocation
import Foundation

enum TideService {
    static let stationsURL = URL(string: "https://api.tidesandcurrents.noaa.gov/mdapi/prod/webapi/stations.json?type=tidepredictions")!
    static let dataURL = "https://api.tidesandcurrents.noaa.gov/api/prod/datagetter"

    struct APIError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private static var cacheFile: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PierVis", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("stations.json")
    }

    /// All NOAA tide-prediction stations, cached on disk for 30 days.
    static func stations() async throws -> [Station] {
        let file = cacheFile
        if let attrs = try? FileManager.default.attributesOfItem(atPath: file.path),
           let modified = attrs[.modificationDate] as? Date,
           Date().timeIntervalSince(modified) < 30 * 86400,
           let data = try? Data(contentsOf: file),
           let list = try? JSONDecoder().decode([Station].self, from: data), !list.isEmpty {
            return list
        }

        struct Response: Decodable { let stations: [Station] }
        let (data, _) = try await URLSession.shared.data(from: stationsURL)
        let list = try JSONDecoder().decode(Response.self, from: data).stations
        if let encoded = try? JSONEncoder().encode(list) { try? encoded.write(to: file) }
        return list
    }

    static func nearestStation(to location: CLLocation) async throws -> (Station, CLLocationDistance) {
        let list = try await stations()
        guard let best = list.min(by: { $0.location.distance(from: location) < $1.location.distance(from: location) }) else {
            throw APIError(message: "No tide stations found.")
        }
        return (best, best.location.distance(from: location))
    }

    private struct PredictionResponse: Decodable {
        struct P: Decodable { let t: String; let v: String; let type: String? }
        let predictions: [P]?
        let error: ErrMsg?
        struct ErrMsg: Decodable { let message: String }
    }

    private static let gmtFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "GMT")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()

    private static let beginFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "GMT")
        f.dateFormat = "yyyyMMdd HH:mm"
        return f
    }()

    private static func fetch(station: String, interval: String, begin: Date, hours: Int) async throws -> [PredictionResponse.P] {
        var comps = URLComponents(string: dataURL)!
        comps.queryItems = [
            .init(name: "product", value: "predictions"),
            .init(name: "application", value: "PierVis"),
            .init(name: "station", value: station),
            .init(name: "datum", value: "MLLW"),
            .init(name: "units", value: "english"),
            .init(name: "time_zone", value: "gmt"),
            .init(name: "interval", value: interval),
            .init(name: "format", value: "json"),
            .init(name: "begin_date", value: beginFormatter.string(from: begin)),
            .init(name: "range", value: String(hours)),
        ]
        let (data, _) = try await URLSession.shared.data(from: comps.url!)
        let decoded = try JSONDecoder().decode(PredictionResponse.self, from: data)
        if let err = decoded.error { throw APIError(message: err.message) }
        return decoded.predictions ?? []
    }

    /// High/low extremes plus a smooth curve for the window.
    static func predictions(for station: Station, begin: Date, hours: Int) async throws -> ([TidePoint], [TideExtreme]) {
        let hilo = try await fetch(station: station.id, interval: "hilo", begin: begin, hours: hours)
        let extremes: [TideExtreme] = hilo.compactMap { p in
            guard let d = gmtFormatter.date(from: p.t), let v = Double(p.v) else { return nil }
            return TideExtreme(date: d, height: v, isHigh: (p.type ?? "").hasPrefix("H"))
        }
        guard !extremes.isEmpty else { throw APIError(message: "No predictions returned for \(station.name).") }

        // Harmonic stations give a real 10-minute curve; subordinate stations only
        // publish highs/lows, so we fall back to cosine interpolation between them.
        var curve: [TidePoint] = []
        if let raw = try? await fetch(station: station.id, interval: "10", begin: begin, hours: hours) {
            curve = raw.compactMap { p in
                guard let d = gmtFormatter.date(from: p.t), let v = Double(p.v) else { return nil }
                return TidePoint(date: d, height: v)
            }
        }
        if curve.count < 10 { curve = cosineCurve(from: extremes, step: 600) }
        return (curve, extremes)
    }

    static func cosineCurve(from extremes: [TideExtreme], step: TimeInterval) -> [TidePoint] {
        guard extremes.count >= 2 else { return extremes.map { TidePoint(date: $0.date, height: $0.height) } }
        var points: [TidePoint] = []
        for (a, b) in zip(extremes, extremes.dropFirst()) {
            let span = b.date.timeIntervalSince(a.date)
            var t: TimeInterval = 0
            while t < span {
                let h = (a.height + b.height) / 2 + (a.height - b.height) / 2 * cos(.pi * t / span)
                points.append(TidePoint(date: a.date.addingTimeInterval(t), height: h))
                t += step
            }
        }
        if let last = extremes.last { points.append(TidePoint(date: last.date, height: last.height)) }
        return points
    }
}
