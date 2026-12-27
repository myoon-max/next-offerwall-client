#if canImport(UIKit)
import UIKit
import WebKit

/// Full-screen screen that shows an offerwall's own web page, unchanged.
/// Opened by `NextOfferwall.show`; apps do not create it directly.
///
/// - The page is not loaded before the button is tapped.
/// - Cookies and the page's own storage are kept between openings.
/// - The web cache is not used: it is emptied when the screen opens and again after every page that finished loading,
///   so no page is ever built from something stored earlier. (WKWebView has no "do not use the cache" setting.)
/// - The one button at the top works like the back button on Android: back inside the web page,
///   and it closes the screen on the first page or on a page the server marked as "done".
final class NextOfferwallViewController: UIViewController, WKNavigationDelegate, WKUIDelegate {
    private static let cacheTypes: Set<String> = [WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache]
    private static let maxRecoveries = 3

    private let request: WebScreenRequest
    private let firstUrl: URL
    private weak var core: Core?
    private weak var platform: IosPlatform?

    private(set) var webView: WKWebView?
    private let backButton = UIButton(type: .system)
    private var loadStarted = false
    private var firstLoadDone = false
    private var firstLoadFailed = false
    /// A link of the page was stopped here (sent outside or blocked) before the first page was shown.
    private var stoppedALinkOurselves = false
    private var shownSent = false
    private var closeHandled = false
    private var recoveries = 0
    private var foregroundObserver: NSObjectProtocol?
    private var canGoBackObservation: NSKeyValueObservation?

    init(request: WebScreenRequest, url: URL, core: Core?, platform: IosPlatform?) {
        self.request = request
        self.firstUrl = url
        self.core = core
        self.platform = platform
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    deinit {
        if let o = foregroundObserver { NotificationCenter.default.removeObserver(o) }
    }

    #if NEXT_OFFERWALL_TESTING
    /// Tests only: the web page screen that was opened last and is still there.
    static weak var current: NextOfferwallViewController?
    #endif

    /// The band at the top follows the system appearance (white in light mode, dark in dark mode),
    /// and so do the clock and battery.
    override var preferredStatusBarStyle: UIStatusBarStyle {
        return .default
    }

    /// The button's color: dark gray in light mode, light gray in dark mode.
    private static let iconColor = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor.lightGray : UIColor.darkGray
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        let bar = UIView()
        bar.backgroundColor = .systemBackground
        bar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bar)

