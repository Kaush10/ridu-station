import StationCore
import SwiftUI
#if canImport(WebKit)
import WebKit
#endif

/// A new `attempt` loads the page again.
struct PublicWebView: View {
    let page: PublicWebPage
    let attempt: UUID
    var checks = 0
    var onLoaded: (UUID) -> Void = { _ in }
    var onFailed: (UUID, Bool) -> Void = { _, _ in }
    var onCookies: (UUID, String) -> Void = { _, _ in }
    var onChecked: (UUID, String) -> Void = { _, _ in }

    var body: some View {
        #if os(iOS)
        PublicWebViewRepresentable(page: page, attempt: attempt, checks: checks, onLoaded: onLoaded, onFailed: onFailed,
                                   onCookies: onCookies, onChecked: onChecked)
        #else
        Color.white
        #endif
    }
}

#if os(iOS)
private struct PublicWebViewRepresentable: UIViewRepresentable {
    let page: PublicWebPage
    let attempt: UUID
    let checks: Int
    let onLoaded: (UUID) -> Void
    let onFailed: (UUID, Bool) -> Void
    let onCookies: (UUID, String) -> Void
    let onChecked: (UUID, String) -> Void

    /// Safari's name, so Google and Apple sign-in treat the page as Safari, not an embedded web view.
    static let safariName = "Version/\(ProcessInfo.processInfo.operatingSystemVersion.majorVersion).0 Mobile/15E148 Safari/604.1"

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.applicationNameForUserAgent = Self.safariName
        let view = WKWebView(frame: .zero, configuration: configuration)
        // Clear until the page draws, so the sheet's ground shows instead of a flash while WebKit starts.
        view.isOpaque = false
        view.backgroundColor = .clear
        view.navigationDelegate = context.coordinator
        view.uiDelegate = context.coordinator
        view.allowsBackForwardNavigationGestures = true
        configuration.websiteDataStore.httpCookieStore.add(context.coordinator)
        context.coordinator.load(in: view)
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        let reload = context.coordinator.parent.attempt != attempt
        let check = context.coordinator.parent.checks != checks
        context.coordinator.parent = self
        if reload { context.coordinator.load(in: view) }
        if check { context.coordinator.check(view.configuration.websiteDataStore.httpCookieStore) }
    }

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.stopLoading()
        view.configuration.websiteDataStore.httpCookieStore.remove(coordinator)
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKHTTPCookieStoreObserver {
        var parent: PublicWebViewRepresentable
        private var popups: [WKWebView] = []

        init(_ parent: PublicWebViewRepresentable) {
            self.parent = parent
        }

        func load(in view: WKWebView) {
            popups.forEach { $0.removeFromSuperview() }
            popups.removeAll()
            let page = parent.page
            let store = view.configuration.websiteDataStore.httpCookieStore
            Task {
                for cookie in page.cookies {
                    guard let http = HTTPCookie(properties: [.name: cookie.name, .value: cookie.value,
                                                             .domain: cookie.domain, .path: "/", .secure: "TRUE"])
                    else { continue }
                    await store.setCookie(http)
                }
                switch page.source {
                case .remote(let url): view.load(URLRequest(url: url))
                case .inline(let html, let baseURL): view.loadHTMLString(html, baseURL: baseURL)
                }
            }
        }

        /// A reload keeps the store, so a session set before it is read again once the page is up.
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            parent.onLoaded(parent.attempt)
            cookiesDidChange(in: webView.configuration.websiteDataStore.httpCookieStore)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
            failed(error)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                     withError error: any Error) {
            failed(error)
        }

        private func failed(_ error: any Error) {
            guard let error = error as? URLError, error.code != .cancelled else { return }
            parent.onFailed(parent.attempt, error.meansOffline)
        }

        /// Google, Apple, Facebook and X sign-in open a window; it opens over the page, on the same cookie store.
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            let popup = WKWebView(frame: webView.bounds, configuration: configuration)
            popup.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            popup.uiDelegate = self
            webView.addSubview(popup)
            popups.append(popup)
            return popup
        }

        func webViewDidClose(_ webView: WKWebView) {
            guard let index = popups.firstIndex(of: webView) else { return }
            popups.remove(at: index).removeFromSuperview()
        }

        func cookiesDidChange(in cookieStore: WKHTTPCookieStore) {
            let attempt = parent.attempt
            Task {
                let header = parent.page.cookieHeader(from: await cookieStore.allCookies())
                guard attempt == parent.attempt, !header.isEmpty else { return }
                parent.onCookies(attempt, header)
            }
        }

        func check(_ cookieStore: WKHTTPCookieStore) {
            let attempt = parent.attempt
            Task {
                let header = parent.page.cookieHeader(from: await cookieStore.allCookies())
                guard attempt == parent.attempt else { return }
                parent.onChecked(attempt, header)
            }
        }
    }
}
#endif
