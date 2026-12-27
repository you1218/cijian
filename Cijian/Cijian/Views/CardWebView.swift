import SwiftUI
import WebKit

struct CardWebView: UIViewRepresentable {
    let html: String
    let baseURL: URL

    func makeCoordinator() -> Coordinator {
        Coordinator(mediaFolder: baseURL)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.add(context.coordinator, name: "playSound")
        let script = WKUserScript(
            source: """
            document.addEventListener('click', function(event) {
              var target = event.target.closest('[data-sound]');
              if (!target) { return; }
              event.preventDefault();
              window.webkit.messageHandlers.playSound.postMessage(target.getAttribute('data-sound'));
            }, true);
            """,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        )
        config.userContentController.addUserScript(script)
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.mediaFolder = baseURL
        webView.loadHTMLString(html, baseURL: baseURL)
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var mediaFolder: URL

        init(mediaFolder: URL) {
            self.mediaFolder = mediaFolder
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "playSound", let filename = message.body as? String else { return }
            SoundPlayer.shared.play(file: filename, in: mediaFolder)
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = navigationAction.request.url, Self.isLocalCardURL(url) else {
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        private static func isLocalCardURL(_ url: URL) -> Bool {
            if url.isFileURL { return true }
            switch url.scheme?.lowercased() {
            case "about", "applewebdata", "blob":
                return true
            default:
                return false
            }
        }
    }
}
