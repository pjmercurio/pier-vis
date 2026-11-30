import CoreLocation
import Foundation

enum Condition {
    /// SF Symbol + description for a WMO weather code (Open-Meteo).
    static func wmo(_ code: Int, isDay: Bool) -> (symbol: String, text: String) {
        switch code {
        case 0: return (isDay ? "sun.max.fill" : "moon.stars.fill", "Clear")
        case 1: return (isDay ? "sun.max.fill" : "moon.fill", "Mostly Clear")
        case 2: return (isDay ? "cloud.sun.fill" : "cloud.moon.fill", "Partly Cloudy")
        case 3: return ("cloud.fill", "Cloudy")
        case 45, 48: return ("cloud.fog.fill", "Fog")
        case 51, 53, 55: return ("cloud.drizzle.fill", "Drizzle")
        case 56, 57, 66, 67: return ("cloud.sleet.fill", "Freezing Rain")
        case 61, 63: return ("cloud.rain.fill", "Rain")
        case 65: return ("cloud.heavyrain.fill", "Heavy Rain")
        case 71, 73, 77, 85, 86: return ("cloud.snow.fill", "Snow")
        case 75: return ("snowflake", "Heavy Snow")
        case 80, 81: return (isDay ? "cloud.sun.rain.fill" : "cloud.moon.rain.fill", "Showers")
        case 82: return ("cloud.heavyrain.fill", "Heavy Showers")
        case 95, 96, 99: return ("cloud.bolt.rain.fill", "Thunderstorms")
        default: return ("cloud.fill", "—")
        }
    }

    /// Broad category, used to describe upcoming changes.
    static func category(_ code: Int) -> String {
        switch code {
        case 0, 1: return "clear"
        case 2: return "partly"
        case 3: return "cloudy"
        case 45, 48: return "fog"
        case 71...77, 85, 86: return "snow"
        case 95...99: return "storm"
        case 51...67, 80...82: return "rain"
        default: return "cloudy"
        }
    }

    /// Category for whatever symbol is showing now (which may come from an observation).
    static func category(symbol s: String) -> String {
        if s.contains("bolt") { return "storm" }
        if s.contains("snow") || s.contains("sleet") { return "snow" }
        if s.contains("rain") || s.contains("drizzle") { return "rain" }
        if s.contains("fog") || s.contains("haze") || s.contains("smoke") { return "fog" }
        if s.hasPrefix("cloud.sun") || s.hasPrefix("cloud.moon") { return "partly" }
        if s.hasPrefix("cloud") { return "cloudy" }
        return "clear"
    }

    /// SF Symbol for an NWS observation description like "Partly Cloudy" or "Light Rain and Fog".
    static func symbol(forNWS text: String, isDay: Bool) -> String? {
        let t = text.lowercased()
        if t.isEmpty { return nil }
        if t.contains("thunder") { return "cloud.bolt.rain.fill" }
        if t.contains("snow") { return "cloud.snow.fill" }
        if t.contains("freezing") || t.contains("sleet") || t.contains("ice") { return "cloud.sleet.fill" }
        if t.contains("heavy rain") { return "cloud.heavyrain.fill" }
        if t.contains("rain") || t.contains("shower") { return "cloud.rain.fill" }
        if t.contains("drizzle") { return "cloud.drizzle.fill" }
        if t.contains("fog") || t.contains("mist") { return "cloud.fog.fill" }
        if t.contains("haze") { return isDay ? "sun.haze.fill" : "moon.haze.fill" }
        if t.contains("smoke") || t.contains("dust") { return "smoke.fill" }
        if t.contains("mostly cloudy") || t.contains("overcast") || t == "cloudy" { return "cloud.fill" }
        if t.contains("partly") || t.contains("few clouds") || t.contains("mostly sunny") || t.contains("mostly clear") {
            return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        }
        if t.contains("clear") || t.contains("sunny") || t.contains("fair") { return isDay ? "sun.max.fill" : "moon.stars.fill" }
        if t.contains("wind") || t.contains("breezy") { return "wind" }
        return nil
    }

    static func uvLevel(_ uv: Double) -> String {
        switch uv {
        case ..<3: return "Low"
        case ..<6: return "Moderate"
        case ..<8: return "High"
        case ..<11: return "Very High"
        default: return "Extreme"
        }
    }

    static func compass(_ deg: Double) -> String {
        let dirs = ["N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE", "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW"]
        return dirs[Int((deg / 22.5).rounded()) % 16]
    }
}
