import SwiftUI

/// Popover opened from the moon on the Tides tab: the current phase, upcoming
/// phases, and diagrams of how phases happen and why they set spring and neap tides.
struct MoonInfoView: View {
    let phase: MoonPhase
    var southern = false

    private let gold = Color(red: 1.0, green: 0.78, blue: 0.35)
    private let sea = Color(red: 0.2, green: 0.6, blue: 0.95)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                upcoming
                section("How moon phases work") {
                    OrbitDiagram(current: phase, southern: southern, gold: gold)
                        .frame(height: 300)
                    para("The Moon is always half lit by the Sun. Its phase is how much of that lit half faces Earth. Over a **\(String(format: "%.1f", MoonPhase.monthLength))-day** synodic month it goes from new (lit side facing away from us) through first quarter, full (lit side facing us) and last quarter, then back to new.")
                    para("Each night the Moon rises about **50 minutes later** than the night before, because it moves about 12° further along its orbit every day.")
                }
                section("Why the Moon drives the tides") {
                    BulgeDiagram(sea: sea)
                        .frame(height: 150)
                    para("The Moon pulls hardest on the ocean nearest to it and least on the far side. That difference stretches the oceans into **two bulges**, one facing the Moon and one opposite. As Earth turns beneath them, most coasts get two high and two low tides a day.")
                    para("A tidal day lasts **24 h 50 min**, the same delay as moonrise. That's why high tide comes about 50 minutes later each day.")
                }
                section("Spring and neap tides") {
                    HStack(spacing: 10) {
                        AlignmentDiagram(spring: true, gold: gold, sea: sea)
                        AlignmentDiagram(spring: false, gold: gold, sea: sea)
                    }
                    .frame(height: 140)
                    para("The Sun raises bulges too, a bit under half the size of the Moon's. At **new and full moon** the Sun, Earth and Moon line up and the bulges add up. These are **spring tides**: higher highs, lower lows and strong currents. At the **quarter moons** they pull at right angles and partly cancel. These are **neap tides**, with a small range.")
                    para("Spring tides usually peak **1–2 days after** the new or full moon, because the oceans take time to respond.")
                    TideCycleBar(phase: phase, gold: gold, sea: sea)
                }
                section("King tides") {
                    para("The Moon's orbit is an ellipse. When a new or full moon falls near **perigee** (the closest point, often called a supermoon), its tidal pull is up to about 18% stronger than average. Near the winter solstice, when Earth is also closest to the Sun, this gives the year's biggest **king tides**. In Southern California these are the very low afternoon and evening minus tides of winter, ideal for tidepooling.")
                }
            }
            .padding(16)
        }
        .frame(width: 380, height: 560)
    }

    // MARK: Pieces

    private var header: some View {
        HStack(spacing: 14) {
            MoonView(phase: phase, southern: southern).frame(width: 72, height: 72)
            VStack(alignment: .leading, spacing: 3) {
                Text(phase.name).font(.title3.weight(.semibold))
                Text("\(Int((phase.illumination * 100).rounded()))% illuminated · day \(String(format: "%.1f", phase.age)) of \(String(format: "%.1f", MoonPhase.monthLength))")
                    .font(.callout).foregroundStyle(.secondary).monospacedDigit()
                Label(tideState.text, systemImage: tideState.spring ? "water.waves" : "water.waves.slash")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(tideState.spring ? sea : .secondary)
            }
        }
    }

    /// Days since the most recent new or full moon, and what that means for the range.
    private var tideState: (text: String, spring: Bool) {
        let half = MoonPhase.monthLength / 2
        let since = phase.age.truncatingRemainder(dividingBy: half)       // 0…14.8
        let lag = since - 1.5                                             // spring peak ~1.5 days after
        let fromSpring = min(abs(lag), half - abs(lag))
        if fromSpring < 2.5 { return ("Spring tides: big range", true) }
        if fromSpring > half / 2 - 2 { return ("Neap tides: small range", false) }
        return (since < half / 2 ? "Range shrinking toward neap" : "Range growing toward spring", since >= half / 2)
    }

    private var upcoming: some View {
        let items: [(String, Double)] = [("New", 0), ("First Qtr", 0.25), ("Full", 0.5), ("Last Qtr", 0.75)]
        let dated = items.map { ($0.0, $0.1, MoonPhase.nextDate(of: $0.1)) }.sorted { $0.2 < $1.2 }
        return HStack(spacing: 6) {
            ForEach(dated, id: \.0) { name, f, date in
                VStack(spacing: 4) {
                    MoonView(phase: MoonPhase(fraction: f == 0 ? 0.001 : f), southern: southern)
                        .frame(width: 26, height: 26)
                        .overlay(Circle().stroke(Color.secondary.opacity(f == 0 ? 0.5 : 0), lineWidth: 0.5))
                    Text(name).font(.caption.weight(.semibold))
                    Text(date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                        .font(.caption2).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
            }
        }
    }

    private func section<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
    }

    private func para(_ s: LocalizedStringKey) -> some View {
        Text(s).font(.callout).fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Diagrams

/// Top-down view: sunlight from the left, Earth in the middle, the Moon at eight
/// points in its orbit (lit on the sunward side), and outside each one how it
/// looks from Earth.
private struct OrbitDiagram: View {
    let current: MoonPhase
    let southern: Bool
    let gold: Color

    private let fractions: [Double] = (0..<8).map { Double($0) / 8 }

    /// Moon position for a phase fraction: new moon on the Sun's side, moving
    /// counter-clockwise (as seen from above the north pole).
    private func point(_ f: Double, radius: CGFloat, in size: CGSize) -> CGPoint {
        let a = Double.pi + 2 * .pi * f
        return CGPoint(x: size.width / 2 + 18 + radius * CGFloat(cos(a)),
                       y: size.height / 2 - radius * CGFloat(sin(a)))
    }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let orbitR = min(size.height / 2 - 86, 66.0)
            let outerR = orbitR + 44
            ZStack {
                Canvas { ctx, size in
                    let c = CGPoint(x: size.width / 2 + 18, y: size.height / 2)
                    // Sunlight from the left.
                    ctx.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 8), with: .linearGradient(
                        Gradient(stops: [.init(color: gold.opacity(0.26), location: 0),
                                         .init(color: gold.opacity(0.10), location: 0.5),
                                         .init(color: gold.opacity(0.0), location: 1)]),
                        startPoint: .zero, endPoint: CGPoint(x: size.width * 0.7, y: 0)))
                    for i in 0..<5 {
                        let y = size.height * (0.18 + 0.16 * CGFloat(i))
                        var ray = Path()
                        ray.move(to: CGPoint(x: 6, y: y)); ray.addLine(to: CGPoint(x: 30, y: y))
                        ray.move(to: CGPoint(x: 25, y: y - 3)); ray.addLine(to: CGPoint(x: 30, y: y)); ray.addLine(to: CGPoint(x: 25, y: y + 3))
                        ctx.stroke(ray, with: .color(gold.opacity(0.8)), lineWidth: 1.2)
                    }
                    // Orbit.
                    ctx.stroke(Path(ellipseIn: CGRect(x: c.x - orbitR, y: c.y - orbitR, width: orbitR * 2, height: orbitR * 2)),
                               with: .color(.secondary.opacity(0.45)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    // Direction arrow on the orbit (counter-clockwise).
                    let a0 = Double.pi * 1.12, a1 = Double.pi * 1.2
                    var arc = Path()
                    arc.addArc(center: c, radius: orbitR, startAngle: .radians(-a0), endAngle: .radians(-a1), clockwise: true)
                    ctx.stroke(arc, with: .color(.secondary), lineWidth: 1.5)
                    let tip = CGPoint(x: c.x + orbitR * CGFloat(cos(a1)), y: c.y - orbitR * CGFloat(sin(a1)))
                    var head = Path()
                    head.move(to: CGPoint(x: tip.x - 5, y: tip.y - 2)); head.addLine(to: tip); head.addLine(to: CGPoint(x: tip.x - 1, y: tip.y - 6))
                    ctx.stroke(head, with: .color(.secondary), lineWidth: 1.5)
                    // Earth: day side toward the Sun.
                    let er: CGFloat = 13
                    let earth = CGRect(x: c.x - er, y: c.y - er, width: er * 2, height: er * 2)
                    ctx.fill(Path(ellipseIn: earth), with: .color(Color(red: 0.2, green: 0.5, blue: 0.9)))
                    ctx.fill(halfDisc(center: c, r: er), with: .color(.black.opacity(0.55)))
                    // Moons in orbit, lit on the left.
                    for f in fractions {
                        let p = point(f, radius: orbitR, in: size)
                        let mr: CGFloat = 6
                        ctx.fill(Path(ellipseIn: CGRect(x: p.x - mr, y: p.y - mr, width: mr * 2, height: mr * 2)), with: .color(Color(white: 0.9)))
                        ctx.fill(halfDisc(center: p, r: mr), with: .color(Color(white: 0.18)))
                    }
                    // Current position.
                    let p = point(current.fraction, radius: orbitR, in: size)
                    ctx.stroke(Path(ellipseIn: CGRect(x: p.x - 10, y: p.y - 10, width: 20, height: 20)), with: .color(gold), lineWidth: 2)
                }

                Text("Sun").font(.caption2.weight(.semibold)).foregroundStyle(gold)
                    .position(x: 18, y: 12)
                Text("Earth").font(.caption2).foregroundStyle(.secondary)
                    .position(x: size.width / 2 + 18, y: size.height / 2 + 24)

                // How each looks from Earth.
                ForEach(fractions, id: \.self) { f in
                    let p = point(f, radius: outerR, in: size)
                    MoonView(phase: MoonPhase(fraction: max(f, 0.001)), southern: southern)
                        .frame(width: 22, height: 22)
                        .overlay(Circle().stroke(Color.secondary.opacity(f == 0 ? 0.6 : 0), lineWidth: 0.5))
                        .position(p)
                    // Labels sit on the outside: above the top moons, below the rest.
                    Text(label(f)).font(.system(size: 9)).foregroundStyle(.secondary)
                        .fixedSize()
                        .position(x: p.x, y: p.y + (p.y < size.height / 2 - 1 ? -19 : 19))
                }
            }
        }
    }

    private func label(_ f: Double) -> String {
        ["New", "Waxing cres.", "First qtr", "Waxing gib.", "Full", "Waning gib.", "Last qtr", "Waning cres."][Int((f * 8).rounded()) % 8]
    }

    /// Right half of a disc (the side facing away from the Sun).
    private func halfDisc(center c: CGPoint, r: CGFloat) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: c.x, y: c.y - r))
        p.addArc(center: c, radius: r, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
        p.closeSubpath()
        return p
    }
}

