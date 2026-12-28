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
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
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
        context.coordinator.attach(webView)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.mediaFolder = baseURL
        context.coordinator.load(html: html, baseURL: baseURL, in: webView)
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var mediaFolder: URL
        private weak var webView: WKWebView?
        private var pendingHTML: String?
        private var pendingBaseURL: URL?
        private var rulesReady = false

        init(mediaFolder: URL) {
            self.mediaFolder = mediaFolder
        }

        func attach(_ webView: WKWebView) {
            self.webView = webView
            CardContentRules.prepare { [weak self] list in
                guard let self else { return }
                if let list {
                    webView.configuration.userContentController.add(list)
                }
                self.rulesReady = true
                self.flushPendingLoad()
            }
        }

        func load(html: String, baseURL: URL, in webView: WKWebView) {
            pendingHTML = html
            pendingBaseURL = baseURL
            self.webView = webView
            flushPendingLoad()
        }

        private func flushPendingLoad() {
            guard rulesReady, let webView, let html = pendingHTML, let baseURL = pendingBaseURL else { return }
            pendingHTML = nil
            pendingBaseURL = nil
            webView.loadHTMLString(html, baseURL: baseURL)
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
            case "about", "applewebdata", "blob", "data":
                return true
            default:
                return false
            }
        }
    }
}

private enum CardContentRules {
    private static var cached: WKContentRuleList?
    private static var waiters: [(WKContentRuleList?) -> Void] = []
    private static var compiling = false

    static func prepare(_ completion: @escaping (WKContentRuleList?) -> Void) {
        if let cached {
            completion(cached)
            return
        }
        waiters.append(completion)
        guard !compiling else { return }
        compiling = true
        WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "cijian-offline-cards",
            encodedContentRuleList: offlineRules
        ) { list, _ in
            DispatchQueue.main.async {
                cached = list
                compiling = false
                let callbacks = waiters
                waiters = []
                callbacks.forEach { $0(list) }
            }
        }
    }

    private static let offlineRules = """
    [
      {
        "trigger": { "url-filter": ".*" },
        "action": { "type": "block" }
      },
      {
        "trigger": { "url-filter": "^file:" },
        "action": { "type": "ignore-previous-rules" }
      },
      {
        "trigger": { "url-filter": "^applewebdata:" },
        "action": { "type": "ignore-previous-rules" }
      },
      {
        "trigger": { "url-filter": "^blob:" },
        "action": { "type": "ignore-previous-rules" }
      },
      {
        "trigger": { "url-filter": "^data:" },
        "action": { "type": "ignore-previous-rules" }
      },
      {
        "trigger": { "url-filter": "^about:" },
        "action": { "type": "ignore-previous-rules" }
      }
    ]
    """
}
