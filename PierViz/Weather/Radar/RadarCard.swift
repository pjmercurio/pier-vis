import AppKit
import CoreLocation
import MapKit
import SwiftUI

struct RadarCard: View {
    let snapshot: WeatherSnapshot
    let units: Units
    @StateObject private var radar = RadarStore()
    @State private var mapCommand = RadarMapView.Command()

    private static let mapSize = CGSize(width: 420, height: 222)

    var body: some View {
        let c = snapshot.current
        VStack(spacing: 0) {
            ZStack {
                RadarMapView(center: snapshot.location.coordinate, frames: radar.frames,
                             index: radar.index, command: mapCommand)
                if radar.failed {
                    Text("Radar unavailable").font(.caption).padding(6).chip().allowsHitTesting(false)
                } else if radar.loading && radar.frames.isEmpty {
                    ProgressView().controlSize(.small).allowsHitTesting(false)
                }
            }
            .frame(width: Self.mapSize.width, height: Self.mapSize.height)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(alignment: .topLeading) {
                HStack(spacing: 8) {
                    Image(systemName: c.symbol).symbolRenderingMode(.multicolor).font(.title2)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(units.temp(c.tempC)).font(.system(size: 24, weight: .light)).monospacedDigit()
                        Text(conditionsLine).font(.caption).foregroundStyle(.white.opacity(0.85))
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .chip()
                .padding(8)
            }
            .overlay(alignment: .bottomTrailing) {
                VStack(spacing: 0) {
                    mapButton("plus", help: "Zoom in") { mapCommand.send(.zoomIn) }
                    Divider().overlay(Color.white.opacity(0.15)).frame(width: 16)
                    mapButton("minus", help: "Zoom out") { mapCommand.send(.zoomOut) }
                    Divider().overlay(Color.white.opacity(0.15)).frame(width: 16)
                    mapButton("location.fill", help: "Back to your location") { mapCommand.send(.recenter) }
                }
                .chip()
                .padding(8)
            }
            .overlay(alignment: .topTrailing) {
                HStack(spacing: 6) {
                    Text("Light")
                    LinearGradient(colors: [Color(hex: 0x88DDEE), Color(hex: 0x00A3E0), Color(hex: 0x005588),
                                            Color(hex: 0xFFD400), Color(hex: 0xF23600)],
                                   startPoint: .leading, endPoint: .trailing)
                        .frame(width: 46, height: 6)
                        .clipShape(Capsule())
                    Text("Heavy")
                }
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .chip()
                .padding(8)
            }

            scrubber
                .padding(.horizontal, 6)
                .padding(.top, 8)
                .padding(.bottom, 4)
        }
        .padding(6)
        .glass(radius: 16)
        .task(id: snapshot.fetched) {
            await radar.load()
        }
        .onDisappear { radar.stop() }
    }

    private func mapButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .frame(width: 24, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white.opacity(0.9))
        .help(help)
    }

    private var conditionsLine: String {
        var s = snapshot.current.condition
        if let t = snapshot.days.first { s += " · H \(units.temp(t.hiC)) L \(units.temp(t.loC))" }
        return s
    }

    private var scrubber: some View {
        HStack(spacing: 10) {
            Button { radar.togglePlay() } label: {
                Image(systemName: radar.playing ? "pause.fill" : "play.fill")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Color.white.opacity(0.22)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(radar.frames.count < 2)
            .help(radar.playing ? "Pause radar loop" : "Play the last two hours of radar")

            VStack(spacing: 3) {
                Slider(value: Binding(get: { Double(radar.index) },
                                      set: { radar.stop(); radar.index = Int($0.rounded()) }),
                       in: 0...Double(max(radar.frames.count - 1, 1)))
                    .controlSize(.mini)
                    .disabled(radar.frames.count < 2)
                HStack {
                    Text(radar.frames.first.map { $0.time.formatted(date: .omitted, time: .shortened) } ?? " ")
                    Spacer()
                    if radar.frames.indices.contains(radar.index), radar.index != radar.frames.count - 1 {
                        Text(radar.frames[radar.index].time.formatted(date: .omitted, time: .shortened))
                            .fontWeight(.semibold).foregroundStyle(.white)
                        Spacer()
                    }
                    Text(latestLabel).fontWeight(radar.index == radar.frames.count - 1 ? .bold : .regular)
                        .foregroundStyle(radar.index == radar.frames.count - 1 ? .white : .white.opacity(0.75))
                }
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.75))
                .monospacedDigit()
            }
        }
    }

    private var latestLabel: String {
        guard let last = radar.frames.last else { return " " }
        let mins = Int(Date().timeIntervalSince(last.time) / 60)
        return mins <= 15 ? "Now" : last.time.formatted(date: .omitted, time: .shortened)
    }
}

private extension View {
    /// Dark frosted chip used over the map.
    func chip() -> some View {
        background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(hex: 0x0C121C).opacity(0.35)))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5))
        )
    }
}
