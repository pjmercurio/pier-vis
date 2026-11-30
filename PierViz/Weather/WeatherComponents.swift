import Charts
import SwiftUI

struct Tile: View {
    let icon: String
    let value: String
    let label: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .symbolRenderingMode(.hierarchical)
                .font(.body)
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(value).font(.callout.weight(.semibold)).monospacedDigit()
                Text(label).font(.caption).foregroundStyle(.white.opacity(0.75))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .glass(radius: 12)
    }
}

/// Apple Weather–style range bar: where this day's low–high sits within the week.
struct TempRangeBar: View {
    let lo, hi, weekLo, weekHi: Double
    var current: Double?

    var body: some View {
        GeometryReader { geo in
            let span = max(weekHi - weekLo, 0.1)
            let x0 = (lo - weekLo) / span * geo.size.width
            let x1 = (hi - weekLo) / span * geo.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.18))
                Capsule()
                    .fill(LinearGradient(colors: [color(lo), color(hi)], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(x1 - x0, 5))
                    .offset(x: x0)
                if let current {
                    Circle()
                        .fill(.white)
                        .overlay(Circle().stroke(Color.black.opacity(0.25), lineWidth: 0.5))
                        .frame(width: 6, height: 6)
                        .offset(x: min(max((current - weekLo) / span * geo.size.width - 3, x0), x1 - 6))
                }
            }
            .frame(height: 5)
            .frame(maxHeight: .infinity)
        }
        .frame(height: 16)
    }

    /// Cool-to-warm colour for a temperature in °C.
    private func color(_ c: Double) -> Color {
        switch c {
        case ..<0: return Color(red: 0.45, green: 0.6, blue: 1.0)
        case ..<10: return Color(red: 0.35, green: 0.78, blue: 0.98)
        case ..<18: return Color(red: 0.35, green: 0.85, blue: 0.63)
        case ..<24: return Color(red: 0.98, green: 0.8, blue: 0.25)
        case ..<30: return Color(red: 0.99, green: 0.6, blue: 0.2)
        default: return Color(red: 0.95, green: 0.35, blue: 0.25)
        }
    }
}

struct AlertCard: View {
    let alert: WeatherAlert

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill").symbolRenderingMode(.multicolor)
                Text(alert.event).font(.callout.weight(.semibold))
                Spacer()
                if let ends = alert.ends {
                    Text("Until \(ends.formatted(.dateTime.weekday(.abbreviated).hour().minute()))")
                        .font(.caption).foregroundStyle(.white.opacity(0.75))
                }
            }
            Text(alert.description)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.85))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .glass(tint: Color.yellow.opacity(0.14))
    }
}

/// Blue diagonal stripes used for rain in the chart and its legend swatch.
struct RainSwatch: View {
    /// Plain blue diagonal lines (no tinted fill). Drawn into a 2x bitmap with
    /// the line continued past each edge, so tiles join without seams or slivers.
    static let stripes: ImagePaint = {
        let pt = 6, scale = 2
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pt * scale, pixelsHigh: pt * scale,
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = NSSize(width: pt, height: pt)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let s = CGFloat(pt)
        let path = NSBezierPath()
        path.lineWidth = 1.4
        for o in [-s, 0, s] {
            path.move(to: NSPoint(x: o - 1, y: -1))
            path.line(to: NSPoint(x: o + s + 1, y: s + 1))
        }
        NSColor(red: 0.35, green: 0.69, blue: 1, alpha: 0.95).setStroke()
        path.stroke()
        NSGraphicsContext.restoreGraphicsState()
        let img = NSImage(size: rep.size)
        img.addRepresentation(rep)
        return ImagePaint(image: Image(nsImage: img), scale: 1)
    }()

    var body: some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(Self.stripes)
            .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(Color(red: 0.49, green: 0.76, blue: 1), lineWidth: 0.8))
            .frame(width: 16, height: 9)
    }
}
