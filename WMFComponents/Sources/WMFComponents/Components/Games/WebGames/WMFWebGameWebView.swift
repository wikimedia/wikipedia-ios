import SwiftUI
import WebKit

/// Hosts a web game and translates its bridge messages into view model calls.
struct WMFWebGameWebView: UIViewRepresentable {

    @ObservedObject var viewModel: WMFWebGameViewModel

    func makeCoordinator() -> Coordinator {
        Coordinator(viewModel: viewModel)
    }

    func makeUIView(context: Context) -> WKWebView {
        let userContentController = WKUserContentController()
        userContentController.add(context.coordinator, name: Coordinator.messageHandlerName)
        userContentController.addUserScript(WKUserScript(
            source: "window.__wikiGamesEmbed = true;",
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        ))

        let configuration = WKWebViewConfiguration()
        configuration.userContentController = userContentController
        configuration.applicationNameForUserAgent = "WikipediaApp"

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        // CSS cannot stop the scroll view itself from rubber-banding.
        webView.scrollView.bounces = false
        // Let the page color behind the safe areas show through.
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.underPageBackgroundColor = .clear
#if DEBUG
        webView.isInspectable = true
#endif
        context.coordinator.webView = webView
        webView.load(URLRequest(url: viewModel.gameURL))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.pushDarkModeIfNeeded(viewModel.isDarkMode)
        context.coordinator.pushAuthIfNeeded(viewModel.isLoggedIn)
        context.coordinator.reloadIfNeeded()
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        // The web view retains its message handlers, so release ours here to break that cycle.
        webView.configuration.userContentController.removeScriptMessageHandler(forName: Coordinator.messageHandlerName)
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
    }

    @MainActor
    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {

        static let messageHandlerName = "wikigames"

        private static let invalidSnapshotError = "Invalid game snapshot"
        private static let saveFailedError = "Could not save game progress"
        private static let unsupportedRequestError = "Unsupported game bridge request"

        private let viewModel: WMFWebGameViewModel
        weak var webView: WKWebView?
        private var lastPushedDarkMode: Bool?
        private var lastPushedAuth: Bool?
        private var lastReloadToken: Int

        init(viewModel: WMFWebGameViewModel) {
            self.viewModel = viewModel
            self.lastReloadToken = viewModel.reloadToken
        }

        // MARK: - WKScriptMessageHandler

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == Self.messageHandlerName,
                  message.frameInfo.isMainFrame,
                  isSameOrigin(message.frameInfo.request.url),
                  let rawMessage = message.body as? String,
                  let data = rawMessage.data(using: .utf8),
                  let envelope = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let id = envelope["id"] as? String,
                  let type = envelope["type"] as? String else {
                return
            }

            let payload = envelope["payload"] as? [String: Any] ?? [:]
            switch type {
            case "initialize":
                Task {
                    let snapshot = await viewModel.loadSnapshot()
                    let snapshotValue: Any = snapshot.map { ["version": $0.version, "values": $0.values] } ?? NSNull()
                    reply(id: id, payload: [
                        "snapshot": snapshotValue,
                        "darkMode": viewModel.isDarkMode,
                        "loggedIn": viewModel.isLoggedIn
                    ])
                }
            case "saveSnapshot":
                let version = payload["version"] as? Int
                let values = payload["values"] as? [String: String]
                Task {
                    switch await viewModel.saveSnapshot(version: version, values: values) {
                    case .saved:
                        reply(id: id, payload: ["saved": true])
                    case .invalidSnapshot:
                        reply(id: id, error: Self.invalidSnapshotError)
                    case .failed:
                        reply(id: id, error: Self.saveFailedError)
                    }
                }
            case "openLink":
                if let url = safeWebURL(payload["url"] as? String) { viewModel.openLink(url) }
            case "openArticle":
                if let url = safeWebURL(payload["url"] as? String) { viewModel.openArticle(url) }
            case "share":
                viewModel.share(text: payload["text"] as? String, url: safeWebURL(payload["url"] as? String))
            case "login":
                viewModel.login()
            case "close":
                viewModel.close()
            default:
                reply(id: id, error: Self.unsupportedRequestError)
            }
        }

        // MARK: - WKNavigationDelegate

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.cancel)
                return
            }
            if isSameOrigin(url) || url.scheme == "about" {
                decisionHandler(.allow)
            } else if let externalURL = safeWebURL(url.absoluteString) {
                viewModel.openLink(externalURL)
                decisionHandler(.cancel)
            } else {
                decisionHandler(.cancel)
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationResponse: WKNavigationResponse,
            decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
        ) {
            if navigationResponse.isForMainFrame,
               let response = navigationResponse.response as? HTTPURLResponse,
               response.statusCode >= 400 {
                viewModel.didFailToLoad()
                decisionHandler(.cancel)
                return
            }

            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            viewModel.didFinishLoading()
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            reportLoadFailure(error)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            reportLoadFailure(error)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            viewModel.didFailToLoad()
        }

        // MARK: - WKUIDelegate

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = navigationAction.request.url, let externalURL = safeWebURL(url.absoluteString) {
                viewModel.openLink(externalURL)
            }
            return nil
        }

        // MARK: - Bridge helpers

        func reloadIfNeeded() {
            guard let webView, lastReloadToken != viewModel.reloadToken else { return }
            lastReloadToken = viewModel.reloadToken
            webView.load(URLRequest(url: viewModel.gameURL))
        }

        private func reportLoadFailure(_ error: Error) {
            // A cancelled navigation is how a superseded or redirected load ends, not a failure.
            let error = error as NSError
            guard !(error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled) else { return }
            viewModel.didFailToLoad()
        }

        func pushDarkModeIfNeeded(_ isDarkMode: Bool) {
            guard let webView, lastPushedDarkMode != isDarkMode else { return }
            lastPushedDarkMode = isDarkMode
            webView.evaluateJavaScript("window.__wikiGamesSetDarkMode?.(\(isDarkMode))")
        }

        func pushAuthIfNeeded(_ isLoggedIn: Bool) {
            guard let webView, lastPushedAuth != isLoggedIn else { return }
            lastPushedAuth = isLoggedIn
            webView.evaluateJavaScript("window.__wikiGamesSetAuth?.(\(isLoggedIn))")
        }

        private func reply(id: String, payload: Any? = nil, error: String? = nil) {
            guard let webView else { return }
            var response: [String: Any] = ["id": id]
            if let payload { response["payload"] = payload }
            if let error { response["error"] = error }
            guard let responseData = try? JSONSerialization.data(withJSONObject: response),
                  let responseJSON = String(data: responseData, encoding: .utf8),
                  let argumentData = try? JSONEncoder().encode(responseJSON),
                  let argument = String(data: argumentData, encoding: .utf8) else { return }
            webView.evaluateJavaScript("window.__wikiGamesReceive?.(\(argument))")
        }

        private func safeWebURL(_ string: String?) -> URL? {
            guard let string,
                  let url = URL(string: string),
                  ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
            return url
        }

        private func isSameOrigin(_ url: URL?) -> Bool {
            guard let url else { return false }
            let gameURL = viewModel.gameURL
            return url.scheme?.lowercased() == gameURL.scheme?.lowercased()
                && url.host?.lowercased() == gameURL.host?.lowercased()
                && url.port == gameURL.port
        }
    }
}
