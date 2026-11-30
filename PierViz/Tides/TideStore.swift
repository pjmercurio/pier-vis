import CoreLocation
import Foundation

@MainActor
final class TideStore: ObservableObject {
    enum Phase: Equatable { case idle, loading, loaded, failed(String) }

    @Published var phase: Phase = .idle
    @Published var station: Station?
    @Published var distance: CLLocationDistance?
    @Published var usingFallbackLocation = false
    @Published var curve: [TidePoint] = []
    @Published var extremes: [TideExtreme] = []
    @Published var now = Date()
    @Published var popoverVisible = false
    @Published var waterTemp: WaterTemperature?

    private var lastFetch: Date?
    private var waterFetch: Date?
    private var lastLocation: CLLocation?
    private let locator = LocationProvider.shared

    func refreshIfStale() {
        now = Date()
        if phase == .loading { return }
        let stale = lastFetch.map { Date().timeIntervalSince($0) > 3 * 3600 } ?? true
        if stale { Task { await refresh() }; return }
        if let loc = lastLocation, waterFetch.map({ Date().timeIntervalSince($0) > 30 * 60 }) ?? true {
            Task { await refreshWaterTemp(near: loc) }
        }
    }

    func refresh() async {
        phase = .loading
        now = Date()
        do {
            // Location Services can take 10+ s on macOS, so render immediately from the
            // last known position and re-check once a fresh fix arrives.
            let fresh: CLLocation?
            if let cached = locator.cached {
                try await load(near: cached, fallback: false)
                fresh = await locator.currentLocation()
                guard let fresh else { return }
                let (nearest, dist) = try await TideService.nearestStation(to: fresh)
                if nearest == station { distance = dist; return }
            } else {
                fresh = await locator.currentLocation()
            }
            try await load(near: fresh ?? scrippsPier, fallback: fresh == nil)
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    private func load(near location: CLLocation, fallback: Bool) async throws {
        usingFallbackLocation = fallback
        let (st, dist) = try await TideService.nearestStation(to: location)
        // Start a day back so the curve covers the left edge of the chart and
        // interpolation has extremes on both sides of "now".
        let begin = Date().addingTimeInterval(-24 * 3600)
        let (c, e) = try await TideService.predictions(for: st, begin: begin, hours: 96)
        station = st
        distance = dist
        curve = c
        extremes = e
        lastFetch = Date()
        now = Date()
        phase = .loaded
        if lastLocation.map({ $0.distance(from: location) > 1000 }) ?? true || waterTemp == nil {
            Task { await refreshWaterTemp(near: location) }
        }
        lastLocation = location
    }

    private func refreshWaterTemp(near location: CLLocation) async {
        waterFetch = Date()
        if let t = await WaterTemperatureService.fetch(near: location) { waterTemp = t }
    }

    // MARK: Derived values

    func height(at date: Date) -> Double? {
        guard let i = curve.firstIndex(where: { $0.date >= date }) else { return nil }
        if i == 0 { return curve[0].date == date ? curve[0].height : nil }
        let a = curve[i - 1], b = curve[i]
        let f = date.timeIntervalSince(a.date) / b.date.timeIntervalSince(a.date)
        return a.height + (b.height - a.height) * f
    }

    var currentHeight: Double? { height(at: now) }

    var nextExtreme: TideExtreme? { extremes.first { $0.date > now } }

    var isRising: Bool { nextExtreme?.isHigh ?? true }

    func upcomingExtremes(_ n: Int) -> [TideExtreme] {
        Array(extremes.filter { $0.date > now }.prefix(n))
    }
}
