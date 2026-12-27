import SwiftUI
import UIKit
import WebKit

/// 入力フォームなどを除き、利用規約の見出しと本文だけをスマホ幅で表示するスクリプト。
private let showTermsOnlyScript = """
(function () {
  var anchor = document.querySelector('a[name="riyoukiyaku"]');
  if (!anchor) return;
  var heading = anchor.nextElementSibling;
  var body = heading && heading.nextElementSibling;
  if (!heading || !body) return;
  var viewport = document.querySelector('meta[name="viewport"]');
  if (!viewport) {
    viewport = document.createElement('meta');
    viewport.name = 'viewport';
    document.head.appendChild(viewport);
  }
  viewport.content = 'width=device-width, initial-scale=1';
  body.style.maxHeight = 'none';
  body.style.overflow = 'visible';
  var wrapper = document.createElement('div');
  wrapper.style.cssText = 'padding:16px;font-size:15px;line-height:1.7;word-break:break-all;';
  heading.style.cssText = 'font-size:18px;margin:0 0 12px;';
  wrapper.appendChild(heading);
  wrapper.appendChild(body);
  document.body.innerHTML = '';
  document.body.style.cssText = 'margin:0;min-width:0;width:auto;';
  document.body.appendChild(wrapper);
  window.scrollTo(0, 0);
})();
"""

/// サイトの利用規約をアプリ内で表示する。サイト外へのリンクは外部 Safari で開く。
public struct TermsWebView: View {
    @State private var loading = true

    public init() {}

    public var body: some View {
        ZStack(alignment: .top) {
            TermsWKWebViewRepresentable(onLoadingChange: { loading = $0 })
                .ignoresSafeArea(edges: .bottom)
            if loading {
                ProgressView()
                    .progressViewStyle(.linear)
                    .tint(SkylarkColors.primary)
            }
        }
        .navigationTitle("利用規約")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct TermsWKWebViewRepresentable: UIViewRepresentable {
    let onLoadingChange: (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onLoadingChange: onLoadingChange)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.defaultWebpagePreferences.allowsContentJavaScript = true

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        if let url = URL(string: skylarkTermsUrl) {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        context.coordinator.onLoadingChange = onLoadingChange
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var onLoadingChange: (Bool) -> Void

        init(onLoadingChange: @escaping (Bool) -> Void) {
            self.onLoadingChange = onLoadingChange
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if navigationAction.navigationType == .linkActivated,
               let url = navigationAction.request.url,
               let scheme = url.scheme?.lowercased(),
               scheme == "https" || scheme == "http" {
                UIApplication.shared.open(url)
            }
            return nil
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            // reCAPTCHA などのサブフレームは外部ブラウザを開かずに静かに遮断する
            if let targetFrame = navigationAction.targetFrame, !targetFrame.isMainFrame {
                decisionHandler(.cancel)
                return
            }
            guard let url = navigationAction.request.url else {
                decisionHandler(.cancel)
                return
            }
            if LookupHost.isAllowed(url.absoluteString) {
                decisionHandler(.allow)
                return
            }
            // ユーザーが実際にリンクをタップしたときだけ外部 Safari で開く
            if navigationAction.navigationType == .linkActivated,
               let scheme = url.scheme?.lowercased(),
               scheme == "https" || scheme == "http" {
                UIApplication.shared.open(url)
            }
            decisionHandler(.cancel)
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            onLoadingChange(true)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            webView.evaluateJavaScript(showTermsOnlyScript, completionHandler: nil)
            onLoadingChange(false)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            onLoadingChange(false)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            onLoadingChange(false)
        }
    }
}
