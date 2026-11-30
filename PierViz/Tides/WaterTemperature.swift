import CoreLocation
import Foundation

struct WaterTemperature: Equatable {
    let celsius: Double
    let date: Date
    let source: String      // e.g. "La Jolla, CA" or "Open-Meteo model"
    let observed: Bool      // true for a NOAA sensor reading, false for the model
    let stationID: String?  // NOAA station for history, nil for the model
    let latitude: Double
    let longitude: Double
}

/// Sea temperature: the latest reading from the nearest NOAA water-temperature
/// sensor (within 60 km, under 3 hours old), else Open-Meteo's marine model.
enum WaterTemperatureService {
    private static let stationsURL = URL(string: "https://api.tidesandcurrents.noaa.gov/mdapi/prod/webapi/stations.json?type=watertemp")!

    static func fetch(near location: CLLocation) async -> WaterTemperature? {
        if let noaa = try? await noaaReading(near: location) { return noaa }
        return try? await modelReading(at: location)
    }

    private static var cacheFile: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PierVis", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("watertemp-stations.json")
    }

    /// NOAA stations with a water-temperature sensor, cached on disk for 30 days.
    private static func stations() async throws -> [Station] {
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

    private static func noaaReading(near location: CLLocation) async throws -> WaterTemperature? {
        let list = try await stations()
        guard let st = list.min(by: { $0.location.distance(from: location) < $1.location.distance(from: location) }),
              st.location.distance(from: location) < 60_000 else { return nil }

        var comps = URLComponents(string: TideService.dataURL)!
        comps.queryItems = [
            URLQueryItem(name: "product", value: "water_temperature"),
            URLQueryItem(name: "station", value: st.id),
            URLQueryItem(name: "date", value: "latest"),
            URLQueryItem(name: "units", value: "metric"),
            URLQueryItem(name: "time_zone", value: "gmt"),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "application", value: "PierVis"),
        ]
        struct Response: Decodable {
            struct D: Decodable { let t: String; let v: String }
            let data: [D]?
        }
        let (data, _) = try await URLSession.shared.data(from: comps.url!)
        guard let d = try JSONDecoder().decode(Response.self, from: data).data?.last,
              let c = Double(d.v), let date = gmt.date(from: d.t),
              Date().timeIntervalSince(date) < 3 * 3600 else { return nil }
        return WaterTemperature(celsius: c, date: date, source: st.displayName, observed: true,
                                stationID: st.id, latitude: st.lat, longitude: st.lng)
    }

    private static func modelReading(at location: CLLocation) async throws -> WaterTemperature? {
        let c = location.coordinate
        let url = URL(string: "https://marine-api.open-meteo.com/v1/marine?latitude=\(c.latitude)&longitude=\(c.longitude)&current=sea_surface_temperature&timeformat=unixtime")!
        struct Response: Decodable {
            struct Current: Decodable { let time: Double; let sea_surface_temperature: Double? }
            let current: Current
        }
        let (data, _) = try await URLSession.shared.data(from: url)
        let r = try JSONDecoder().decode(Response.self, from: data)
        guard let t = r.current.sea_surface_temperature else { return nil }
        return WaterTemperature(celsius: t, date: Date(timeIntervalSince1970: r.current.time),
                                source: "Open-Meteo model", observed: false,
                                stationID: nil, latitude: c.latitude, longitude: c.longitude)
    }

    static let gmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "GMT")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()
}
