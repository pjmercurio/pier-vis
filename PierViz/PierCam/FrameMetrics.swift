import AppKit
import WebKit

/// Image statistics for one frame, computed on a small downsampled copy.
///
/// The estimate is based on the colour of the open water. Clear ocean water looks
/// blue; plankton and suspended sediment shift it to green and then brown, which is
/// the basis of the Forel-Ule water-colour scale that oceanographers correlate with
/// Secchi depth. Structure-based measures (edge contrast etc.) proved unreliable
/// here because pilings and kelp right in front of the lens look sharp regardless
/// of how murky the water is.
struct FrameMetrics: CustomStringConvertible {
    let meanLuma: Double
    let hue: Double          // degrees, of the open-water colour
    let saturation: Double
    let blueness: Double     // blue / green of the open water
    /// Learned estimate from the image's Vision feature print (nil if no model).
    let modelMeters: Double?

    var description: String {
        String(format: "luma %.3f hue %.0f sat %.2f B/G %.2f -> %.1f m (colour %.1f m)", meanLuma, hue, saturation, blueness, visibilityMeters, colourMeters)
    }

    init?(_ image: CGImage) {
        let w = 192, h = 108
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))

        // Bitmap rows run top-down. Skip the bottom ~20% (sponsor logos and the
        // player's control bar).
        let y0 = Int(Double(h) * 0.03), y1 = Int(Double(h) * 0.80)
        var pixels: [(l: Double, r: Double, g: Double, b: Double)] = []
        pixels.reserveCapacity(w * (y1 - y0))
        for y in y0..<y1 {
            for x in 0..<w {
                let i = (y * w + x) * 4
                let r = Double(px[i]) / 255, g = Double(px[i + 1]) / 255, b = Double(px[i + 2]) / 255
                pixels.append((0.2126 * r + 0.7152 * g + 0.0722 * b, r, g, b))
            }
        }
        guard !pixels.isEmpty else { return nil }
        meanLuma = pixels.reduce(0) { $0 + $1.l } / Double(pixels.count)

        // Open water = the brighter 40% of pixels (pilings, kelp and growth are darker).
        let water = pixels.sorted { $0.l < $1.l }.suffix(pixels.count * 2 / 5)
        let n = Double(water.count)
        let r = water.reduce(0) { $0 + $1.r } / n
        let g = water.reduce(0) { $0 + $1.g } / n
        let b = water.reduce(0) { $0 + $1.b } / n
        blueness = b / max(g, 0.01)

        let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        saturation = mx > 0 ? d / mx : 0
        var hh: Double
        if d < 1e-6 { hh = 0 }
        else if mx == r { hh = 60 * ((g - b) / d).truncatingRemainder(dividingBy: 6) }
        else if mx == g { hh = 60 * ((b - r) / d + 2) }
        else { hh = 60 * ((r - g) / d + 4) }
        if hh < 0 { hh += 360 }
        hue = hh
        modelMeters = VisibilityModel.predictFeet(image).map { $0 / 3.28084 }
    }

    /// Night or camera off: very dark, or dim sensor noise with a violet cast
    /// (real water never looks violet; see the training set's night frames).
    var isTooDark: Bool { meanLuma < 0.08 || (meanLuma < 0.25 && hue > 240) }

    var isUsable: Bool { !isTooDark && !isFlat }

    /// Visibility estimate: the learned model when available, else water colour.
    var visibilityMeters: Double { modelMeters ?? colourMeters }

    /// Doesn't look like underwater footage (grey slate, black screen, ad, etc.).
    var isFlat: Bool { saturation < 0.25 }

    /// Fallback: water hue → visibility (m), hand-calibrated before the learned
    /// model existed.
    var colourMeters: Double {
        let table: [(Double, Double)] = [(140, 1.2), (155, 1.8), (170, 3.0), (180, 4.5),
                                         (190, 6.3), (200, 9.0), (210, 12.0), (225, 15.0)]
        let hue = (self.hue < 90 ? 140 : self.hue)   // yellow/brown water: as murky as it gets
        if hue <= table.first!.0 { return table.first!.1 }
        if hue >= table.last!.0 { return table.last!.1 }
        for (a, b) in zip(table, table.dropFirst()) where hue <= b.0 {
            let t = (hue - a.0) / (b.0 - a.0)
            return exp(log(a.1) + t * (log(b.1) - log(a.1)))
        }
        return table.last!.1
    }

    var waterColor: String {
        switch hue {
        case ..<90: return "brownish"
        case ..<165: return "green"
        case ..<182: return "blue-green"
        default: return "blue"
        }
    }
}
