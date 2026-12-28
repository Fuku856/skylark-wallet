import Foundation
import SwiftSoup

/// 結果 HTML のバーコード画像を取得し、`data:` URI に置き換える。
/// 画像 URL がセッション依存でも後から（オフラインでも）表示できるよう、照会した WKWebView の Cookie を付けて取得する。
public final class BarcodeImageInliner: Sendable {
    public static let maxImageBytes = 2 * 1024 * 1024

    private let session: URLSession

    public init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.httpCookieAcceptPolicy = .never
            config.httpShouldSetCookies = false
            self.session = URLSession(configuration: config, delegate: SameOriginRedirectDelegate(), delegateQueue: nil)
        }
    }

    public func inline(html: String, pageUrl: URL, cookie: String?) async -> String {
        guard let doc = try? SwiftSoup.parse(html, pageUrl.absoluteString),
              let images = try? doc.select(ResultParser.selectorBarcodeImage).array(),
              !images.isEmpty
        else { return html }

        for img in images {
            guard let src = try? img.attr("src"),
                  !src.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !src.hasPrefix("data:"),
                  let targetUrl = URL(string: src, relativeTo: pageUrl)?.absoluteURL
            else { continue }

            // サイトの Cookie を他のホストや非 HTTPS へ送らない
            guard targetUrl.scheme?.lowercased() == "https",
                  targetUrl.host?.lowercased() == pageUrl.host?.lowercased(),
                  targetUrl.scheme?.lowercased() == pageUrl.scheme?.lowercased()
            else { continue }

            if let dataUri = await fetchAsDataUri(url: targetUrl, referer: pageUrl, cookie: cookie) {
                _ = try? img.attr("src", dataUri)
            }
        }
        return (try? doc.outerHtml()) ?? html
    }

    private func fetchAsDataUri(url: URL, referer: URL, cookie: String?) async -> String? {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(referer.absoluteString, forHTTPHeaderField: "Referer")
        request.setValue("image/*", forHTTPHeaderField: "Accept")
        if let cookie, !cookie.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            request.setValue(cookie, forHTTPHeaderField: "Cookie")
        }
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  data.count <= Self.maxImageBytes
            else { return nil }
            let mime = http.mimeType?.lowercased() ?? "image/png"
            guard mime.hasPrefix("image/") else { return nil }
            return "data:\(mime);base64,\(data.base64EncodedString())"
        } catch {
            DebugLog.log("lookup", "barcode image inline failed \(DebugLog.causeChain(error))")
            return nil
        }
    }
}

/// 別ホスト・非 HTTPS へのリダイレクトを拒否し、Cookie 漏洩を防ぐデリゲート。
private final class SameOriginRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard let original = task.originalRequest?.url,
              let next = request.url,
              next.scheme?.lowercased() == "https",
              next.host?.lowercased() == original.host?.lowercased(),
              next.port == original.port
        else {
            DebugLog.log("lookup", "blocked image redirect")
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
}
