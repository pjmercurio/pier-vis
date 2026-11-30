import CoreLocation
import Foundation

struct WeatherCurrent {
    var tempC: Double
    var feelsC: Double
    var humidity: Double?
    var dewPointC: Double?
    var windKmh: Double?
    var windDir: Double?
    var gustKmh: Double?
    var pressureHPa: Double?
    var uv: Double?
    var visibilityM: Double?
    var condition: String
    var symbol: String
    var isDay: Bool
    var observedAt: Date?
    var stationName: String? // set when the values are a real station observation
}

struct WeatherHour: Identifiable {
    let date: Date
    let tempC: Double
    let code: Int
    let precip: Int          // chance, %
    let isDay: Bool
    var precipMM: Double = 0 // amount in the hour, mm
    var id: Date { date }
}

/// Shown when it's raining or rain is likely within 4 hours; switches the Weather
/// tab's hero to the radar.
struct RainOutlook {
    var rainingNow: Bool
    var startsAt: Date
    var chance: Int
    var peakMM: Double
    var peakAt: Date
    var headline: String   // short, for the pill / chart header
    var summary: String    // one sentence under the radar
}

struct WeatherDay: Identifiable {
    let date: Date
    let code: Int
    var hiC: Double
    let loC: Double
    var precip: Int
    let sunrise: Date
    let sunset: Date
    let uvMax: Double?
    var text: String?
    var nightText: String?   // NWS overnight forecast, when the day has its own day period
    var symbol: String?   // from the NWS forecast when available
    var id: Date { date }
}

struct WeatherAlert: Identifiable {
    let id: String
    let event: String
    let headline: String
    let severity: String
    let description: String
    let ends: Date?
}

struct WeatherSnapshot {
    var place: String?
    var current: WeatherCurrent
    var hours: [WeatherHour]       // from the current hour forward
    var chartHours: [WeatherHour]  // a few hours back to ~26 h ahead, anchored to the observation
    var days: [WeatherDay]
    var alerts: [WeatherAlert]
    var pressureTrendHPa: Double?  // change over the last 3 hours
    var summary: String
    var rain: RainOutlook?
    var location: CLLocation
    var moreInfoURL: URL
    var fetched: Date
}
