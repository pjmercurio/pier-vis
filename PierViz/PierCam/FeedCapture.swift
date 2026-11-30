import AppKit
import WebKit

/// Saves a full-resolution still of the live feed. The player lives in a
/// cross-origin iframe, so a small user script in every frame reports itself;
/// at capture time we run JavaScript inside those frames, draw the <video>'s
/// current frame onto a canvas at its native size, and save that PNG. If that
/// isn't possible we fall back to a high-resolution snapshot of the view.
@MainActor
final class FeedCapture: NSObject, WKScriptMessageHandler {
    static let shared = FeedCapture()
    static let handlerName = "pvFrame"

    /// Frames (per web view) that have announced themselves.
    private var frames: [ObjectIdentifier: [WKFrameInfo]] = [:]

    /// Installs the frame-reporting script on a configuration.
    func install(on config: WKWebViewConfiguration) {
        let js = "try { window.webkit.messageHandlers.\(Self.handlerName).postMessage(location.href) } catch (e) {}"
        config.userContentController.addUserScript(
            WKUserScript(source: js, injectionTime: .atDocumentEnd, forMainFrameOnly: false))
        config.userContentController.add(self, name: Self.handlerName)
    }

    /// Frames that announced themselves, newest first (the player iframe reports last).
    func frames(of web: WKWebView) -> [WKFrameInfo] {
        (frames[ObjectIdentifier(web)] ?? []).reversed()
    }

    /// "Scripps Pier 2026-11-30 at 08.12.03.ext" in the save folder, numbered if taken.
    static func destination(_ date: Date, ext: String) -> URL {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let folder = saveFolder
        var url = folder.appendingPathComponent("Scripps Pier \(f.string(from: date)).\(ext)")
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("Scripps Pier \(f.string(from: date)) \(n).\(ext)"); n += 1
        }
        return url
    }

    func forget(_ web: WKWebView) {
        frames[ObjectIdentifier(web)] = nil
    }

    nonisolated func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        MainActor.assumeIsolated {
            guard let web = message.webView, !message.frameInfo.isMainFrame else { return }
            var list = frames[ObjectIdentifier(web)] ?? []
            list.removeAll { $0.securityOrigin.host == message.frameInfo.securityOrigin.host
                && $0.request.url == message.frameInfo.request.url }
            list.append(message.frameInfo)
            frames[ObjectIdentifier(web)] = list
        }
    }

    private static let grabJS = """
    const v = [...document.querySelectorAll('video')].find(v => v.videoWidth > 0);
    if (!v) return null;
    const c = document.createElement('canvas');
    c.width = v.videoWidth; c.height = v.videoHeight;
    c.getContext('2d').drawImage(v, 0, 0, c.width, c.height);
    return c.toDataURL('image/png');
    """



    enum Result { case saved(URL, CGSize), failed(String) }

    /// UserDefaults key for the gear menu's "Save Images To" folder path; empty = Downloads.
    static let folderKey = "saveImagesFolder"

    static var downloads: URL { FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0] }

    /// The chosen folder if it still exists, else Downloads.
    static var saveFolder: URL {
        let path = UserDefaults.standard.string(forKey: folderKey) ?? ""
        var isDir: ObjCBool = false
        if !path.isEmpty, FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return downloads
    }

    /// Lets the user pick a folder; stores it as the save location.
    static func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        panel.message = "Choose where PierVis saves camera stills and videos"
        panel.directoryURL = saveFolder
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url {
            UserDefaults.standard.set(url.path, forKey: folderKey)
        }
    }

    /// Grabs the current frame and writes it to the chosen folder (Downloads by default).
    func capture(_ web: WKWebView) async -> Result {
        let date = Date()
        var png: Data?
        var size = CGSize.zero
        // Newest frames first: the player iframe reports after the outer page.
        for frame in frames(of: web) {
            guard let any = try? await web.callAsyncJavaScript(Self.grabJS, in: frame, contentWorld: .defaultClient),
                  let url = any as? String, let comma = url.firstIndex(of: ","),
                  let data = Data(base64Encoded: String(url[url.index(after: comma)...])),
                  let rep = NSBitmapImageRep(data: data) else { continue }
            png = data
            size = CGSize(width: rep.pixelsWide, height: rep.pixelsHigh)
            break
        }
        if png == nil {
            // Fallback: render the view itself as large as WebKit will.
            let config = WKSnapshotConfiguration()
            config.snapshotWidth = 1920 as NSNumber
            let img: NSImage? = await withCheckedContinuation { cont in
                web.takeSnapshot(with: config) { img, _ in cont.resume(returning: img) }
            }
            if let cg = img?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
                size = CGSize(width: cg.width, height: cg.height)
            }
        }
        guard let png else { return .failed("No picture to capture") }

        let url = Self.destination(date, ext: "png")
        let folder = url.deletingLastPathComponent()
        do {
            try png.write(to: url)
            return .saved(url, size)
        } catch {
            return .failed("Couldn't save to \(folder.lastPathComponent)")
        }
    }
}
