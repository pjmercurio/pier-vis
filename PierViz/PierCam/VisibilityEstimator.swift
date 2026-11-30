import AppKit
import WebKit

/// Estimates underwater visibility at the Scripps Pier camera from the colour of
/// the open water (see FrameMetrics).
///
/// A *reading* waits for the player to show a picture, then takes a short burst of
/// frames and uses their median. Readings happen:
///   - each time the Pier Cam tab is opened
///   - every 2 hours in the background while the app runs (daylight only), using a
///     hidden player window
@MainActor
final class VisibilityEstimator: ObservableObject {
    struct Estimate: Equatable, Codable {
        enum Status: String, Equatable, Codable { case ok, tooDark, noFeed }
        var status: Status
        var meters: Double
        var low: Double, high: Double
        var rating: String          // Poor / Fair / Good / Excellent
        var hue: Double             // open-water hue, degrees
        var saturation: Double
        var luma: Double
        var waterColor: String
        var samples: Int
        var date: Date
        var background: Bool
    }

    @Published private(set) var estimate: Estimate?
    @Published private(set) var reading = false
    @Published private(set) var observationCount = 0

    /// Most recent frame + metrics from the live player, used when logging an observation.
    private(set) var lastFrame: (image: CGImage, metrics: FrameMetrics, date: Date)?

    private(set) var liveWeb: WKWebView?
    private var readingTask: Task<Void, Never>?
    private var backgroundWindow: NSWindow?
    private let dumpDir = ProcessInfo.processInfo.environment["PIERVIZ_DUMP_FRAMES"]

    static let backgroundInterval: TimeInterval = 2 * 60 * 60

    /// Colour for a rating, shared by the clarity bars and the menubar pier.
    static func ratingColor(_ rating: String) -> NSColor {
        switch rating {
        case "Poor": return .systemOrange
        case "Fair": return .systemYellow
        case "Good": return .systemTeal
        default: return .systemBlue
        }
    }

    init() {
        estimate = VisibilityLog.lastEstimate()
        observationCount = VisibilityLog.observationCount()
    }

    // MARK: Live (Pier Cam tab open)

    func attachLive(_ web: WKWebView) {
        cancelBackground()
        liveWeb = web
        startReading(from: web, background: false)
    }

    func detachLive() {
        if liveWeb != nil { readingTask?.cancel() }
        liveWeb = nil
    }

    // MARK: Background (every 2 hours)

    /// Loads the player in an invisible window, takes one reading, then tears it down.
    func backgroundReading() {
        guard liveWeb == nil, backgroundWindow == nil, !reading else { return }
        let web = PierCamWebView.makeWebView()
        // Must be on screen (fully transparent, click-through) or WebKit pauses the video.
        let frame = NSRect(x: 0, y: 0, width: 640, height: 360)
        let win = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false
        win.alphaValue = 0
        win.ignoresMouseEvents = true
        win.hasShadow = false
        win.level = .normal
        win.collectionBehavior = [.transient, .ignoresCycle, .canJoinAllSpaces]
        win.contentView = web
        win.orderBack(nil)
        backgroundWindow = win
        startReading(from: web, background: true)
    }

    private func cancelBackground() {
        guard let win = backgroundWindow else { return }
        readingTask?.cancel()
        teardown(win)
    }

    private func teardown(_ win: NSWindow) {
        if let web = win.contentView as? WKWebView {
            FeedCapture.shared.forget(web)
            web.configuration.userContentController.removeScriptMessageHandler(forName: FeedCapture.handlerName)
        }
        (win.contentView as? WKWebView)?.stopLoading()
        (win.contentView as? WKWebView)?.loadHTMLString("", baseURL: nil)
        win.contentView = nil
        win.orderOut(nil)
        if backgroundWindow === win { backgroundWindow = nil }
    }

    // MARK: Reading

    private func startReading(from web: WKWebView, background: Bool) {
        readingTask?.cancel()
        readingTask = Task { [weak self] in
            await self?.performReading(from: web, background: background)
        }
    }

