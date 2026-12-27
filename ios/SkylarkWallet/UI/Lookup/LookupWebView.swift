import SwiftSoup
import SwiftUI
import WebKit

/// WKWebView で起きたことを RefreshViewModel へ伝えるコールバック群。
public struct LookupPageCallbacks {
    public let onInputReady: () -> Void
    public let onSubmitting: () -> Void
    public let onResultPage: (_ html: String, _ url: String, _ cookie: String?) -> Void
    public let onPageProblem: (_ problem: RefreshViewModel.PageProblem) -> Void

    public init(
        onInputReady: @escaping () -> Void,
        onSubmitting: @escaping () -> Void,
        onResultPage: @escaping (_ html: String, _ url: String, _ cookie: String?) -> Void,
        onPageProblem: @escaping (_ problem: RefreshViewModel.PageProblem) -> Void
    ) {
        self.onInputReady = onInputReady
        self.onSubmitting = onSubmitting
        self.onResultPage = onResultPage
        self.onPageProblem = onPageProblem
    }
}

/// セッション掃除の非同期完了と次回照会の load() 開始が競合しないよう直列化する。
private final class LookupSessionCleaner {
    static let shared = LookupSessionCleaner()

    private var pendingCompletions: [() -> Void] = []
    private var isClearing = false

    func clearSessionData() {
        let types: Set<String> = [
            WKWebsiteDataTypeCookies,
            WKWebsiteDataTypeLocalStorage,
            WKWebsiteDataTypeSessionStorage,
            WKWebsiteDataTypeIndexedDBDatabases,
        ]
        isClearing = true
        WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast) { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isClearing = false
                let callbacks = self.pendingCompletions
                self.pendingCompletions.removeAll()
                callbacks.forEach { $0() }
            }
        }
    }

    func runWhenReady(_ action: @escaping () -> Void) {
        if isClearing {
            pendingCompletions.append(action)
        } else {
            action()
        }
    }
}

/// サイトの入力画面を開き、loadKey が変わるたびに開き直す。
/// 画面から外れたら Cookie と DOM ストレージのみを消去し、公開静的ファイルの HTTP キャッシュは温存する。
public struct LookupWebView: UIViewRepresentable {
    public let code9: String
    public let agree: Bool
    public let loadKey: Int
    public let callbacks: LookupPageCallbacks

    public init(code9: String, agree: Bool, loadKey: Int, callbacks: LookupPageCallbacks) {
        self.code9 = code9
        self.agree = agree
        self.loadKey = loadKey
        self.callbacks = callbacks
    }

    public func makeCoordinator() -> LookupPageDriver {
        LookupPageDriver(callbacks: callbacks)
    }

    public func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.defaultWebpagePreferences.allowsContentJavaScript = true

        let webView = ObservingWKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = false
        webView.onWidthChanged = { [weak coordinator = context.coordinator] in
            coordinator?.updateAnchorScale()
        }

        context.coordinator.attach(webView: webView)
        context.coordinator.lastLoadKey = loadKey
        context.coordinator.load(code9: code9, agree: agree)
        return webView
    }

    public func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.callbacks = callbacks
        if context.coordinator.lastLoadKey != loadKey {
            context.coordinator.lastLoadKey = loadKey
            context.coordinator.load(code9: code9, agree: agree)
        }
    }

    public static func dismantleUIView(_ webView: WKWebView, coordinator: LookupPageDriver) {
        coordinator.release()
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.loadHTMLString("", baseURL: nil)
        Self.clearSessionData()
    }

    /// 公開静的ファイルの HTTP キャッシュを残し、Cookie と DOM ストレージだけを削除する。
    public static func clearSessionData() {
        LookupSessionCleaner.shared.clearSessionData()
    }
}

private final class ObservingWKWebView: WKWebView {
    private var lastWidth: CGFloat = 0
    var onWidthChanged: (() -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        if abs(bounds.width - lastWidth) > 0.5 {
            lastWidth = bounds.width
            onWidthChanged?()
        }
    }
}

