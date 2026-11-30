import SwiftUI
import WebKit

/// Hosts the same HDOnTap embed that coollab.ucsd.edu/pierviz uses. We load it
/// inside an iframe with the pierviz page as the base URL so the player sees the
/// referrer it expects.
struct PierCamView: View {
    static let videoHeight: CGFloat = 460 * 9 / 16

    @EnvironmentObject private var estimator: VisibilityEstimator
    @AppStorage("unitsMetric") private var unitsMetric = false
    @StateObject private var snapshot = SnapshotPreview()
    @State private var hoveringFeed = false
    @State private var capturing = false
    @State private var flash = false
    @State private var saved: (url: URL?, text: String)?
    @ObservedObject private var recorder = FeedRecorder.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PierCamWebView(estimator: estimator)
                .frame(width: 460, height: Self.videoHeight)
                .background(Color.black)
                .overlay { SnapshotOverlay(preview: snapshot) }
                .overlay { captureLayer }
                .clipped()
                .onHover { hoveringFeed = $0 }
            VStack(alignment: .leading, spacing: 12) {
                visibility
                // Observation logging is turned off for now; ObservationRow is kept below.
                // Divider()
                // ObservationRow()
                Divider()
                VisibilityHistoryView(preview: snapshot)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }

    // MARK: Capture

