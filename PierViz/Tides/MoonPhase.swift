import SwiftUI

/// Moon phase from the mean synodic month, anchored to a known new moon. Good to
/// within about half a day, plenty for a picture and a phase name.
struct MoonPhase {
    /// 0 = new, 0.25 = first quarter, 0.5 = full, 0.75 = last quarter.
    let fraction: Double

    private static let synodicMonth = 29.530588853
    private static let referenceNewMoon = Date(timeIntervalSince1970: 947_182_440)   // 2000-01-06 18:14 UTC

    init(date: Date = Date()) {
        let days = date.timeIntervalSince(Self.referenceNewMoon) / 86_400
        let f = (days / Self.synodicMonth).truncatingRemainder(dividingBy: 1)
        fraction = f < 0 ? f + 1 : f
    }

    init(fraction: Double) { self.fraction = fraction }

    /// The moment of this phase's fraction is next reached after `date`
    /// (e.g. 0.5 → next full moon).
    static func nextDate(of target: Double, after date: Date = Date()) -> Date {
        let now = MoonPhase(date: date).fraction
        var ahead = target - now
        if ahead <= 0 { ahead += 1 }
        return date.addingTimeInterval(ahead * synodicMonth * 86_400)
    }

    static var monthLength: Double { synodicMonth }

    /// Lit fraction of the disc, 0…1.
    var illumination: Double { (1 - cos(2 * .pi * fraction)) / 2 }
    var age: Double { fraction * Self.synodicMonth }
    var isWaxing: Bool { fraction < 0.5 }

    var name: String {
        switch fraction {
        case ..<0.0339: return "New Moon"
        case ..<0.216: return "Waxing Crescent"
        case ..<0.284: return "First Quarter"
        case ..<0.466: return "Waxing Gibbous"
        case ..<0.534: return "Full Moon"
        case ..<0.716: return "Waning Gibbous"
        case ..<0.784: return "Last Quarter"
        case ..<0.966: return "Waning Crescent"
        default: return "New Moon"
        }
    }

    /// Next full or new moon (whichever comes first) — spring tides follow them.
    var nextMajor: (name: String, date: Date) {
        let toFull = (0.5 - fraction + (fraction >= 0.5 ? 1 : 0)) * Self.synodicMonth
        let toNew = (1 - fraction) * Self.synodicMonth
        return toFull < toNew
            ? ("Full moon", Date().addingTimeInterval(toFull * 86_400))
            : ("New moon", Date().addingTimeInterval(toNew * 86_400))
    }
}

/// The full-moon photo (Assets: Moon, north up) shaded for the current phase: a
/// soft terminator, a little earthshine on the dark side, and gentle limb
/// darkening. As seen from the northern hemisphere unless `southern` is set,
/// which turns it upside down.
struct MoonView: View {
    let phase: MoonPhase
    var southern = false

    private static let photo = Image("Moon")

    var body: some View {
        Canvas { ctx, size in Self.draw(in: &ctx, size: size, phase: phase) }
            .rotationEffect(.degrees(southern ? 180 : 0))
            // Faint glow around the lit disc.
            .shadow(color: .white.opacity(0.10 + 0.15 * phase.illumination), radius: 6)
            .accessibilityLabel("\(phase.name), \(Int((phase.illumination * 100).rounded()))% illuminated")
    }

    // Coordinates are in moon radii, origin at the centre, y down.
    private struct Frame {
        let c: CGPoint
        let r: CGFloat
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: c.x + x * r, y: c.y + y * r) }
    }

    private static func draw(in ctx: inout GraphicsContext, size: CGSize, phase: MoonPhase) {
        let d: CGFloat = min(size.width, size.height)
        let f = Frame(c: CGPoint(x: size.width / 2, y: size.height / 2), r: d / 2)
        let rect = CGRect(x: f.c.x - f.r, y: f.c.y - f.r, width: d, height: d)
        ctx.clip(to: Path(ellipseIn: rect))

        ctx.draw(photo, in: rect)

        // Limb darkening.
        ctx.fill(Path(ellipseIn: rect), with: .radialGradient(
            Gradient(colors: [.clear, .clear, .black.opacity(0.28)]),
            center: f.c, startRadius: 0, endRadius: f.r))

        // Night side: nearly black with a trace of earthshine, soft-edged terminator.
        var night = ctx
        night.addFilter(.blur(radius: f.r * 0.05))
        night.fill(shadowPath(f, phase: phase), with: .color(Color(red: 0.03, green: 0.035, blue: 0.06).opacity(0.9)))
    }

    private static func shadowPath(_ f: Frame, phase: MoonPhase) -> Path {
        let e = CGFloat(cos(2 * .pi * phase.fraction))
        let side: CGFloat = phase.isWaxing ? -1 : 1      // which limb is dark
        let steps = 48
        var path = Path()
        // Dark limb, top → bottom, drawn outside the disc so the blur can't light its edge.
        for i in 0...steps {
            let y = 1.25 * (-1 + 2 * CGFloat(i) / CGFloat(steps))
            let w = (1.5625 - y * y).squareRoot()
            let pt = f.p(side * w, y)
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        // Terminator, bottom → top.
        for i in stride(from: steps, through: 0, by: -1) {
            let y = -1 + 2 * CGFloat(i) / CGFloat(steps)
            let w = (1 - y * y).squareRoot()
            path.addLine(to: f.p(-side * e * w, y))
        }
        path.closeSubpath()
        return path
    }
}