    private func performReading(from web: WKWebView, background: Bool) async {
        reading = true
        defer {
            reading = false
            if background, let win = backgroundWindow { teardown(win) }
        }

        // Wait (up to ~25 s) for the player to show a usable picture.
        var first: FrameMetrics?
        for _ in 0..<12 {
            try? await Task.sleep(for: .seconds(2))
            if Task.isCancelled { return }
            if let m = await snapshot(web, live: !background)?.metrics {
                first = m
                if m.isUsable { break }
            }
        }
        guard let first else { return }   // never got a frame at all

        var batch = [first]
        if first.isUsable {
            for _ in 0..<5 {
                try? await Task.sleep(for: .seconds(2))
                if Task.isCancelled { return }
                if let m = await snapshot(web, live: !background)?.metrics { batch.append(m) }
            }
        }
        publish(batch, background: background)
    }

    private func snapshot(_ web: WKWebView, live: Bool) async -> (image: CGImage, metrics: FrameMetrics)? {
        guard web.window != nil else { return nil }
        let config = WKSnapshotConfiguration()
        config.afterScreenUpdates = false
        let image: NSImage? = await withCheckedContinuation { cont in
            web.takeSnapshot(with: config) { img, _ in cont.resume(returning: img) }
        }
        guard let cg = image?.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let m = FrameMetrics(cg) else { return nil }
        if let dir = dumpDir {
            try? NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: dir).appendingPathComponent("frame-\(Int(Date().timeIntervalSince1970)).png"))
            print(live ? "live" : "background", m); fflush(stdout)
        }
        if live, m.isUsable { lastFrame = (cg, m, Date()) }
        return (cg, m)
    }

    private func publish(_ batch: [FrameMetrics], background: Bool) {
        let usable = batch.filter(\.isUsable)
        let ref = usable.isEmpty ? batch.last! : usable[usable.count / 2]
        func base(_ status: Estimate.Status) -> Estimate {
            Estimate(status: status, meters: 0, low: 0, high: 0, rating: "—", hue: ref.hue, saturation: ref.saturation,
                     luma: ref.meanLuma, waterColor: ref.waterColor, samples: batch.count, date: Date(), background: background)
        }
        var e: Estimate
        if usable.isEmpty {
            e = base(batch.allSatisfy(\.isTooDark) ? .tooDark : .noFeed)
        } else {
            // Median is robust to fish, divers or surge swinging past the lens.
            let ms = usable.map(\.visibilityMeters).sorted()
            let med = ms[ms.count / 2]
            e = base(.ok)
            e.meters = med
            // The model's typical error is about ±5 ft (1.5 m).
            e.low = max(med - 1.5, 0)
            e.high = med + 1.5
            e.rating = Self.rating(med)
            e.samples = usable.count
        }
        estimate = e
        VisibilityLog.append(reading: e)
        VisibilityNotifier.check(e)
    }

    static func rating(_ m: Double) -> String {
        switch m {
        case ..<2.5: return "Poor"
        case ..<5: return "Fair"
        case ..<9: return "Good"
        default: return "Excellent"
        }
    }

    // MARK: Manual observations (training data)

    /// Whether there's a recent live frame to pair an observation with.
    var canLogObservation: Bool {
        guard let f = lastFrame else { return false }
        return Date().timeIntervalSince(f.date) < 15 * 60
    }

    /// Saves the observation with the frame on screen right now (falling back to the
    /// latest good frame if the player is momentarily buffering or black).
    func logObservation(meters: Double) async {
        if let web = liveWeb, let fresh = await snapshot(web, live: false),
           fresh.metrics.isUsable {
            lastFrame = (fresh.image, fresh.metrics, Date())
        }
        guard let f = lastFrame else { return }
        VisibilityLog.append(observation: meters, frame: f.image, metrics: f.metrics, estimate: estimate)
        observationCount = VisibilityLog.observationCount()
    }
}
