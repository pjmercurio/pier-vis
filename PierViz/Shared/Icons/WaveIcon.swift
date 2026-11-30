import AppKit

/// A breaking wave: a solid crest whose lip hooks down over a C-shaped hollow and
/// trails off to a sharp point on the right, with a single tapered wave band
/// underneath. Coordinates are traced in a 545×320 box (y pointing down) and scaled
/// to fit; the result is a template image so it tints like a system symbol.
enum WaveIcon {
    static let box = CGRect(x: 50, y: 135, width: 545, height: 320)
    static var aspect: CGFloat { box.width / box.height }

    static func bodyPath() -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 85, y: 378))                       // bottom-left point
        p.addCurve(to: CGPoint(x: 230, y: 170), control1: CGPoint(x: 100, y: 300), control2: CGPoint(x: 150, y: 210))
        p.addCurve(to: CGPoint(x: 395, y: 185), control1: CGPoint(x: 290, y: 140), control2: CGPoint(x: 360, y: 140))
        p.addCurve(to: CGPoint(x: 398, y: 247), control1: CGPoint(x: 412, y: 205), control2: CGPoint(x: 412, y: 232)) // lip tip
        p.addCurve(to: CGPoint(x: 300, y: 240), control1: CGPoint(x: 378, y: 222), control2: CGPoint(x: 330, y: 214))
        p.addCurve(to: CGPoint(x: 335, y: 302), control1: CGPoint(x: 274, y: 262), control2: CGPoint(x: 290, y: 292))
        p.addCurve(to: CGPoint(x: 590, y: 280), control1: CGPoint(x: 420, y: 322), control2: CGPoint(x: 520, y: 310)) // right point
        p.addCurve(to: CGPoint(x: 390, y: 376), control1: CGPoint(x: 532, y: 330), control2: CGPoint(x: 462, y: 374))
        p.addCurve(to: CGPoint(x: 210, y: 350), control1: CGPoint(x: 320, y: 378), control2: CGPoint(x: 272, y: 346))
        p.addCurve(to: CGPoint(x: 85, y: 378), control1: CGPoint(x: 150, y: 353), control2: CGPoint(x: 110, y: 364))
        p.closeSubpath()
        return p
    }

    static func bandPath() -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 56, y: 448))                       // left point
        p.addCurve(to: CGPoint(x: 210, y: 382), control1: CGPoint(x: 100, y: 410), control2: CGPoint(x: 150, y: 385))
        p.addCurve(to: CGPoint(x: 400, y: 408), control1: CGPoint(x: 280, y: 378), control2: CGPoint(x: 330, y: 410))
        p.addCurve(to: CGPoint(x: 550, y: 370), control1: CGPoint(x: 460, y: 406), control2: CGPoint(x: 512, y: 390)) // right point
        p.addCurve(to: CGPoint(x: 400, y: 442), control1: CGPoint(x: 522, y: 410), control2: CGPoint(x: 470, y: 440))
        p.addCurve(to: CGPoint(x: 215, y: 418), control1: CGPoint(x: 330, y: 444), control2: CGPoint(x: 280, y: 418))
        p.addCurve(to: CGPoint(x: 56, y: 448), control1: CGPoint(x: 150, y: 418), control2: CGPoint(x: 100, y: 430))
        p.closeSubpath()
        return p
    }

    /// Draws the icon scaled to fill `size` (y-down context).
    static func draw(in ctx: CGContext, size: CGSize) {
        let s = min(size.width / box.width, size.height / box.height)
        ctx.saveGState()
        ctx.translateBy(x: (size.width - box.width * s) / 2, y: (size.height - box.height * s) / 2)
        ctx.scaleBy(x: s, y: s)
        ctx.translateBy(x: -box.minX, y: -box.minY)
        ctx.setFillColor(NSColor.black.cgColor)
        ctx.addPath(bodyPath())
        ctx.addPath(bandPath())
        ctx.fillPath()
        ctx.restoreGState()
    }

    /// Template image `height` points tall, width set by the icon's aspect ratio.
    static func image(height: CGFloat = 13) -> NSImage {
        let size = NSSize(width: (height * aspect).rounded(), height: height)
        let img = NSImage(size: size, flipped: true) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            draw(in: ctx, size: rect.size)
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = "Tides"
        return img
    }
}