/// Earth with the Moon's two tidal bulges (exaggerated a lot).
private struct BulgeDiagram: View {
    let sea: Color

    var body: some View {
        Canvas { ctx, size in
            let c = CGPoint(x: size.width * 0.34, y: size.height / 2)
            let r: CGFloat = 34
            // Water envelope stretched toward the Moon.
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - r * 1.5, y: c.y - r * 1.08, width: r * 3, height: r * 2.16)),
                     with: .color(sea.opacity(0.55)))
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                     with: .color(Color(red: 0.35, green: 0.55, blue: 0.35)))
            // Gravity arrows: stronger near side, weaker far side.
            let mx = size.width * 0.88
            for (x, len) in [(c.x - r * 1.25, 10.0), (c.x, 18.0), (c.x + r * 1.25, 28.0)] as [(CGFloat, CGFloat)] {
                let y = c.y - r * 1.08 - 12
                var a = Path()
                a.move(to: CGPoint(x: x - len / 2, y: y)); a.addLine(to: CGPoint(x: x + len / 2, y: y))
                a.move(to: CGPoint(x: x + len / 2 - 4, y: y - 3)); a.addLine(to: CGPoint(x: x + len / 2, y: y)); a.addLine(to: CGPoint(x: x + len / 2 - 4, y: y + 3))
                ctx.stroke(a, with: .color(.secondary), lineWidth: 1.4)
            }
            // Moon.
            let mr: CGFloat = 11
            ctx.fill(Path(ellipseIn: CGRect(x: mx - mr, y: c.y - mr, width: mr * 2, height: mr * 2)), with: .color(Color(white: 0.85)))
            var line = Path(); line.move(to: CGPoint(x: c.x + r * 1.55, y: c.y)); line.addLine(to: CGPoint(x: mx - mr - 4, y: c.y))
            ctx.stroke(line, with: .color(.secondary.opacity(0.5)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))

            ctx.draw(Text("High").font(.caption2.weight(.semibold)).foregroundColor(sea), at: CGPoint(x: c.x + r * 1.5 + 4, y: c.y - 12), anchor: .leading)
            ctx.draw(Text("High").font(.caption2.weight(.semibold)).foregroundColor(sea), at: CGPoint(x: c.x - r * 1.5 - 4, y: c.y - 12), anchor: .trailing)
            ctx.draw(Text("Low").font(.caption2).foregroundColor(.white.opacity(0.85)), at: CGPoint(x: c.x, y: c.y - r + 4), anchor: .top)
            ctx.draw(Text("Low").font(.caption2).foregroundColor(.secondary), at: CGPoint(x: c.x, y: c.y + r * 1.08 + 3), anchor: .top)
            ctx.draw(Text("Moon").font(.caption2).foregroundColor(.secondary), at: CGPoint(x: mx, y: c.y + mr + 3), anchor: .top)
            ctx.draw(Text("Moon's pull").font(.caption2).foregroundColor(.secondary), at: CGPoint(x: c.x + r * 1.25 + 18, y: c.y - r * 1.08 - 12), anchor: .leading)
        }
    }
}

