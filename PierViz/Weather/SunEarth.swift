import AppKit
import CoreLocation
import SwiftUI

// MARK: - Solar position (NOAA's equations; good to well under a minute)

enum Solar {
    private static func rad(_ d: Double) -> Double { d * .pi / 180 }
    private static func deg(_ r: Double) -> Double { r * 180 / .pi }

    /// Sun declination (degrees) and equation of time (minutes) at `date`.
    static func params(_ date: Date) -> (decl: Double, eqTime: Double) {
        let jd = date.timeIntervalSince1970 / 86_400 + 2_440_587.5
        let t = (jd - 2_451_545) / 36_525
        let l0 = (280.46646 + t * (36000.76983 + t * 0.0003032)).truncatingRemainder(dividingBy: 360)
        let m = 357.52911 + t * (35999.05029 - 0.0001537 * t)
        let e = 0.016708634 - t * (0.000042037 + 0.0000001267 * t)
        let c = sin(rad(m)) * (1.914602 - t * (0.004817 + 0.000014 * t))
            + sin(rad(2 * m)) * (0.019993 - 0.000101 * t) + sin(rad(3 * m)) * 0.000289
        let omega = 125.04 - 1934.136 * t
        let lambda = l0 + c - 0.00569 - 0.00478 * sin(rad(omega))
        let eps0 = 23 + (26 + (21.448 - t * (46.815 + t * (0.00059 - t * 0.001813))) / 60) / 60
        let eps = eps0 + 0.00256 * cos(rad(omega))
        let decl = deg(asin(sin(rad(eps)) * sin(rad(lambda))))
        let y = pow(tan(rad(eps / 2)), 2)
        let eq = 4 * deg(y * sin(2 * rad(l0)) - 2 * e * sin(rad(m)) + 4 * e * y * sin(rad(m)) * cos(2 * rad(l0))
                         - 0.5 * y * y * sin(4 * rad(l0)) - 1.25 * e * e * sin(2 * rad(m)))
        return (decl, eq)
    }

    /// The point on Earth where the Sun is directly overhead.
    static func subsolar(_ date: Date) -> CLLocationCoordinate2D {
        let p = params(date)
        let utcMin = date.timeIntervalSince1970.truncatingRemainder(dividingBy: 86_400) / 60
        var lon = -(utcMin + p.eqTime - 720) / 4
        lon = (lon + 540).truncatingRemainder(dividingBy: 360) - 180
        return CLLocationCoordinate2D(latitude: p.decl, longitude: lon)
    }

    /// Sun elevation (degrees) at a place and time.
    static func elevation(_ date: Date, lat: Double, lon: Double) -> Double {
        let s = subsolar(date)
        let v = sin(rad(lat)) * sin(rad(s.latitude)) + cos(rad(lat)) * cos(rad(s.latitude)) * cos(rad(lon - s.longitude))
        return deg(asin(max(-1, min(1, v))))
    }

    /// Solar noon for the local day containing `day`.
    static func noon(_ day: Date, lon: Double) -> Date {
        let cal = Calendar.current
        let localNoon = cal.startOfDay(for: day).addingTimeInterval(12 * 3600)
        let p = params(localNoon)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        var n = utc.startOfDay(for: localNoon).addingTimeInterval((720 - 4 * lon - p.eqTime) * 60)
        while n.timeIntervalSince(localNoon) > 43_200 { n.addTimeInterval(-86_400) }
        while localNoon.timeIntervalSince(n) > 43_200 { n.addTimeInterval(86_400) }
        return n
    }

    /// When the Sun crosses `altitude` degrees on the local day containing `day`
    /// (nil when it never does, e.g. polar day/night).
    static func crossing(_ day: Date, lat: Double, lon: Double, altitude: Double) -> (rise: Date, set: Date)? {
        let n = noon(day, lon: lon)
        let d = params(n).decl
        let cosH = (sin(rad(altitude)) - sin(rad(lat)) * sin(rad(d))) / (cos(rad(lat)) * cos(rad(d)))
        guard cosH >= -1, cosH <= 1 else { return nil }
        let h = deg(acos(cosH)) * 4 * 60   // seconds
        return (n.addingTimeInterval(-h), n.addingTimeInterval(h))
    }
}

