import StationCore
import StationDesignKit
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
    var onNavigate: (UUID, URL?) -> Void = { _, _ in }
    var onFailed: (UUID, Bool) -> Void = { _, _ in }
    var onCookies: (UUID, String, URL?) -> Void = { _, _, _ in }
    var onChecked: (UUID, String) -> Void = { _, _ in }

    @State private var hasPopup = false
    @State private var canPopupGoBack = false
    @State private var popupBackTrigger = 0
    @State private var popupCloseTrigger = 0

    var body: some View {
        #if os(iOS)
        VStack(spacing: 0) {
            if hasPopup {
                HStack(spacing: 12) {
                    Button {
                        popupBackTrigger += 1
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.backward").fixedPublicFont(.symbol(13, .semibold))
                            Text("Back").publicText(PublicTextStyle(14, .medium))
                        }
                    }
                    .disabled(!canPopupGoBack)
                    .opacity(canPopupGoBack ? 1 : 0.4)
                    Spacer(minLength: 8)
                    Text("Sign-in window").publicText(PublicTextStyle(12.5, color: PublicColor.muted))
                    Spacer(minLength: 8)
                    Button("Cancel") {
                        popupCloseTrigger += 1
                    }
                    .publicText(PublicTextStyle(14, .medium, color: PublicColor.text))
                }
                .padding(.horizontal, PublicMetric.gutter)
                .frame(minHeight: 42)
                .background(PublicColor.recess)
                PublicColor.hairline.frame(height: 1)
            }
            PublicWebViewRepresentable(page: page, attempt: attempt, checks: checks,
                                       popupBackTrigger: popupBackTrigger, popupCloseTrigger: popupCloseTrigger,
                                       onLoaded: onLoaded, onNavigate: onNavigate, onFailed: onFailed,
                                       onCookies: onCookies, onChecked: onChecked,
                                       onPopupState: { active, canGoBack in
                                           hasPopup = active
                                           canPopupGoBack = canGoBack
                                       })
        }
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
    let popupBackTrigger: Int
    let popupCloseTrigger: Int
    let onLoaded: (UUID) -> Void
    let onNavigate: (UUID, URL?) -> Void
    let onFailed: (UUID, Bool) -> Void
    let onCookies: (UUID, String, URL?) -> Void
    let onChecked: (UUID, String) -> Void
    let onPopupState: (Bool, Bool) -> Void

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
        context.coordinator.mainWebView = view
        configuration.websiteDataStore.httpCookieStore.add(context.coordinator)
        context.coordinator.load(in: view)
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        let reload = context.coordinator.parent.attempt != attempt
        let check = context.coordinator.parent.checks != checks
        let goBack = context.coordinator.parent.popupBackTrigger != popupBackTrigger
        let closePopup = context.coordinator.parent.popupCloseTrigger != popupCloseTrigger
        context.coordinator.parent = self
        if reload { context.coordinator.load(in: view) }
        if check { context.coordinator.check(view.configuration.websiteDataStore.httpCookieStore) }
        if goBack { context.coordinator.popupGoBack() }
        if closePopup { context.coordinator.closeTopPopup() }
    }

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        coordinator.closeAllPopups()
        view.stopLoading()
        view.navigationDelegate = nil
        view.uiDelegate = nil
        view.configuration.websiteDataStore.httpCookieStore.remove(coordinator)
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKHTTPCookieStoreObserver {
        var parent: PublicWebViewRepresentable
        weak var mainWebView: WKWebView?
        private var popups: [WKWebView] = []

        init(_ parent: PublicWebViewRepresentable) {
            self.parent = parent
        }

        func load(in view: WKWebView) {
            closeAllPopups()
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

        func popupGoBack() {
            guard let top = popups.last else { return }
            if top.canGoBack {
                top.goBack()
            } else {
                closeTopPopup()
            }
            syncPopupState()
        }

        func closeTopPopup() {
            guard let top = popups.popLast() else { return }
            top.stopLoading()
            top.navigationDelegate = nil
            top.uiDelegate = nil
            top.removeFromSuperview()
            syncPopupState()
        }

        func closeAllPopups() {
            for popup in popups {
                popup.stopLoading()
                popup.navigationDelegate = nil
                popup.uiDelegate = nil
                popup.removeFromSuperview()
            }
            popups.removeAll()
            syncPopupState()
        }

        private func syncPopupState() {
            let top = popups.last
            parent.onPopupState(top != nil, top?.canGoBack ?? false)
        }

        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            syncPopupState()
        }

        /// A reload keeps the store, so a session set before it is read again once the page is up.
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            syncPopupState()
            if webView === mainWebView {
                parent.onLoaded(parent.attempt)
                parent.onNavigate(parent.attempt, webView.url)
            }
            cookiesDidChange(in: webView.configuration.websiteDataStore.httpCookieStore)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
            failed(error)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                     withError error: any Error) {
            failed(error)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            if let index = popups.firstIndex(of: webView) {
                let crashed = popups.remove(at: index)
                crashed.navigationDelegate = nil
                crashed.uiDelegate = nil
                crashed.removeFromSuperview()
                syncPopupState()
            }
            parent.onFailed(parent.attempt, false)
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
            popup.navigationDelegate = self
            popup.uiDelegate = self
            popup.allowsBackForwardNavigationGestures = true
            webView.addSubview(popup)
            popups.append(popup)
            syncPopupState()
            return popup
        }

        func webViewDidClose(_ webView: WKWebView) {
            guard let index = popups.firstIndex(of: webView) else { return }
            let closed = popups.remove(at: index)
            closed.navigationDelegate = nil
            closed.uiDelegate = nil
            closed.removeFromSuperview()
            syncPopupState()
        }

        func cookiesDidChange(in cookieStore: WKHTTPCookieStore) {
            let attempt = parent.attempt
            Task {
                let header = parent.page.cookieHeader(from: await cookieStore.allCookies())
                let currentURL = mainWebView?.url
                guard attempt == parent.attempt, !header.isEmpty else { return }
                parent.onCookies(attempt, header, currentURL)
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
