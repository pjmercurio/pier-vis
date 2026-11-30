import AppKit

/// A pier silhouette: lamp post and railing on the left, a gabled pier house with
/// windows on the right, a deck on braced pilings, and a wave line at the water.
/// Drawn directly at menubar scale in a 20×13 box (y pointing down), with strokes
/// thick enough to survive at 13 pt.
enum PierIcon {
    static let box = CGSize(width: 20, height: 13)

    /// Template image (tints like a system symbol) when `color` is nil.
    static func image(height: CGFloat, color: NSColor?) -> NSImage {
        let scale = height / box.height
        let size = NSSize(width: box.width * scale, height: height)
        let img = NSImage(size: size, flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.scaleBy(x: scale, y: scale)
            draw(in: ctx, color: (color ?? .black).cgColor)
            return true
        }
        img.isTemplate = color == nil
        img.accessibilityDescription = "Pier visibility"
        return img
    }

    static func draw(in ctx: CGContext, color: CGColor) {
        ctx.setFillColor(color)
        ctx.setStrokeColor(color)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        // Lamp: pole, hooked arm and a dome shade.
        ctx.fill(CGRect(x: 5.2, y: 1.8, width: 1.0, height: 4.8))
        ctx.setLineWidth(1.0)
        ctx.addArc(center: CGPoint(x: 4.2, y: 1.9), radius: 1.5, startAngle: 0, endAngle: .pi, clockwise: true)
        ctx.strokePath()
        let shade = CGMutablePath()
        shade.move(to: CGPoint(x: 1.3, y: 3.6))
        shade.addCurve(to: CGPoint(x: 4.1, y: 3.6), control1: CGPoint(x: 1.5, y: 2.0), control2: CGPoint(x: 3.9, y: 2.0))
        shade.closeSubpath()
        ctx.addPath(shade)
        ctx.fillPath()

        // Left railing: top rail and posts.
        ctx.fill(CGRect(x: 0, y: 4.0, width: 9.2, height: 0.9))
        for x in [0.3, 2.6] { ctx.fill(CGRect(x: x, y: 4.0, width: 0.8, height: 2.6)) }

        // Pier house: gabled roof with eaves, body with a band of windows.
        let roof = CGMutablePath()
        roof.move(to: CGPoint(x: 7.9, y: 3.6))
        roof.addLine(to: CGPoint(x: 13.7, y: 0.4))
        roof.addLine(to: CGPoint(x: 19.5, y: 3.6))
        roof.addLine(to: CGPoint(x: 19.5, y: 4.0))
        roof.addLine(to: CGPoint(x: 7.9, y: 4.0))
        roof.closeSubpath()
        ctx.addPath(roof)
        ctx.fillPath()
        ctx.fill(CGRect(x: 8.9, y: 3.8, width: 9.6, height: 2.9))
        ctx.setBlendMode(.clear)
        for x in [10.3, 12.7, 15.1] { ctx.fill(CGRect(x: x, y: 4.5, width: 1.8, height: 1.2)) }
        ctx.setBlendMode(.normal)

        // Right railing beside the house.
        ctx.fill(CGRect(x: 18.4, y: 4.4, width: 1.5, height: 0.8))
        ctx.fill(CGRect(x: 19.1, y: 4.4, width: 0.8, height: 2.3))

        // Deck.
        ctx.fill(CGRect(x: 0, y: 6.5, width: 20, height: 1.3))

        // Pilings with diagonal braces up to the deck.
        // (fill(rect) clears the current path, so pilings and braces are separate passes.)
        let pilings = [2.6, 10.0, 17.4]
        for x in pilings { ctx.fill(CGRect(x: x - 0.7, y: 7.6, width: 1.4, height: 4.4)) }
        ctx.setLineWidth(0.8)
        for x in pilings {
            ctx.move(to: CGPoint(x: x - 2.4, y: 7.7)); ctx.addLine(to: CGPoint(x: x, y: 9.7))
            ctx.move(to: CGPoint(x: x + 2.4, y: 7.7)); ctx.addLine(to: CGPoint(x: x, y: 9.7))
        }
        ctx.strokePath()

        // Water line.
        let wave = CGMutablePath()
        wave.move(to: CGPoint(x: 0.4, y: 12))
        for i in 0..<4 {
            let x = 0.4 + Double(i) * 4.8
            wave.addCurve(to: CGPoint(x: x + 4.8, y: 12),
                          control1: CGPoint(x: x + 1.6, y: 10.9), control2: CGPoint(x: x + 3.2, y: 13.1))
        }
        ctx.setLineWidth(1.1)
        ctx.addPath(wave)
        ctx.strokePath()
    }
}
