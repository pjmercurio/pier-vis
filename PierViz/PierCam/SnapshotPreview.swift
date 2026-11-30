import AppKit
import SwiftUI

/// The lajollaviz.com camera snapshot behind each visibility report. Hovering a
/// point on the history chart shows it in place of the live video: the small
/// thumbnail at once, then the full-size frame if the pointer stays put.
@MainActor
final class SnapshotPreview: ObservableObject {
    @Published private(set) var point: VisibilityHistoryService.Point?
    @Published private(set) var image: NSImage?

    private static let cache: NSCache<NSURL, NSImage> = {
        let c = NSCache<NSURL, NSImage>()
        c.totalCostLimit = 120 * 1024 * 1024
        return c
    }()
    private var fullTask: Task<Void, Never>?

    private static let parts: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "America/Los_Angeles")
        f.dateFormat = "yyyy/MM/dd/HH"
        return f
    }()

    static func thumbnailURL(_ d: Date) -> URL {
        URL(string: "https://lajollaviz.com/thumbnails/\(parts.string(from: d)).jpg")!
    }
    static func fullURL(_ d: Date) -> URL {
        URL(string: "https://raw.githubusercontent.com/haraschax/underwaterviz/master/snapshots/\(parts.string(from: d)).png")!
    }

    /// Shows the snapshot for `p`, or the live feed again when nil.
    func show(_ p: VisibilityHistoryService.Point?) {
        guard p != point else { return }
        point = p
        fullTask?.cancel()
        guard let p else { image = nil; return }
        let thumb = Self.thumbnailURL(p.date), full = Self.fullURL(p.date)
        if let f = Self.cache.object(forKey: full as NSURL) { image = f; return }
        image = Self.cache.object(forKey: thumb as NSURL)
        fullTask = Task { [weak self] in
            if self?.image == nil, let t = await Self.load(thumb), !Task.isCancelled, self?.point == p {
                self?.image = t
            }
            // Only fetch the large frame if the pointer rests here.
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            if let f = await Self.load(full), !Task.isCancelled, self?.point == p { self?.image = f }
        }
    }

    /// Fetches the thumbnails for the points on screen so hovering is instant.
    static func prefetch(_ points: [VisibilityHistoryService.Point]) {
        for p in points.suffix(250) where cache.object(forKey: thumbnailURL(p.date) as NSURL) == nil {
            Task { _ = await load(thumbnailURL(p.date)) }
        }
    }

    private static func load(_ url: URL) async -> NSImage? {
        if let hit = cache.object(forKey: url as NSURL) { return hit }
        guard let (data, resp) = try? await URLSession.shared.data(from: url),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let img = NSImage(data: data) else { return nil }
        cache.setObject(img, forKey: url as NSURL, cost: data.count)
        return img
    }
}

/// Drawn over the live video while a history point is hovered.
struct SnapshotOverlay: View {
    @ObservedObject var preview: SnapshotPreview
    @AppStorage("unitsMetric") private var unitsMetric = false

    var body: some View {
        if let p = preview.point {
            // The image goes in an overlay so its fill-overflow can't widen the
            // layout (which pushed the label off the left edge).
            Color.black
                .overlay {
                    if let img = preview.image {
                        // Fill the video area (snapshots are a little wider than 16:9),
                        // trimming the sides rather than letterboxing.
                        Image(nsImage: img).resizable().scaledToFill()
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
                .clipped()
                .overlay(alignment: .topLeading) {
                    HStack(spacing: 6) {
                        Image(systemName: "clock.arrow.circlepath")
                        Text(p.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour()))
                        Text("·")
                        Text(unitsMetric ? String(format: "%.1f m", p.feet * 0.3048) : "\(Int(p.feet.rounded())) ft")
                            .fontWeight(.semibold)
                    }
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(.black.opacity(0.55), in: Capsule())
                    .padding(8)
                }
            .allowsHitTesting(false)
        }
    }
}

/// A closed eye (lid curve with lashes), for when it's too dark to see.
struct ClosedEye: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let y = r.midY - r.height * 0.12
        p.move(to: CGPoint(x: r.minX + r.width * 0.06, y: y))
        p.addQuadCurve(to: CGPoint(x: r.maxX - r.width * 0.06, y: y),
                       control: CGPoint(x: r.midX, y: y + r.height * 0.5))
        // Lashes along the lid, angled outward.
        for t in [0.2, 0.4, 0.6, 0.8] as [CGFloat] {
            let x = r.minX + r.width * (0.06 + 0.88 * t)
            // Point on the quadratic curve at t.
            let cy = (1 - t) * (1 - t) * y + 2 * (1 - t) * t * (y + r.height * 0.5) + t * t * y
            let lean = (t - 0.5) * r.width * 0.22
            p.move(to: CGPoint(x: x, y: cy))
            p.addLine(to: CGPoint(x: x + lean, y: cy + r.height * 0.24))
        }
        return p
    }
}
