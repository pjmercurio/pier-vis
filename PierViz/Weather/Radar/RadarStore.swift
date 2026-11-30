import AppKit
import CoreLocation
import MapKit
import SwiftUI

/// RainViewer radar frames (last ~2 h, 10 min apart) shown as tile overlays on an
/// interactive dark Apple Map. RainViewer's free tiles stop at zoom 7; closer in,
/// `RadarTileOverlay` crops and upscales the zoom-7 tile.
@MainActor
final class RadarStore: ObservableObject {
    struct Frame: Identifiable, Equatable {
        let time: Date
        let path: String
        let host: String
        var id: String { path }
    }

    @Published private(set) var frames: [Frame] = []
    @Published var index = 0
    @Published private(set) var playing = false
    @Published private(set) var failed = false
    @Published private(set) var loading = true

    private var loadedAt: Date?
    private var playTask: Task<Void, Never>?

    /// Loads (or refreshes, if older than 10 minutes) the frame list.
    func load() async {
        if let at = loadedAt, Date().timeIntervalSince(at) < 600, !frames.isEmpty { return }
        loading = true
        defer { loading = false }
        do {
            let list = try await Self.frameList()
            if list != frames {
                frames = list
                index = max(list.count - 1, 0)
            }
            loadedAt = Date()
            failed = list.isEmpty
        } catch {
            failed = frames.isEmpty
        }
    }

    func togglePlay() {
        if playing { stop(); return }
        guard frames.count > 1 else { return }
        playing = true
        playTask = Task { [weak self] in
            // Loop a few times, then rest on the latest frame.
            for _ in 0..<3 {
                guard let self else { return }
                for i in self.frames.indices {
                    if Task.isCancelled { return }
                    self.index = i
                    try? await Task.sleep(for: .milliseconds(i == self.frames.count - 1 ? 1200 : 420))
                }
            }
            self?.stop()
        }
    }

    func stop() {
        playTask?.cancel()
        playTask = nil
        playing = false
        if !frames.isEmpty { index = frames.count - 1 }
    }

    private static func frameList() async throws -> [Frame] {
        struct Maps: Decodable {
            struct F: Decodable { let time: Double; let path: String }
            struct R: Decodable { let past: [F]; let nowcast: [F]? }
            let host: String
            let radar: R
        }
        let url = URL(string: "https://api.rainviewer.com/public/weather-maps.json")!
        let (data, _) = try await URLSession.shared.data(from: url)
        let maps = try JSONDecoder().decode(Maps.self, from: data)
        return (maps.radar.past + (maps.radar.nowcast ?? [])).map {
            Frame(time: Date(timeIntervalSince1970: $0.time), path: $0.path, host: maps.host)
        }
    }
}