    /// Camera button in the middle of the feed while hovering, a white flash on
    /// capture, and a "Saved" chip that reveals the file in Finder.
    @ViewBuilder private var captureLayer: some View {
        ZStack {
            Color.white.opacity(flash ? 0.6 : 0).allowsHitTesting(false)
            if (hoveringFeed || capturing) && snapshot.point == nil {
                HStack(spacing: 14) {
                    feedButton(help: "Save a full-resolution still of the live feed (gear menu ▸ Save Images To)",
                               action: capture) {
                        if capturing { ProgressView().controlSize(.small).tint(.white) }
                        else { Image(systemName: "camera.fill").font(.system(size: 19, weight: .medium)) }
                    }
                    .disabled(capturing)
                    feedButton(help: recorder.isRecording ? "Stop recording and save the video"
                                                          : "Record the live feed to a video (gear menu ▸ Save Images To)",
                               action: toggleRecording) {
                        if recorder.finishing { ProgressView().controlSize(.small).tint(.white) }
                        else if recorder.isRecording {
                            RoundedRectangle(cornerRadius: 3).fill(Color.red).frame(width: 16, height: 16)
                        } else {
                            Image(systemName: "video.fill").font(.system(size: 18, weight: .medium))
                        }
                    }
                    .disabled(recorder.finishing)
                }
                .transition(.opacity)
            }
            if let start = recorder.startedAt {
                VStack {
                    HStack {
                        RecordingBadge(start: start, finishing: recorder.finishing)
                        Spacer()
                    }
                    Spacer()
                }
                .padding(10)
                .allowsHitTesting(false)
                .transition(.opacity)
            }
            if let saved {
                VStack {
                    Spacer()
                    Button {
                        if let url = saved.url { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    } label: {
                        Label(saved.text, systemImage: saved.url == nil ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(.black.opacity(0.6), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(saved.url == nil ? "" : "Show in Finder")
                    .padding(.bottom, 10)
                }
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: hoveringFeed)
        .animation(.easeOut(duration: 0.2), value: saved?.text)
        .animation(.easeOut(duration: 0.2), value: recorder.isRecording)
    }

    private func feedButton<Label: View>(help: String, action: @escaping () -> Void,
                                         @ViewBuilder label: () -> Label) -> some View {
        Button(action: action) {
            ZStack {
                Circle().fill(.black.opacity(0.45))
                Circle().strokeBorder(.white.opacity(0.7), lineWidth: 1.5)
                label().foregroundStyle(.white)
            }
            .frame(width: 50, height: 50)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func toggleRecording() {
        if recorder.isRecording { recorder.stop(); return }
        guard let web = estimator.liveWeb else { return }
        Task {
            let error = await recorder.start(web) { result in
                switch result {
                case .saved(let url, let secs):
                    let t = Int(secs.rounded())
                    show(url, "Saved \(t / 60):\(String(format: "%02d", t % 60)) video to \(url.deletingLastPathComponent().lastPathComponent)")
                case .failed(let msg):
                    show(nil, msg)
                }
            }
            if let error { show(nil, error) }
        }
    }

    private func show(_ url: URL?, _ text: String) {
        saved = (url, text)
        Task {
            try? await Task.sleep(for: .seconds(4))
            if saved?.text == text { saved = nil }
        }
    }

    private func capture() {
        guard let web = estimator.liveWeb, !capturing else { return }
        capturing = true
        Task {
            let result = await FeedCapture.shared.capture(web)
            capturing = false
            switch result {
            case .saved(let url, let size):
                withAnimation(.easeOut(duration: 0.05)) { flash = true }
                withAnimation(.easeOut(duration: 0.35).delay(0.05)) { flash = false }
                saved = (url, "Saved \(Int(size.width))×\(Int(size.height)) to \(url.deletingLastPathComponent().lastPathComponent)")
            case .failed(let msg):
                saved = (nil, msg)
            }
            let shown = saved?.text
            try? await Task.sleep(for: .seconds(4))
            if saved?.text == shown { saved = nil }
        }
    }

    private func length(_ m: Double) -> String {
        unitsMetric ? "\(Int(m.rounded())) m" : "\(Int((m * 3.28084).rounded())) ft"
    }

    private func range(_ lo: Double, _ hi: Double) -> String {
        let f = unitsMetric ? 1.0 : 3.28084
        return "\(Int((lo * f).rounded()))–\(Int((hi * f).rounded())) \(unitsMetric ? "m" : "ft")"
    }

    @ViewBuilder private var visibility: some View {
        HStack(alignment: .center, spacing: 12) {
            Group {
                if estimator.estimate?.status == .tooDark {
                    ClosedEye()
                        .stroke(style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                        .frame(width: 26, height: 20)
                        .help("Too dark to see underwater")
                } else {
                    Image(systemName: "eye.fill").font(.title2)
                }
            }
            .foregroundStyle(color)
            .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("UNDERWATER VISIBILITY").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    if estimator.reading { ProgressView().controlSize(.mini) }
                }
                switch estimator.estimate?.status {
                case .ok?:
                    let e = estimator.estimate!
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("~\(length(e.meters))")
                            .font(.system(size: 22, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                        Text(e.rating).font(.callout.weight(.semibold)).foregroundStyle(color)
                    }
                    Text("Likely \(range(e.low, e.high)) · \(e.waterColor.capitalized) water · \(updated(e))")
                        .font(.caption).foregroundStyle(.secondary)
                case .tooDark?:
                    Text("Too dark to estimate").font(.callout.weight(.medium))
                    Text("Visibility can be estimated during daylight · \(updated(estimator.estimate!))")
                        .font(.caption).foregroundStyle(.secondary)
                case .noFeed?:
                    Text("No picture to analyze").font(.callout.weight(.medium))
                    Text("The camera may be offline · \(updated(estimator.estimate!))")
                        .font(.caption).foregroundStyle(.secondary)
                case nil:
                    Text("Analyzing feed…").font(.callout.weight(.medium))
                    Text("Sampling frames from the live video.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let e = estimator.estimate, e.status == .ok {
                ClarityMeter(meters: e.meters, tint: color)
            }
        }
    }

    private func updated(_ e: VisibilityEstimator.Estimate) -> String {
        let mins = Int(Date().timeIntervalSince(e.date) / 60)
        if mins < 1 { return "just now" }
        if mins < 60 { return "\(mins) min ago" }
        return e.date.formatted(date: .omitted, time: .shortened)
    }

    private var color: Color {
        guard let e = estimator.estimate, e.status == .ok else { return .secondary }
        return Color(nsColor: VisibilityEstimator.ratingColor(e.rating))
    }
}

/// Lets the user record what they think the visibility is right now. Saved with the
/// current frame for future training/calibration; not used by the estimate yet.
private struct ObservationRow: View {
    @EnvironmentObject private var estimator: VisibilityEstimator
    @AppStorage("unitsMetric") private var unitsMetric = false
    @State private var value: Double?      // in display units
    @State private var saved = false

    private var maxValue: Double { unitsMetric ? 15 : 50 }
    private var unit: String { unitsMetric ? "m" : "ft" }
    private var factor: Double { unitsMetric ? 1 : 3.28084 }

    var body: some View {
        let current = value ?? defaultValue
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("YOUR OBSERVATION").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Button {
                    NSWorkspace.shared.open(VisibilityLog.directory)
                } label: {
                    Label("\(estimator.observationCount) logged", systemImage: "folder")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Open the folder with logged observations and frames")
            }
            HStack(spacing: 10) {
                Slider(value: Binding(get: { current }, set: { value = $0.rounded(); saved = false }),
                       in: 0...maxValue, step: 1)
                    .controlSize(.small)
                Text(current >= maxValue ? "\(Int(maxValue))+ \(unit)" : "\(Int(current)) \(unit)")
                    .font(.callout.weight(.medium))
                    .monospacedDigit()
                    .frame(width: 52, alignment: .trailing)
                Button(saved ? "Logged" : "Log") {
                    saved = true
                    Task { await estimator.logObservation(meters: current / factor) }
                }
                .controlSize(.small)
                .disabled(!estimator.canLogObservation || saved)
            }
            Text(estimator.canLogObservation
                 ? "How far can you see? Saved with this frame to help train future estimates."
                 : "Waiting for the video so the observation can be saved with a frame…")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    private var defaultValue: Double {
        guard let e = estimator.estimate, e.status == .ok else { return unitsMetric ? 5 : 15 }
        return min((e.meters * factor).rounded(), maxValue)
    }
}

/// Four-step bar like a signal meter: Poor / Fair / Good / Excellent.
private struct ClarityMeter: View {
    let meters: Double
    let tint: Color

    var body: some View {
        let level = meters < 2.5 ? 1 : meters < 5 ? 2 : meters < 9 ? 3 : 4
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(1...4, id: \.self) { i in
                RoundedRectangle(cornerRadius: 2)
                    .fill(i <= level ? tint : Color.primary.opacity(0.12))
                    .frame(width: 7, height: CGFloat(8 + i * 6))
            }
        }
        .help("Rough estimate from the water colour in the live feed. Poor < 8 ft · Fair 8–16 ft · Good 16–30 ft · Excellent 30+ ft")
    }
}

/// "● REC 0:42" in the corner of the feed while recording.
private struct RecordingBadge: View {
    let start: Date
    let finishing: Bool

    var body: some View {
        TimelineView(.periodic(from: start, by: 0.5)) { ctx in
            let t = max(0, Int(ctx.date.timeIntervalSince(start)))
            let blink = Int(ctx.date.timeIntervalSince(start) * 2) % 2 == 0
            HStack(spacing: 5) {
                Circle().fill(Color.red).frame(width: 8, height: 8).opacity(finishing || blink ? 1 : 0.35)
                Text(finishing ? "Saving…" : "REC \(t / 60):\(String(format: "%02d", t % 60))")
                    .font(.caption.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(.black.opacity(0.6), in: Capsule())
        }
    }
}