/// Sun–Earth–Moon arrangement for spring (aligned) or neap (right angle) tides.
private struct AlignmentDiagram: View {
    let spring: Bool
    let gold: Color
    let sea: Color

    var body: some View {
        VStack(spacing: 4) {
            Canvas { ctx, size in
                let c = CGPoint(x: size.width * 0.55, y: size.height / 2 + (spring ? 0 : 10))
                let r: CGFloat = 16
                // Sun at the left edge.
                let sun = CGRect(x: -22, y: c.y - 26, width: 44, height: 52)
                ctx.fill(Path(ellipseIn: sun), with: .radialGradient(Gradient(colors: [gold, gold.opacity(0.0)]),
                                                                      center: CGPoint(x: 0, y: c.y), startRadius: 6, endRadius: 30))
                // Water: aligned → long horizontal bulge; neap → Moon's bulge (vertical) minus the Sun's.
                let water = spring
                    ? CGRect(x: c.x - r * 1.75, y: c.y - r * 1.0, width: r * 3.5, height: r * 2.0)
                    : CGRect(x: c.x - r * 1.15, y: c.y - r * 1.42, width: r * 2.3, height: r * 2.84)
                ctx.fill(Path(ellipseIn: water), with: .color(sea.opacity(0.55)))
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                         with: .color(Color(red: 0.35, green: 0.55, blue: 0.35)))
                // Moon: new (between) and full (behind) for spring; first quarter for neap.
                let mr: CGFloat = 6
                let moons: [CGPoint] = spring
                    ? [CGPoint(x: c.x - r * 2.7, y: c.y), CGPoint(x: c.x + r * 2.7, y: c.y)]
                    : [CGPoint(x: c.x, y: c.y - r * 2.55)]
                for (i, m) in moons.enumerated() {
                    ctx.fill(Path(ellipseIn: CGRect(x: m.x - mr, y: m.y - mr, width: mr * 2, height: mr * 2)),
                             with: .color(Color(white: spring && i == 1 ? 0.9 : 0.8).opacity(spring ? 0.9 : 1)))
                }
                if spring {
                    ctx.draw(Text("New").font(.system(size: 9)).foregroundColor(.secondary), at: CGPoint(x: moons[0].x, y: c.y + 10), anchor: .top)
                    ctx.draw(Text("or Full").font(.system(size: 9)).foregroundColor(.secondary), at: CGPoint(x: moons[1].x, y: c.y + 10), anchor: .top)
                } else {
                    ctx.draw(Text("Quarter").font(.system(size: 9)).foregroundColor(.secondary), at: CGPoint(x: c.x + 10, y: c.y - r * 2.55), anchor: .leading)
                }
            }
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
            Text(spring ? "Spring tide: pulls add up" : "Neap tide: pulls partly cancel")
                .font(.caption.weight(.medium))
                .foregroundStyle(spring ? sea : .secondary)
        }
    }
}

