import AppKit

/// The standard macOS About panel: icon, name, version, copyright (from
/// NSHumanReadableCopyright) and a short credits blurb.
enum About {
    static func show() {
        let body = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        let center = NSMutableParagraphStyle()
        center.alignment = .center
        center.paragraphSpacing = 6
        let attrs: [NSAttributedString.Key: Any] = [.font: body, .paragraphStyle: center,
                                                    .foregroundColor: NSColor.labelColor]
        let credits = NSMutableAttributedString(
            string: "Tides, weather and the Scripps Pier underwater camera, from your menu bar.\n",
            attributes: attrs)
        var link = attrs
        link[.link] = URL(string: "https://github.com/pjmercurio/pier-vis")!
        credits.append(NSAttributedString(string: "github.com/pjmercurio/pier-vis\n", attributes: link))
        var small = attrs
        small[.foregroundColor] = NSColor.secondaryLabelColor
        credits.append(NSAttributedString(
            string: "Data: NOAA CO-OPS, National Weather Service, Open-Meteo, RainViewer, lajollaviz.com. Earth imagery: NASA.",
            attributes: small))

        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }
}
