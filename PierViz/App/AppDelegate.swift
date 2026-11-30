import AppKit
import Combine
import SwiftUI
import UserNotifications

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private let store = TideStore()
    private let weather = WeatherStore()
    private let visibility = VisibilityEstimator()
    private var visibilityTimer: Timer?
    private var cancellables = Set<AnyCancellable>()
    private var tick: Timer?
    private var popoverBackdrop: PopoverBackdropView?

    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = waveImage
            button.imagePosition = .imageLeading
            button.action = #selector(togglePopover(_:))
            button.target = self
        }

        // When the title changes width (e.g. tide ↔ temperature) the status item's window
        // resizes; re-anchor the open popover so its arrow stays centred under the icon.
        if let itemWindow = statusItem.button?.window {
            for name in [NSWindow.didResizeNotification, NSWindow.didMoveNotification] {
                NotificationCenter.default.publisher(for: name, object: itemWindow)
                    .sink { [weak self] _ in self?.reanchorPopover() }
                    .store(in: &cancellables)
            }
        }

        let hosting = NSHostingController(rootView: ContentView().environmentObject(store).environmentObject(weather).environmentObject(visibility))
        hosting.sizingOptions = .preferredContentSize
        popover.contentViewController = hosting
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self

        // Keep the menubar title in sync with the data.
        store.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in DispatchQueue.main.async { self?.updateTitle() } }
            .store(in: &cancellables)
        weather.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in DispatchQueue.main.async { self?.updateTitle() } }
            .store(in: &cancellables)
        visibility.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in DispatchQueue.main.async { self?.updateTitle() } }
            .store(in: &cancellables)
        UserDefaults.standard.publisher(for: \.unitsMetric)
            .sink { [weak self] _ in DispatchQueue.main.async { self?.updateTitle() } }
            .store(in: &cancellables)
        UserDefaults.standard.publisher(for: \.selectedTab)
            .removeDuplicates()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.updateTitle() } }
            .store(in: &cancellables)

        tick = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                self.store.refreshIfStale()
                self.weather.refreshIfStale()
                self.updateTitle()
            }
        }

        Task { @MainActor in await store.refresh() }
        Task { @MainActor in await weather.refresh() }

        // Background visibility reading every 2 hours (daylight only), first one shortly after launch.
        let delay = ProcessInfo.processInfo.environment["PIERVIZ_BG_NOW"] != nil ? 2.0 : 60.0
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.backgroundVisibility() }
        visibilityTimer = Timer.scheduledTimer(withTimeInterval: VisibilityEstimator.backgroundInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.backgroundVisibility() }
        }
    }

    private func backgroundVisibility() {
        // Skip while the Pier Cam tab is on screen (it takes its own readings).
        if popover.isShown && UserDefaults.standard.selectedTab == Tab.cam.rawValue { return }
        // Skip at night if we know today's sun times; the camera can't see anything then.
        if let today = weather.snapshot?.days.first {
            let now = Date()
            if now < today.sunrise.addingTimeInterval(20 * 60) || now > today.sunset.addingTimeInterval(-10 * 60) { return }
        }
        visibility.backgroundReading()
    }

    @MainActor
    private func updateTitle() {
        updatePopoverBackdrop()
        guard let button = statusItem?.button else { return }
        let units = Units.current
        let image: NSImage?
        let title: String
        let key: String   // identifies the icon, to skip redundant updates

        // Weather tab selected: show the current temperature instead of the tide.
        if UserDefaults.standard.selectedTab == Tab.weather.rawValue, let c = weather.snapshot?.current {
            let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
            image = NSImage(systemSymbolName: c.symbol, accessibilityDescription: c.condition)?
                .withSymbolConfiguration(config)
            image?.isTemplate = true
            title = " \(units.temp(c.tempC))"
            key = c.symbol
        } else if UserDefaults.standard.selectedTab == Tab.cam.rawValue {
            // Pier Cam tab selected: a pier coloured like the clarity bars, plus the visibility.
            if let e = visibility.estimate, e.status == .ok {
                image = PierIcon.image(height: 13, color: VisibilityEstimator.ratingColor(e.rating))
                title = units == .meters ? " \(Int(e.meters.rounded())) m" : " \(Int((e.meters * 3.28084).rounded())) ft"
                key = "pier-" + e.rating
            } else {
                image = pierTemplate
                title = visibility.reading ? " …" : " –"
                key = "pier"
            }
        } else {
            image = waveImage
            key = "wave"
            if let now = store.currentHeight {
                title = " \(units.format(now, decimals: 1)) \(store.isRising ? "↑" : "↓")"
            } else {
                title = ""
            }
        }

        guard title != button.title || key != currentSymbol else { return }
        currentSymbol = key
        button.image = image
        button.title = title

    }

    private let waveImage = WaveIcon.image(height: 13)
    private let pierTemplate = PierIcon.image(height: 13, color: nil)
    private var currentSymbol = ""

    private func reanchorPopover() {
        guard popover.isShown, let button = statusItem.button else { return }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    @objc private func togglePopover(_ sender: Any?) {
        if popover.isShown {
            popover.performClose(sender)
        } else if let button = statusItem.button {
            store.popoverVisible = true
            store.refreshIfStale()
            weather.refreshIfStale(maxAge: 10 * 60)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            updatePopoverBackdrop()
            popover.contentViewController?.view.window?.makeKey()
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    /// The popover's arrow is drawn by its frame, outside our SwiftUI content. On the
    /// Weather tab we tint the frame with the sky's top colour so the arrow matches.
    private func updatePopoverBackdrop() {
        guard let frameView = popover.contentViewController?.view.window?.contentView?.superview else { return }
        let color: NSColor? = UserDefaults.standard.selectedTab == Tab.weather.rawValue
            ? (weather.snapshot.map { Sky.from($0.current) } ?? .clearDay).arrowColor : nil

        // macOS 26: the frame is Liquid Glass, which draws the arrow; tint the glass.
        if #available(macOS 26.0, *),
           let glass = frameView.subviews.first(where: { $0 is NSGlassEffectView }) as? NSGlassEffectView {
            if glass.tintColor != color { glass.tintColor = color }
            return
        }
        // Earlier systems: paint a fill behind the content, which shows through the arrow.
        let backdrop = popoverBackdrop ?? {
            let v = PopoverBackdropView(frame: frameView.bounds)
            v.autoresizingMask = [.width, .height]
            frameView.addSubview(v, positioned: .below, relativeTo: nil)
            popoverBackdrop = v
            return v
        }()
        backdrop.color = color
    }

    /// Opens the popover on the Pier Cam tab (from a visibility notification).
    func showPierCam() {
        UserDefaults.standard.set(Tab.cam.rawValue, forKey: "selectedTab")
        if !popover.isShown { togglePopover(nil) }
    }

    func popoverDidClose(_ notification: Notification) {
        // Tear down the webcam view so the stream stops downloading in the background.
        store.popoverVisible = false
    }
}

/// Solid fill behind the popover content; covers the arrow too.
final class PopoverBackdropView: NSView {
    var color: NSColor? {
        didSet { isHidden = color == nil; needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        color?.setFill()
        dirtyRect.fill()
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

extension AppDelegate: UNUserNotificationCenterDelegate {
    // Show the banner even while PierVis is the active app.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let openCam = response.notification.request.content.userInfo["action"] as? String == "openPierCam"
        Task { @MainActor in
            if openCam { self.showPierCam() }
            completionHandler()
        }
    }
}