/// 入力画面での自動操作を行うコーディネータ。JS ブリッジ（WKScriptMessageHandler）は使わない。
public final class LookupPageDriver: NSObject, WKNavigationDelegate, WKUIDelegate {
    private static let pollInterval: TimeInterval = 0.5
    private static let pageTimeout: TimeInterval = 30.0
    private static let resultImageBlockRuleId = "skylark-block-result-images"
    private static let resultImageBlockRules = """
    [
      {
        "trigger": {
          "url-filter": "^https://www\\\\.skylarkyutaiken\\\\.com/.*",
          "resource-type": ["image"]
        },
        "action": { "type": "block" }
      }
    ]
    """

    fileprivate var callbacks: LookupPageCallbacks
    fileprivate var lastLoadKey: Int?

    private weak var webView: WKWebView?
    private var generation = 0
    private var code9: String?
    private var agree = false
    private var inputHandled = false
    private var submitted = false
    private var resultHandled = false
    private var failed = false

    private var pollWorkItem: DispatchWorkItem?
    private var timeoutWorkItem: DispatchWorkItem?
    private var blockImagesRuleList: WKContentRuleList?

    init(callbacks: LookupPageCallbacks) {
        self.callbacks = callbacks
        super.init()
    }

    func attach(webView: WKWebView) {
        self.webView = webView
        WKContentRuleListStore.default()?.compileContentRuleList(
            forIdentifier: Self.resultImageBlockRuleId,
            encodedContentRuleList: Self.resultImageBlockRules
        ) { [weak self] ruleList, _ in
            DispatchQueue.main.async {
                self?.blockImagesRuleList = ruleList
            }
        }
    }

    func load(code9: String, agree: Bool) {
        generation += 1
        cancelPoll()
        cancelTimeout()
        self.code9 = code9
        self.agree = agree
        inputHandled = false
        submitted = false
        resultHandled = false
        failed = false

        setResultImageBlocking(enabled: false)
        scheduleTimeout()

        guard let webView, let url = URL(string: LookupHost.inputUrl) else { return }
        let gen = generation
        webView.stopLoading()
        LookupSessionCleaner.shared.runWhenReady { [weak self, weak webView] in
            guard let self, let webView, gen == self.generation, !self.failed else { return }
            webView.load(URLRequest(url: url))
        }
    }

    func release() {
        generation += 1
        cancelPoll()
        cancelTimeout()
        setResultImageBlocking(enabled: false)
    }

    func updateAnchorScale() {
        guard inputHandled, !submitted, !failed, let webView,
              LookupHost.isAllowed(webView.url?.absoluteString)
        else { return }
        webView.evaluateJavaScript(LookupScript.updateAnchorScale(viewWidthPt: currentWidthPt()), completionHandler: nil)
    }

    // MARK: - WKUIDelegate

