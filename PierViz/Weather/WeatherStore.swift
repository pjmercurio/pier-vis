import CoreLocation
import Foundation

@MainActor
final class WeatherStore: ObservableObject {
    @Published var snapshot: WeatherSnapshot?
    @Published var loading = false
    @Published var error: String?

    private var usedLocation: CLLocation?

    func refreshIfStale(maxAge: TimeInterval = 15 * 60) {
        guard !loading else { return }
        if let s = snapshot, Date().timeIntervalSince(s.fetched) < maxAge { return }
        Task { await refresh() }
    }

    func refresh() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        let locator = LocationProvider.shared
        do {
            if let cached = locator.cached {
                try await load(cached)
                // Re-fetch if a fresh fix shows we've moved.
                if let fresh = await locator.currentLocation(), fresh.distance(from: cached) > 3000 {
                    try await load(fresh)
                }
            } else {
                try await load(await locator.currentLocation() ?? scrippsPier)
            }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func load(_ loc: CLLocation) async throws {
        snapshot = try await WeatherService.fetch(at: loc)
        usedLocation = loc
    }
}
