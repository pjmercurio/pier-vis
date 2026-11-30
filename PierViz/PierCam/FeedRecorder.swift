import AppKit
import WebKit

/// Records the live feed to an MP4. Inside the player's iframe, the <video> is
/// drawn onto a canvas at its native size on every new frame, and the canvas's
/// stream is encoded by WebKit's MediaRecorder. Encoded chunks are pulled back
/// about once a second and appended to the file, so a recording that ends
/// abruptly (popover closed) is still playable up to that point.
@MainActor
final class FeedRecorder: ObservableObject {
    static let shared = FeedRecorder()
    static let maxDuration: TimeInterval = 5 * 60

    enum Result { case saved(URL, TimeInterval), failed(String) }

    @Published private(set) var startedAt: Date?
    @Published private(set) var finishing = false
    var isRecording: Bool { startedAt != nil }

    private weak var web: WKWebView?
    private var frame: WKFrameInfo?
    private var file: FileHandle?
    private var tempURL: URL?
    private var ext = "mp4"
    private var bytes = 0
    private var stopRequested = false
    private var stoppedAt: Date?
    private var pump: Task<Void, Never>?
    private var onFinish: ((Result) -> Void)?

    private static let startJS = """
    if (window.__pvRec && !window.__pvRec.done) return { error: 'busy' };
    const v = [...document.querySelectorAll('video')].find(v => v.videoWidth > 0);
    if (!v) return null;
    if (typeof MediaRecorder === 'undefined' || !HTMLCanvasElement.prototype.captureStream)
        return { error: 'Video recording isn\\u2019t supported here' };
    const c = document.createElement('canvas');
    c.width = v.videoWidth; c.height = v.videoHeight;
    const g = c.getContext('2d');
    const type = ['video/mp4;codecs=avc1', 'video/mp4', 'video/webm;codecs=vp9', 'video/webm']
        .find(t => MediaRecorder.isTypeSupported(t)) || '';
    const rec = new MediaRecorder(c.captureStream(30), type ? { mimeType: type, videoBitsPerSecond: 6000000 } : {});
    const st = { rec, chunks: [], done: false, alive: true };
    const draw = () => { if (st.alive) g.drawImage(v, 0, 0, c.width, c.height); };
    if (v.requestVideoFrameCallback) {
        const f = () => { if (!st.alive) return; draw(); v.requestVideoFrameCallback(f); };
        v.requestVideoFrameCallback(f);
    } else {
        st.timer = setInterval(draw, 33);
    }
    st.halt = () => { st.alive = false; clearInterval(st.timer); };
    rec.ondataavailable = e => { if (e.data && e.data.size) st.chunks.push(e.data); };
    rec.onstop = () => { st.done = true; };
    draw();
    rec.start(1000);
    window.__pvRec = st;
    return { type: rec.mimeType || type, w: c.width, h: c.height };
    """

    private static let takeJS = """
    const st = window.__pvRec;
    if (!st) return { data: '', done: true };
    const parts = st.chunks.splice(0);
    const done = st.done;
    if (done && !parts.length) delete window.__pvRec;
    if (!parts.length) return { data: '', done };
    const b = new Uint8Array(await new Blob(parts).arrayBuffer());
    let s = '';
    for (let i = 0; i < b.length; i += 0x8000) s += String.fromCharCode.apply(null, b.subarray(i, i + 0x8000));
    return { data: btoa(s), done: false };
    """

    private static let stopJS = """
    const st = window.__pvRec;
    if (!st) return false;
    st.halt();
    if (st.rec.state !== 'inactive') st.rec.stop(); else st.done = true;
    return true;
    """

    /// Starts recording; `finished` is called once the file is saved (or fails).
    func start(_ web: WKWebView, finished: @escaping (Result) -> Void) async -> String? {
        guard !isRecording, !finishing else { return nil }
        for f in FeedCapture.shared.frames(of: web) {
            guard let any = try? await web.callAsyncJavaScript(Self.startJS, in: f, contentWorld: .defaultClient),
                  let info = any as? [String: Any] else { continue }
            if let err = info["error"] as? String { return err }
            let type = info["type"] as? String ?? ""
            ext = type.contains("webm") ? "webm" : "mp4"
            let tmp = FileManager.default.temporaryDirectory
                .appendingPathComponent("pier-recording-\(UUID().uuidString).\(ext)")
            FileManager.default.createFile(atPath: tmp.path, contents: nil)
            guard let h = try? FileHandle(forWritingTo: tmp) else { return "Couldn’t create the video file" }
            self.web = web
            frame = f
            file = h
            tempURL = tmp
            bytes = 0
            stopRequested = false
            stoppedAt = nil
            onFinish = finished
            startedAt = Date()
            pump = Task { await self.run() }
            return nil
        }
        return "No video to record yet"
    }

    func stop() {
        guard isRecording, !stopRequested else { return }
        stopRequested = true
        stoppedAt = Date()
        finishing = true
        guard let web, let frame else { return }
        Task { _ = try? await web.callAsyncJavaScript(Self.stopJS, in: frame, contentWorld: .defaultClient) }
    }

    /// Pulls chunks once a second until the recorder reports it's done, the
    /// web view goes away, or the length cap is reached.
    private func run() async {
        var failures = 0
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1))
            if let s = startedAt, Date().timeIntervalSince(s) >= Self.maxDuration { stop() }
            guard let web, let frame,
                  let any = try? await web.callAsyncJavaScript(Self.takeJS, in: frame, contentWorld: .defaultClient),
                  let r = any as? [String: Any] else {
                failures += 1
                if failures >= 3 || self.web == nil { break }   // player gone: keep what we have
                continue
            }
            failures = 0
            if let b64 = r["data"] as? String, !b64.isEmpty, let d = Data(base64Encoded: b64) {
                file?.write(d)
                bytes += d.count
            }
            if (r["done"] as? Bool) == true { break }
        }
        finish()
    }

    private func finish() {
        let duration = startedAt.map { (stoppedAt ?? Date()).timeIntervalSince($0) } ?? 0
        try? file?.close()
        file = nil
        let result: Result
        if let tmp = tempURL, bytes > 0 {
            let dest = FeedCapture.destination(startedAt ?? Date(), ext: ext)
            do {
                try FileManager.default.moveItem(at: tmp, to: dest)
                result = .saved(dest, duration)
            } catch {
                result = .failed("Couldn’t save to \(dest.deletingLastPathComponent().lastPathComponent)")
            }
        } else {
            if let tmp = tempURL { try? FileManager.default.removeItem(at: tmp) }
            result = .failed("Nothing was recorded")
        }
        tempURL = nil
        startedAt = nil
        finishing = false
        frame = nil
        pump = nil
        let cb = onFinish
        onFinish = nil
        cb?(result)
    }
}