// MARK: - Day/night map

/// Equirectangular Earth, lit by the real Sun right now: Blue Marble by day,
/// city lights by night, a soft twilight band between, centred on `center`.
enum DayNightRenderer {
    static let width = 720, height = 360

    /// Source maps resampled to the render size, as RGBA bytes.
    private static let day = pixels("EarthDay")
    private static let night = pixels("EarthNight")

    private static func pixels(_ name: String) -> [UInt8] {
        var buf = [UInt8](repeating: 0, count: width * height * 4)
        guard let img = NSImage(named: name)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return buf }
        buf.withUnsafeMutableBytes { raw in
            let ctx = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            ctx?.interpolationQuality = .high
            ctx?.draw(img, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return buf
    }

    private static func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = max(0, min(1, (x - a) / (b - a)))
        return t * t * (3 - 2 * t)
    }

    static func render(at date: Date, centerLon: Double) -> CGImage? {
        let sun = Solar.subsolar(date)
        let sd = sun.latitude * .pi / 180
        let sinD = sin(sd), cosD = cos(sd)
        var out = [UInt8](repeating: 255, count: width * height * 4)
        // Per-column longitude terms.
        var srcX = [Int](repeating: 0, count: width)
        var cosH = [Double](repeating: 0, count: width)
        for x in 0..<width {
            var lon = centerLon - 180 + (Double(x) + 0.5) / Double(width) * 360
            lon = (lon + 540).truncatingRemainder(dividingBy: 360) - 180
            srcX[x] = min(width - 1, Int((lon + 180) / 360 * Double(width)))
            cosH[x] = cos((lon - sun.longitude) * .pi / 180)
        }
        for y in 0..<height {
            let lat = (90 - (Double(y) + 0.5) / Double(height) * 180) * .pi / 180
            let a = sin(lat) * sinD, b = cos(lat) * cosD
            let row = y * width * 4
            for x in 0..<width {
                let elev = asin(max(-1, min(1, a + b * cosH[x]))) * 180 / .pi
                // Full day above +4°, full night below -9°: a wide, soft terminator.
                let w = smooth(-9, 4, elev)
                let s = row + srcX[x] * 4, o = row + x * 4
                for c in 0..<3 {
                    let dv = Double(day[s + c])
                    // Night: the lights, plus a faint blue-tinted hint of the land.
                    let tint = c == 0 ? 0.55 : c == 1 ? 0.7 : 1.0
                    let nv = min(255, Double(night[s + c]) * 1.35 + dv * 0.13 * tint)
                    out[o + c] = UInt8(max(0, min(255, nv + (dv - nv) * w)))
                }
            }
        }
        let provider = CGDataProvider(data: Data(out) as CFData)!
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

// MARK: - Popover

/// Opened from the Weather tab's sunrise/sunset tile.
struct SunEarthView: View {
    let location: CLLocation

    private var lat: Double { location.coordinate.latitude }
    private var lon: Double { location.coordinate.longitude }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            content(now: ctx.date)
        }
        .padding(16)
        .frame(width: 400)
    }