        backButton.translatesAutoresizingMaskIntoConstraints = false
        backButton.tintColor = NextOfferwallViewController.iconColor
        backButton.accessibilityIdentifier = "next_offerwall_back"
        backButton.addTarget(self, action: #selector(backTapped), for: .touchUpInside)
        bar.addSubview(backButton)

        let web = WKWebView(frame: .zero, configuration: NextOfferwallViewController.webConfiguration())
        web.translatesAutoresizingMaskIntoConstraints = false
        web.navigationDelegate = self
        web.uiDelegate = self
        web.accessibilityIdentifier = "next_offerwall_web"
        view.addSubview(web)
        webView = web

        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: safe.topAnchor),
            bar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bar.heightAnchor.constraint(equalToConstant: 44),
            backButton.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 4),
            backButton.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            backButton.widthAnchor.constraint(equalToConstant: 44),
            backButton.heightAnchor.constraint(equalToConstant: 44),
            web.topAnchor.constraint(equalTo: bar.bottomAnchor),
            web.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            web.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        canGoBackObservation = web.observe(\.canGoBack, options: [.initial, .new]) { [weak self] _, _ in
            DispatchQueue.main.async { self?.updateBackButton() }
        }
        foregroundObserver = NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            self?.checkPageAfterComingBack()
        }
        #if NEXT_OFFERWALL_TESTING
        NextOfferwallViewController.current = self
        #endif
        startFirstLoad()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        // Gone for good (not merely covered by a file picker or another screen of the page).
        if isBeingDismissed || presentingViewController == nil { closed() }
    }

    // ------------------------------------------------------------------ loading

    /// Empties the web cache, then loads the page. Cookies and page storage are not touched.
    private func startFirstLoad() {
        // The page loads even if the cache answer never comes.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in self?.loadFirstPage() }
        emptyCache { [weak self] in self?.loadFirstPage() }
    }

    /// Removes everything the web cache holds (disk and memory) for web views of this app. Nothing else is removed.
    private func emptyCache(then done: (() -> Void)? = nil) {
        WKWebsiteDataStore.default().removeData(ofTypes: NextOfferwallViewController.cacheTypes, modifiedSince: Date(timeIntervalSince1970: 0)) {
            done?()
        }
    }

    private func loadFirstPage() {
        if loadStarted { return }
        loadStarted = true
        webView?.load(URLRequest(url: firstUrl, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60))
        // WebKit refuses a few addresses by itself (for example some port numbers) and then reports nothing:
        // no error, an empty page. A slow page is still "loading" at this point and is left alone.
        DispatchQueue.main.asyncAfter(deadline: .now() + NextOfferwallViewController.notLoadingCheckSeconds) { [weak self] in
            self?.failIfNothingIsLoading()
        }
    }

    private static let notLoadingCheckSeconds: Double = 2

    /// True when the page shows nothing that was asked for: no address, or the empty page.
    private func showsEmptyPage(_ web: WKWebView) -> Bool {
        guard let url = web.url else { return true }
        return url.scheme?.lowercased() == "about"
    }

    /// The settings of the web view of an offerwall page.
    static func webConfiguration() -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        // Cookies and the page's own storage stay between openings.
        configuration.websiteDataStore = WKWebsiteDataStore.default()
        // Offerwall pages are made for phones. On an iPad a web view asks for the desktop page by default and presents
        // itself as a Mac; the mobile page is asked for instead. On an iPhone this is what a web view does anyway.
        configuration.defaultWebpagePreferences.preferredContentMode = .mobile
        return configuration
    }

    private func failIfNothingIsLoading() {
        guard let web = webView, !closeHandled, !firstLoadDone, !firstLoadFailed, !stoppedALinkOurselves else { return }
        if !web.isLoading && showsEmptyPage(web) {
            Log.d("the first page did not start to load; the default offerwall opens instead")
            fail("load_error")
        }
    }

    private func fail(_ reason: String) {
        if firstLoadDone || firstLoadFailed { return }
        firstLoadFailed = true
        core?.onWebviewPageError(wall: request.wall, decisionId: request.decisionId, isDefault: request.isDefault, reason: reason)
        close()
    }

    private func close() {
        if presentingViewController != nil {
            dismiss(animated: true, completion: nil)
        } else {
            closed()
        }
    }

    /// Runs once when the screen is gone.
    private func closed() {
        if closeHandled { return }
        closeHandled = true
        if shownSent { core?.onWebviewEvent(request.decisionId, "closed", request.wall, nil) }
        webView?.stopLoading()
        webView?.navigationDelegate = nil
        webView?.uiDelegate = nil
        core?.webScreenClosed()
    }

    // ------------------------------------------------------------------ back

    private func currentPageIsDone() -> Bool {
        let current = webView?.url?.absoluteString ?? ""
        return request.closeOnBack.contains { !$0.isEmpty && current.contains($0) }
    }

    private func updateBackButton() {
        let goesBack = (webView?.canGoBack ?? false) && !currentPageIsDone()
        if let image = UIImage(systemName: goesBack ? "chevron.left" : "xmark") {
            backButton.setTitle(nil, for: .normal)
            backButton.setImage(image, for: .normal)
        } else {
            backButton.setImage(nil, for: .normal)
            backButton.setTitle(goesBack ? "<" : "X", for: .normal)
        }
        backButton.accessibilityLabel = goesBack ? "Back" : "Close"
    }

    /// Back goes back inside the web page. It closes the screen on the first page or on a page the server marked as "done".
    @objc private func backTapped() {
        handleBack()
    }

    func handleBack() {
        guard let web = webView else { return close() }
        if currentPageIsDone() || !web.canGoBack { close() } else { web.goBack() }
    }

    // ------------------------------------------------------------------ links

    /// Returns true when the link was handled here (sent to the system or blocked) and must not load in the page.
    private func route(_ url: URL?, mainFrame: Bool) -> Bool {
        guard let text = url?.absoluteString, !text.isEmpty else { return false }
        switch NavRules.decide(text, externalRules: request.externalRules, blockSchemes: request.blockSchemes) {
        case .block:
            if !firstLoadDone { stoppedALinkOurselves = true }
            return true
        case .inApp:
            return false
        case .external:
            // Web addresses inside a frame of the page stay there; only the page itself or app links leave.
            let lower = text.lowercased()
            if !mainFrame && (lower.hasPrefix("http://") || lower.hasPrefix("https://")) { return false }
            if !firstLoadDone { stoppedALinkOurselves = true }
            openOutside(text)
            return true
        }
    }

    private func openOutside(_ text: String) {
        let scheme = NavRules.scheme(text)
        let host = NavRules.host(text)
        let wall = request.wall
        let decisionId = request.decisionId
        let report: (Bool) -> Void = { [weak core = self.core] opened in
            let detail: [String: Any?] = ["scheme": scheme, "host": host.isEmpty ? nil : host, "opened": opened]
            core?.onWebviewEvent(decisionId, "external_open", wall, detail)
        }
        guard let url = URL(string: text), let platform = platform else {
            Log.w("no app on this device can open a \"\(scheme)\" link")
            report(false)
            return
        }
        platform.openUrl(url) { opened in
            if !opened { Log.w("no app on this device can open a \"\(scheme)\" link") }
            report(opened)
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let url = navigationAction.request.url
        guard let target = navigationAction.targetFrame else {
            // A link that asks for a new window: there is one screen, so it is handled as a link of the page itself.
            if !route(url, mainFrame: true) { webView.load(navigationAction.request) }
            decisionHandler(.cancel)
            return
        }
        decisionHandler(route(url, mainFrame: target.isMainFrame) ? .cancel : .allow)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        if !route(navigationAction.request.url, mainFrame: true) { webView.load(navigationAction.request) }
        return nil
    }

    // ------------------------------------------------------------------ message boxes of the page (alert, confirm, prompt)

    /// Shows a message box of the page. `fallback` runs instead when no box can be shown right now.
    /// The page always gets its answer exactly once: WebKit ends the app if an answer is never given.
    private func showBox(_ box: UIAlertController, fallback: @escaping () -> Void) {
        if closeHandled || viewIfLoaded?.window == nil || presentedViewController != nil || isBeingDismissed {
            fallback()
            return
        }
        present(box, animated: true, completion: nil)
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping () -> Void) {
        let box = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        box.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        showBox(box, fallback: completionHandler)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (Bool) -> Void) {
        let box = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        box.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(false) })
        box.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
        showBox(box) { completionHandler(false) }
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        let box = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
        box.addTextField { field in field.text = defaultText }
        box.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(nil) })
        box.addAction(UIAlertAction(title: "OK", style: .default) { [weak box] _ in completionHandler(box?.textFields?.first?.text ?? "") })
        showBox(box) { completionHandler(nil) }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        if navigationResponse.isForMainFrame, let http = navigationResponse.response as? HTTPURLResponse, http.statusCode >= 400,
           !firstLoadDone, !firstLoadFailed {
            decisionHandler(.cancel)
            fail("http_\(http.statusCode)")
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        updateBackButton()
        // Whatever this page stored in the cache is gone before the next page is asked for.
        emptyCache()
        if firstLoadFailed || firstLoadDone { return }
        // "Finished" with the empty page instead of the address that was asked for: WebKit refused the address.
        if !stoppedALinkOurselves && showsEmptyPage(webView) {
            Log.d("the first page ended as an empty page; the default offerwall opens instead")
            fail("load_error")
            return
        }
        firstLoadDone = true
        if !shownSent {
            shownSent = true
            core?.onWebviewEvent(request.decisionId, "screen_shown", request.wall, nil)
        }
    }

    /// A link we stopped ourselves (sent outside or blocked) also arrives here; that is not a page error.
    private func isOurOwnStop(_ error: Error) -> Bool {
        let e = error as NSError
        if e.domain == NSURLErrorDomain && e.code == NSURLErrorCancelled { return true }
        return e.domain == "WebKitErrorDomain" && e.code == 102
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if !isOurOwnStop(error) { fail("load_error") }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if !isOurOwnStop(error) { fail("load_error") }
    }

    // ------------------------------------------------------------------ a page that went blank

    /// The system ended the page's process (low memory, or while the app was in the background). The page would stay blank.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        Log.d("the web page's process ended; the page opens again")
        recover()
    }

    /// Opens the page again. What was already reported for this screen is not reported a second time.
    func recover() {
        guard let web = webView, !closeHandled else { return }
        recoveries += 1
        if recoveries > NextOfferwallViewController.maxRecoveries {
            // The page keeps ending. Never leave the user on a blank screen.
            if firstLoadDone { close() } else { fail("renderer_gone") }
            return
        }
        if web.url != nil {
            // Asked from the server again, never from the cache (the cache is not used in this screen).
            web.reloadFromOrigin()
        } else {
            web.load(URLRequest(url: firstUrl, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60))
        }
    }

    private func checkPageAfterComingBack() {
        guard let web = webView, loadStarted, !closeHandled else { return }
        // A page whose process is gone cannot answer.
        web.evaluateJavaScript("1") { [weak self] _, error in
            guard let self = self, let error = error else { return }
            let e = error as NSError
            if e.domain == WKErrorDomain && (e.code == WKError.Code.webContentProcessTerminated.rawValue || e.code == WKError.Code.webViewInvalidated.rawValue) {
                Log.d("the web page did not answer after the app came back; the page opens again")
                self.recover()
            }
        }
    }
}
#endif
