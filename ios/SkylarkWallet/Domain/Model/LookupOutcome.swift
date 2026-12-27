import Foundation

/// 1回の照会（送信後の結果ページ）の結果。
public enum LookupOutcome: Equatable, Sendable {
    /// 照会成功。html は WebView 表示用に画像を埋め込んだ結果 HTML。
    case success(result: VoucherResult, html: String)
    /// 認証（reCAPTCHA）が通らず入力画面が再表示された。入力画面を開き直して、もう一度チェックしてもらう。
    case captchaMismatch(message: String?)
    /// ご優待番号が無効だった。
    case invalidCode(message: String?)
    /// サイトがこのご優待番号の取り扱いを一時停止している。message はサイトの案内（問い合わせ先を含む）。
    case suspended(message: String)
    /// サイトがメンテナンス中。
    case maintenance
    /// 結果画面を解析できなかった（サイトの仕様変更の可能性）。
    case parseFailure
}