    private func content(now: Date) -> some View {
        let today = Solar.crossing(now, lat: lat, lon: lon, altitude: -0.833)
        let yesterday = Solar.crossing(now.addingTimeInterval(-86_400), lat: lat, lon: lon, altitude: -0.833)
        let civil = Solar.crossing(now, lat: lat, lon: lon, altitude: -6)
        let golden = Solar.crossing(now, lat: lat, lon: lon, altitude: 6)
        let elev = Solar.elevation(now, lat: lat, lon: lon)

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("DAY & NIGHT").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    Text(headline(now: now, today: today)).font(.title3.weight(.semibold))
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Sun \(elev >= 0 ? "+" : "")\(Int(elev.rounded()))°").font(.callout.weight(.semibold)).monospacedDigit()
                    Text(phase(elev)).font(.caption).foregroundStyle(.secondary)
                }
            }

            map(now: now)

            if let t = today {
                let length = t.set.timeIntervalSince(t.rise)
                let change = yesterday.map { length - $0.set.timeIntervalSince($0.rise) }
                Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                    GridRow {
                        cell("sunrise.fill", "Sunrise", time(t.rise), civil.map { "First light \(time($0.rise))" })
                        cell("sunset.fill", "Sunset", time(t.set), civil.map { "Last light \(time($0.set))" })
                    }
                    GridRow {
                        cell("clock", "Daylight", duration(length),
                             change.map { "\($0 >= 0 ? "+" : "−")\(Int(abs($0) / 60)) min \(Int(abs($0).truncatingRemainder(dividingBy: 60))) s vs yesterday" })
                        cell("sun.max.fill", "Solar noon", time(Solar.noon(now, lon: lon)),
                             golden.map { "Golden hour \(time($0.set))" })
                    }
                }
            } else {
                Text(elev > 0 ? "The Sun doesn't set today." : "The Sun doesn't rise today.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private func map(now: Date) -> some View {
        let sun = Solar.subsolar(now)
        return GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            // x for a longitude on a map centred on our longitude.
            let x: (Double) -> CGFloat = { l in
                var d = l - lon
                d = (d + 540).truncatingRemainder(dividingBy: 360) - 180
                return CGFloat((d + 180) / 360) * w
            }
            let y: (Double) -> CGFloat = { CGFloat((90 - $0) / 180) * h }
            ZStack(alignment: .topLeading) {
                if let img = DayNightRenderer.render(at: now, centerLon: lon) {
                    Image(decorative: img, scale: 1).resizable().interpolation(.high)
                }
                // The Sun, overhead.
                Circle()
                    .fill(RadialGradient(colors: [.white, Color(red: 1, green: 0.85, blue: 0.4), .orange.opacity(0)],
                                         center: .center, startRadius: 0, endRadius: 13))
                    .frame(width: 26, height: 26)
                    .position(x: x(sun.longitude), y: y(sun.latitude))
                    .help("Sun overhead")
                // You.
                ZStack {
                    Circle().fill(Color.blue.opacity(0.35)).frame(width: 16, height: 16)
                    Circle().fill(.white).frame(width: 8, height: 8)
                    Circle().fill(Color.blue).frame(width: 5, height: 5)
                }
                .position(x: x(lon), y: y(lat))
            }
        }
        .aspectRatio(2, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.12)))
    }

    private func headline(now: Date, today: (rise: Date, set: Date)?) -> String {
        guard let t = today else { return "—" }
        if now < t.rise { return "Sunrise in \(countdown(t.rise.timeIntervalSince(now)))" }
        if now < t.set { return "Sunset in \(countdown(t.set.timeIntervalSince(now)))" }
        if let next = Solar.crossing(now.addingTimeInterval(86_400), lat: lat, lon: lon, altitude: -0.833) {
            return "Sunrise in \(countdown(next.rise.timeIntervalSince(now)))"
        }
        return "Night"
    }

    private func phase(_ e: Double) -> String {
        switch e {
        case 6...: return "Daylight"
        case 0..<6: return "Golden hour"
        case -6..<0: return "Civil twilight"
        case -12 ..< -6: return "Nautical twilight"
        case -18 ..< -12: return "Astronomical twilight"
        default: return "Night"
        }
    }

    private func cell(_ icon: String, _ title: String, _ value: String, _ sub: String?) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon).symbolRenderingMode(.multicolor).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text(value).font(.callout.weight(.medium)).monospacedDigit()
                if let sub { Text(sub).font(.caption2).foregroundStyle(.secondary).monospacedDigit() }
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
    }

    private func time(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }
    private func duration(_ s: TimeInterval) -> String { "\(Int(s) / 3600)h \(Int(s) % 3600 / 60)m" }
    private func countdown(_ s: TimeInterval) -> String {
        let m = Int(s / 60)
        return m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(m)m"
    }
}