/// One lunar month as a strip: spring zones shaded, phase icons, and a marker for today.
private struct TideCycleBar: View {
    let phase: MoonPhase
    let gold: Color
    let sea: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geo in
                let w = geo.size.width
                let lag = 1.5 / MoonPhase.monthLength      // spring peak after new/full
                let span = 2.5 / MoonPhase.monthLength
                ZStack(alignment: .topLeading) {
                    Capsule().fill(Color.primary.opacity(0.08)).frame(height: 14).offset(y: 6)
                    ForEach([0.0, 0.5, 1.0], id: \.self) { c in
                        let lo = max(0, c + lag - span), hi = min(1, c + lag + span)
                        if hi > lo {
                            RoundedRectangle(cornerRadius: 4).fill(sea.opacity(0.45))
                                .frame(width: w * (hi - lo), height: 14)
                                .offset(x: w * lo, y: 6)
                        }
                    }
                    ForEach([0.0, 0.25, 0.5, 0.75, 1.0], id: \.self) { f in
                        MoonView(phase: MoonPhase(fraction: f == 0 || f == 1 ? 0.001 : f))
                            .frame(width: 14, height: 14)
                            .overlay(Circle().stroke(Color.secondary.opacity(f == 0 || f == 1 ? 0.6 : 0), lineWidth: 0.5))
                            .position(x: min(max(w * f, 7), w - 7), y: 13)
                    }
                    // Today.
                    Triangle().fill(gold).frame(width: 9, height: 6)
                        .position(x: w * phase.fraction, y: 25)
                    Text("Now").font(.system(size: 9, weight: .semibold)).foregroundStyle(gold)
                        .fixedSize()
                        .position(x: min(max(w * phase.fraction, 12), w - 12), y: 34)
                }
            }
            .frame(height: 40)
            HStack(spacing: 10) {
                HStack(spacing: 4) { RoundedRectangle(cornerRadius: 2).fill(sea.opacity(0.45)).frame(width: 12, height: 8); Text("Spring tides") }
                HStack(spacing: 4) { RoundedRectangle(cornerRadius: 2).fill(Color.primary.opacity(0.08)).frame(width: 12, height: 8); Text("Neap tides around quarters") }
            }
            .font(.caption2).foregroundStyle(.secondary)
        }
    }
}

private struct Triangle: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}
