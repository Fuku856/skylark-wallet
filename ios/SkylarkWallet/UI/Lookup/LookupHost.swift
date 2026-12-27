import Foundation

/// 照会の WKWebView で開いてよいページ。サイトのページ以外へは遷移させず、JS も注入しない。
public enum LookupHost {
    public static let host = "www.skylarkyutaiken.com"
    public static let inputUrl = "https://\(host)/input"

    /// https かつサイトのホストなら true。ポート指定やユーザー情報付きの URL は認めない。
    public static func isAllowed(_ urlString: String?) -> Bool {
        guard let urlString,
              !urlString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let components = URLComponents(string: urlString),
              let scheme = components.scheme,
              let host = components.host
        else { return false }

        return scheme.lowercased() == "https"
            && host.lowercased() == Self.host
            && components.port == nil
            && components.user == nil
            && components.password == nil
    }
}