    public func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        // 新規ウィンドウ（target="_blank" 等）は開かせない
        DebugLog.log("lookup", "blocked new window request")
        return nil
    }

    // MARK: - WKNavigationDelegate

    public func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        // reCAPTCHA の iframe などサブフレームの遷移は止めない
        if let targetFrame = navigationAction.targetFrame, !targetFrame.isMainFrame {
            decisionHandler(.allow)
            return
        }
        let urlString = navigationAction.request.url?.absoluteString
        let allowed = LookupHost.isAllowed(urlString)
        if !allowed {
            DebugLog.log("lookup", "blocked navigation host=\(navigationAction.request.url?.host ?? "?")")
        }
        decisionHandler(allowed ? .allow : .cancel)
    }

    public func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
    ) {
        if navigationResponse.isForMainFrame,
           let http = navigationResponse.response as? HTTPURLResponse,
           let problem = Self.httpErrorProblem(statusCode: http.statusCode) {
            DebugLog.log("lookup", "http error status=\(http.statusCode)")
            decisionHandler(.cancel)
            fail(problem)
            return
        }
        decisionHandler(.allow)
    }

    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        handlePageFinished(urlString: webView.url?.absoluteString)
    }

    public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleLoadError(error)
    }

    public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handleLoadError(error)
    }

    public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        DebugLog.log("lookup", "web content process terminated")
        fail(.unexpected)
    }

    private func handleLoadError(_ error: Error) {
        let nsError = error as NSError
        // 意図したキャンセル（遷移遮断や再読み込み）は無視する
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return }
        if nsError.domain == "WebKitErrorDomain" && nsError.code == 102 { return }
        DebugLog.log("lookup", "load error domain=\(nsError.domain) code=\(nsError.code)")
        fail(.network)
    }

    // MARK: - Page Handling

    private func handlePageFinished(urlString: String?) {
        let allowed = LookupHost.isAllowed(urlString)
        let path = urlString.flatMap { URL(string: $0)?.path } ?? "?"
        DebugLog.log("lookup", "page finished allowed=\(allowed) path=\(path) submitted=\(submitted)")

        guard !failed, let urlString, allowed, let webView else { return }
        if submitted {
            if resultHandled { return }
            resultHandled = true
        } else {
            if inputHandled { return }
            inputHandled = true
        }

        let gen = generation
        webView.evaluateJavaScript(LookupScript.outerHtml) { [weak self] raw, error in
            guard let self, gen == self.generation else { return }
            guard error == nil, let html = raw as? String else {
                DebugLog.log("lookup", "outer html unavailable")
                self.fail(.unexpected)
                return
            }

            if self.submitted {
                if self.isBlankDocument(html) {
                    DebugLog.log("lookup", "blank result page length=\(html.count)")
                    self.resultHandled = false
                    return
                }
                self.cancelPoll()
                self.cancelTimeout()
                self.collectCookies(for: urlString) { [weak self] cookieHeader in
                    guard let self, gen == self.generation else { return }
                    self.callbacks.onResultPage(html, urlString, cookieHeader)
                }
            } else {
                self.handleInputPage(html: html, gen: gen)
            }
        }
    }

    private func handleInputPage(html: String, gen: Int) {
        guard let doc = try? SwiftSoup.parse(html) else {
            fail(.unexpected)
            return
        }
        if ResultParser.isMaintenance(doc: doc) {
            fail(.maintenance)
            return
        }
        if !ResultParser.isInputForm(doc: doc) {
            if isBlankDocument(html) {
                inputHandled = false
                return
            }
            DebugLog.log("lookup", "not input page length=\(html.count)")
            fail(.unexpected)
            return
        }

        cancelTimeout()
        guard let code = code9,
              let script = LookupScript.fill(code9: code, agree: agree, viewWidthPt: currentWidthPt()),
              let webView
        else {
            fail(.unexpected)
            return
        }

        webView.evaluateJavaScript(script) { [weak self] raw, _ in
            guard let self, gen == self.generation else { return }
            let result = raw as? String
            guard result == LookupScript.resultOk else {
                DebugLog.log("lookup", "fill result=\(result ?? "nil")")
                self.fail(.unexpected)
                return
            }
            self.callbacks.onInputReady()
            self.schedulePoll(gen: gen)
        }
    }

    private func schedulePoll(gen: Int) {
        cancelPoll()
        let item = DispatchWorkItem { [weak self] in
            self?.checkToken(gen: gen)
        }
        pollWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.pollInterval, execute: item)
    }

    private func checkToken(gen: Int) {
        guard gen == generation, !submitted, let webView else { return }
        webView.evaluateJavaScript(LookupScript.tokenReady) { [weak self] raw, _ in
            guard let self, gen == self.generation, !self.submitted else { return }
            let ready = (raw as? Bool) ?? ((raw as? NSNumber)?.boolValue ?? false)
            if ready {
                self.submit(gen: gen)
            } else {
                self.schedulePoll(gen: gen)
            }
        }
    }

    private func submit(gen: Int) {
        guard let webView else { return }
        submitted = true
        setResultImageBlocking(enabled: true)
        scheduleTimeout()
        callbacks.onSubmitting()

        webView.evaluateJavaScript(LookupScript.submit) { [weak self] raw, _ in
            guard let self, gen == self.generation else { return }
            let result = raw as? String
            switch result {
            case LookupScript.resultOk:
                break
            case LookupScript.resultNoToken:
                // 送る直前にトークンの期限が切れた。もう一度チェックしてもらう
                self.submitted = false
                self.setResultImageBlocking(enabled: false)
                self.cancelTimeout()
                self.callbacks.onInputReady()
                self.schedulePoll(gen: gen)
            default:
                DebugLog.log("lookup", "submit result=\(result ?? "nil")")
                self.fail(.unexpected)
            }
        }
    }

    private func collectCookies(for urlString: String, completion: @escaping (String?) -> Void) {
        guard let webView, let targetUrl = URL(string: urlString), let host = targetUrl.host?.lowercased() else {
            completion(nil)
            return
        }
        let isHttps = targetUrl.scheme?.lowercased() == "https"
        let targetPath = targetUrl.path.isEmpty ? "/" : targetUrl.path
        let now = Date()
        webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
            let header = cookies
                .filter { cookie in
                    if let expires = cookie.expiresDate, expires < now { return false }
                    if cookie.isSecure && !isHttps { return false }
                    let domain = cookie.domain.lowercased()
                    let domainMatch = domain == host || (domain.hasPrefix(".") && host.hasSuffix(domain)) || host.hasSuffix(".\(domain)")
                    guard domainMatch else { return false }
                    let path = cookie.path.isEmpty ? "/" : cookie.path
                    return path == "/" || targetPath == path || targetPath.hasPrefix(path.hasSuffix("/") ? path : "\(path)/")
                }
                .map { "\($0.name)=\($0.value)" }
                .joined(separator: "; ")
            DispatchQueue.main.async {
                completion(header.isEmpty ? nil : header)
            }
        }
    }

    private func setResultImageBlocking(enabled: Bool) {
        guard let controller = webView?.configuration.userContentController,
              let ruleList = blockImagesRuleList
        else { return }
        if enabled {
            controller.add(ruleList)
        } else {
            controller.remove(ruleList)
        }
    }

    private func scheduleTimeout() {
        cancelTimeout()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            DebugLog.log("lookup", "page timeout submitted=\(self.submitted)")
            self.fail(.unexpected)
        }
        timeoutWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.pageTimeout, execute: item)
    }

    private func cancelPoll() {
        pollWorkItem?.cancel()
        pollWorkItem = nil
    }

    private func cancelTimeout() {
        timeoutWorkItem?.cancel()
        timeoutWorkItem = nil
    }

    private func fail(_ problem: RefreshViewModel.PageProblem) {
        guard !failed else { return }
        failed = true
        generation += 1
        cancelPoll()
        cancelTimeout()
        setResultImageBlocking(enabled: false)
        callbacks.onPageProblem(problem)
    }

    private func currentWidthPt() -> Float {
        let width = webView?.bounds.width ?? 0
        if width > 0 { return Float(width) }
        return Float(UIScreen.main.bounds.width)
    }

    private func isBlankDocument(_ html: String) -> Bool {
        guard let doc = try? SwiftSoup.parse(html), let body = doc.body() else { return true }
        return body.children().size() == 0
    }

    public static func httpErrorProblem(statusCode: Int) -> RefreshViewModel.PageProblem? {
        switch statusCode {
        case 403, 429: return .rateLimited
        case 503: return .maintenance
        default: return nil
        }
    }
}
