import SwiftUI
import WebKit

struct PierCamWebView: NSViewRepresentable {
    static let embed = "https://portal.hdontap.com/s/embed/?stream=scripps_pier-underwater-CUST&ratio=16:9&fluid=true"

    let estimator: VisibilityEstimator

    static func makeWebView() -> WKWebView {
        let config = WKWebViewConfiguration()
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.isElementFullscreenEnabled = true
        FeedCapture.shared.install(on: config)
        // Hide the player's (Video.js) hover control bar: pause / LIVE / logo / fullscreen.
        let hideControls = """
        (function () {
          if (!/hdontap\\.com$/.test(location.hostname)) return;
          const s = document.createElement('style');
          s.textContent = '.vjs-control-bar { display: none !important; }';
          (document.head || document.documentElement).appendChild(s);
        })();
        """
        config.userContentController.addUserScript(
            WKUserScript(source: hideControls, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        let web = WKWebView(frame: .zero, configuration: config)
        web.setValue(false, forKey: "drawsBackground")
        let html = """
        <!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">
        <style>html,body{margin:0;height:100%;background:#000;overflow:hidden}
        iframe{border:0;width:100%;height:100%;display:block}</style></head>
        <body><iframe src="\(embed)" allow="autoplay; fullscreen" allowfullscreen></iframe></body></html>
        """
        web.loadHTMLString(html, baseURL: URL(string: "https://coollab.ucsd.edu/pierviz/"))
        return web
    }

    func makeNSView(context: Context) -> WKWebView {
        let web = Self.makeWebView()
        estimator.attachLive(web)
        return web
    }

    func makeCoordinator() -> VisibilityEstimator { estimator }

    func updateNSView(_ nsView: WKWebView, context: Context) {}

    static func dismantleNSView(_ nsView: WKWebView, coordinator: VisibilityEstimator) {
        coordinator.detachLive()
        FeedCapture.shared.forget(nsView)
        nsView.configuration.userContentController.removeScriptMessageHandler(forName: FeedCapture.handlerName)
        nsView.stopLoading()
        nsView.loadHTMLString("", baseURL: nil)
    }
}
