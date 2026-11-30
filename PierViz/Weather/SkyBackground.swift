import AppKit
import Charts
import SwiftUI

/// Backdrop colours for the Weather tab, picked from current conditions.
enum Sky {
    case clearDay, cloudy, night, rain

    static func from(_ c: WeatherCurrent) -> Sky {
        let s = c.symbol
        if s.contains("rain") || s.contains("drizzle") || s.contains("bolt") || s.contains("snow") || s.contains("sleet") { return .rain }
        if !c.isDay { return .night }
        if s == "cloud.fill" || s.contains("fog") || s.contains("smoke") || s.contains("haze") { return .cloudy }
        return .clearDay
    }

    var colors: [Color] {
        switch self {
        case .clearDay: return [Color(hex: 0x174A86), Color(hex: 0x2A73B0), Color(hex: 0x4CA3CF)]
        case .cloudy: return [Color(hex: 0x3A4859), Color(hex: 0x566779), Color(hex: 0x77879A)]
        case .night: return [Color(hex: 0x0B1530), Color(hex: 0x1A2A55), Color(hex: 0x2C3F73)]
        case .rain: return [Color(hex: 0x1F2C3A), Color(hex: 0x314558), Color(hex: 0x455E76)]
        }
    }

    /// The backdrop's colour at the top centre, where the popover arrow sits: the
    /// gradient's first stop plus a little of the corner glow.
    var arrowColor: NSColor {
        let base = NSColor(colors[0]).usingColorSpace(.sRGB) ?? .black
        let g = NSColor(glow).usingColorSpace(.sRGB) ?? .clear
        return base.blended(withFraction: g.alphaComponent * 0.15, of: g.withAlphaComponent(1)) ?? base
    }

    var glow: Color {
        switch self {
        case .clearDay: return Color(red: 1, green: 0.84, blue: 0.47).opacity(0.55)
        case .cloudy: return Color.white.opacity(0.22)
        case .night: return Color(red: 1, green: 0.9, blue: 0.54).opacity(0.22)
        case .rain: return .clear
        }
    }
}

struct SkyBackground: View {
    let sky: Sky

    var body: some View {
        ZStack {
            LinearGradient(colors: sky.colors, startPoint: UnitPoint(x: 0.3, y: 0), endPoint: UnitPoint(x: 0.7, y: 1))
            RadialGradient(colors: [sky.glow, .clear], center: UnitPoint(x: 0.85, y: 0.04), startRadius: 0, endRadius: 190)
            // Soft blobs give the frosted cards something to sit over.
            Circle().fill(Color.white.opacity(0.14)).frame(width: 260, height: 260).blur(radius: 50).offset(x: 120, y: 20)
            Circle().fill(Color(red: 0.39, green: 0.82, blue: 1).opacity(0.18)).frame(width: 280, height: 280).blur(radius: 60).offset(x: -170, y: 260)
        }
        .clipped()
    }
}
