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
    var onNavigating: (UUID) -> Void = { _ in }
    var onNavigate: (UUID, URL?) -> Void = { _, _ in }
    var onEmailRequired: (UUID) -> Void = { _ in }
    var onFailed: (UUID, Bool) -> Void = { _, _ in }
    var onCookies: (UUID, String) -> Void = { _, _ in }
    var onChecked: (UUID, String) -> Void = { _, _ in }

    @State private var loading = true
    @State private var hasPopup = false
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
                                       onLoaded: onLoaded, onNavigating: onNavigating, onNavigate: onNavigate,
                                       onEmailRequired: onEmailRequired, onFailed: onFailed,
                                       onCookies: onCookies, onChecked: onChecked,
                                       onPopupState: { hasPopup = $0 }, onLoading: { loading = $0 })
                .overlay(alignment: .topTrailing) {
                    if loading {
                        PublicLoadingIndicator("Loading HoYoLAB")
                            .padding(10)
                            .publicSurface(.drawerPill())
                            .padding(12)
                            .allowsHitTesting(false)
                    }
                }
                .onChange(of: attempt) { loading = true }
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
    let onNavigating: (UUID) -> Void
    let onNavigate: (UUID, URL?) -> Void
    let onEmailRequired: (UUID) -> Void
    let onFailed: (UUID, Bool) -> Void
    let onCookies: (UUID, String) -> Void
    let onChecked: (UUID, String) -> Void
    let onPopupState: (Bool) -> Void
    let onLoading: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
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
        coordinator.mainWebView = nil
        coordinator.loadTask?.cancel()
        coordinator.cookieTask?.cancel()
        coordinator.closeAllPopups()
        view.stopLoading()
        view.navigationDelegate = nil
        view.uiDelegate = nil
        view.configuration.websiteDataStore.httpCookieStore.remove(coordinator)
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKHTTPCookieStoreObserver {
        var parent: PublicWebViewRepresentable
        weak var mainWebView: WKWebView?
        var loadTask: Task<Void, Never>?
        var cookieTask: Task<Void, Never>?
        private var popups: [WKWebView] = []
        private var mainNavigation: WKNavigation?
        private var settledMainURL: URL?
        private var seededCookies = false

        init(_ parent: PublicWebViewRepresentable) {
            self.parent = parent
        }

        func load(in view: WKWebView) {
            loadTask?.cancel()
            cookieTask?.cancel()
            mainNavigation = nil
            view.stopLoading()
            settledMainURL = nil
            closeAllPopups()
            let page = parent.page
            let store = view.configuration.websiteDataStore.httpCookieStore
            loadTask = Task { [weak self] in
                guard let self else { return }
                if !seededCookies {
                    for cookie in page.cookies {
                        guard !Task.isCancelled else { return }
                        guard let http = HTTPCookie(properties: [.name: cookie.name, .value: cookie.value,
                                                                 .domain: cookie.domain, .path: "/", .secure: "TRUE"])
                        else { continue }
                        await store.setCookie(http)
                    }
                    guard !Task.isCancelled else { return }
                    seededCookies = true
                }
                guard !Task.isCancelled else { return }
                switch page.source {
                case .remote(let url): mainNavigation = view.load(URLRequest(url: url))
                case .inline(let html, let baseURL): mainNavigation = view.loadHTMLString(html, baseURL: baseURL)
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
        }

        func closeTopPopup() {
            if let top = popups.last { closePopup(top) }
        }

        func closeAllPopups() {
            guard !popups.isEmpty else { return }
            for popup in popups { removePopup(popup) }
            popups.removeAll()
            if mainWebView != nil { syncPopupState() }
        }

        private func closePopup(_ popup: WKWebView) {
            guard let index = popups.firstIndex(of: popup) else { return }
            popups.remove(at: index)
            removePopup(popup)
            syncPopupState()
            if popups.isEmpty, let settledMainURL {
                parent.onNavigate(parent.attempt, settledMainURL)
            }
        }

        private func removePopup(_ popup: WKWebView) {
            popup.stopLoading()
            popup.navigationDelegate = nil
            popup.uiDelegate = nil
            popup.removeFromSuperview()
        }

        private func syncPopupState() {
            Task { [weak self] in
                guard let self, mainWebView != nil else { return }
                parent.onPopupState(!popups.isEmpty)
                parent.onLoading((popups.last ?? mainWebView)?.isLoading == true)
            }
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            if webView === (popups.last ?? mainWebView) { parent.onLoading(true) }
            guard webView === mainWebView else { return }
            mainNavigation = navigation
            settledMainURL = nil
            parent.onNavigating(parent.attempt)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard webView !== mainWebView || navigation === mainNavigation else { return }
            if webView === (popups.last ?? mainWebView) { parent.onLoading(false) }
            if webView === mainWebView {
                settledMainURL = webView.url
                parent.onLoaded(parent.attempt)
                if popups.isEmpty { parent.onNavigate(parent.attempt, webView.url) }
            }
            cookiesDidChange(in: webView.configuration.websiteDataStore.httpCookieStore)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
            guard webView !== mainWebView || navigation === mainNavigation else { return }
            failed(webView, error: error)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                     withError error: any Error) {
            guard webView !== mainWebView || navigation === mainNavigation else { return }
            failed(webView, error: error)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            if webView === mainWebView {
                parent.onLoading(false)
                mainNavigation = nil
                settledMainURL = nil
                closeAllPopups()
                parent.onFailed(parent.attempt, false)
            } else {
                closePopup(webView)
            }
        }

        private func failed(_ webView: WKWebView, error: any Error) {
            let urlError = error as? URLError
            if urlError?.code == .cancelled {
                if webView === (popups.last ?? mainWebView) { parent.onLoading(webView.isLoading) }
                return
            }
            if webView === mainWebView {
                parent.onLoading(false)
                parent.onFailed(parent.attempt, urlError?.meansOffline == true)
            } else {
                closePopup(webView)
            }
        }

        private func requiresEmail(_ url: URL?, in view: WKWebView, isMainFrame: Bool) -> Bool {
            guard PublicWebPage.isGoogleSignIn(url) else { return false }
            if isMainFrame {
                if view !== mainWebView { closePopup(view) }
                parent.onEmailRequired(parent.attempt)
            }
            return true
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            requiresEmail(action.request.url, in: webView, isMainFrame: action.targetFrame?.isMainFrame ?? true)
                ? .cancel : .allow
        }

        func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
            requiresEmail(response.response.url, in: webView, isMainFrame: response.isForMainFrame) ? .cancel : .allow
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            guard let mainWebView, !requiresEmail(navigationAction.request.url, in: webView, isMainFrame: true)
            else { return nil }
            let popup = WKWebView(frame: mainWebView.bounds, configuration: configuration)
            popup.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            popup.navigationDelegate = self
            popup.uiDelegate = self
            popup.allowsBackForwardNavigationGestures = true
            mainWebView.addSubview(popup)
            popups.append(popup)
            parent.onNavigating(parent.attempt)
            syncPopupState()
            return popup
        }

        func webViewDidClose(_ webView: WKWebView) {
            closePopup(webView)
        }

        func cookiesDidChange(in cookieStore: WKHTTPCookieStore) {
            let attempt = parent.attempt
            cookieTask?.cancel()
            cookieTask = Task {
                let header = parent.page.cookieHeader(from: await cookieStore.allCookies())
                guard !Task.isCancelled, mainWebView != nil, attempt == parent.attempt, !header.isEmpty else { return }
                parent.onCookies(attempt, header)
            }
        }

        func check(_ cookieStore: WKHTTPCookieStore) {
            let attempt = parent.attempt
            Task {
                let header = parent.page.cookieHeader(from: await cookieStore.allCookies())
                guard mainWebView != nil, attempt == parent.attempt else { return }
                parent.onChecked(attempt, header)
            }
        }
    }
}
#endif
