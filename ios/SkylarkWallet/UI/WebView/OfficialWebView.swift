import SwiftUI
import WebKit

/// 照会で保存した結果 HTML（公式画面）を表示する（Android 版 OfficialWebViewScreen.kt 準拠）。
public struct OfficialWebView: View {
    let voucherId: String
    let repository: any VoucherRepositoryProtocol
    let disableScreenshotProtection: Bool

    @State private var loading = true
    @State private var html: String?
    @State private var checkedAt: Int64?

    public init(
        voucherId: String,
        repository: any VoucherRepositoryProtocol,
        disableScreenshotProtection: Bool
    ) {
        self.voucherId = voucherId
        self.repository = repository
        self.disableScreenshotProtection = disableScreenshotProtection
    }

    public var body: some View {
        VStack(spacing: 0) {
            if loading {
                Spacer()
                ProgressView()
                Spacer()
            } else if let html {
                if let checkedAt {
                    Text("\(Format.dateTime(checkedAt)) に照会したときの画面です")
                        .font(.caption)
                        .foregroundStyle(SkylarkColors.onPrimaryContainer)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(SkylarkColors.primaryContainer)
                }
                OfficialSnapshotWKWebView(html: html)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Spacer()
                Text("保存済みの画面がありません。")
                    .foregroundStyle(.secondary)
                Spacer()
            }
        }
        .secureScreen(
            active: true,
            disableScreenshotProtection: disableScreenshotProtection
        )
        .navigationTitle("公式画面")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            let voucher = await repository.getVoucher(id: voucherId)
            checkedAt = voucher?.balanceCheckedAt ?? voucher?.lastUpdatedAt
            html = await repository.getResultHtml(id: voucherId)
            loading = false
        }
    }
}

/// 保存済み HTML 表示での遷移可否判定（初期ロードの 1 回のみ許可し、JS リダイレクト等を遮断）。
public enum OfficialSnapshotNavigationPolicy {
    public static func shouldAllow(
        didInitialLoad: Bool,
        isMainFrame: Bool,
        navigationType: WKNavigationType,
        urlString: String?
    ) -> Bool {
        guard !didInitialLoad, isMainFrame, navigationType == .other else {
            return false
        }
        return urlString == "about:blank" || LookupHost.isAllowed(urlString)
    }
}

private struct OfficialSnapshotWKWebView: UIViewRepresentable {
    let html: String

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.defaultWebpagePreferences.allowsContentJavaScript = true

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.loadHTMLString(html, baseURL: URL(string: "https://\(LookupHost.host)/"))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.loadHTMLString("", baseURL: nil)
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        private var didInitialLoad = false

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            let isMainFrame = navigationAction.targetFrame?.isMainFrame ?? false
            let allowed = OfficialSnapshotNavigationPolicy.shouldAllow(
                didInitialLoad: didInitialLoad,
                isMainFrame: isMainFrame,
                navigationType: navigationAction.navigationType,
                urlString: navigationAction.request.url?.absoluteString
            )
            if allowed {
                didInitialLoad = true
                decisionHandler(.allow)
            } else {
                decisionHandler(.cancel)
            }
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            nil
        }
    }
}
