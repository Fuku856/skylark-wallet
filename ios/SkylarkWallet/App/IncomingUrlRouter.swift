import Foundation

/// 外部からアプリへ渡された URL の処理種別。
public enum IncomingUrlAction: Equatable, Sendable {
    case importText(String)
    case importBackupFile(URL)
}

/// `skylarkwallet://import?text=...` および `.skwb` ファイル URL の振り分けを行う純粋ロジック。
public enum IncomingUrlRouter {
    public static func parse(_ url: URL) -> IncomingUrlAction? {
        if url.isFileURL, !url.hasDirectoryPath, url.pathExtension.lowercased() == BackupManager.fileExtension {
            return .importBackupFile(url)
        }
        guard url.scheme?.lowercased() == "skylarkwallet",
              url.host?.lowercased() == "import",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let rawText = components.queryItems?.first(where: { $0.name == "text" })?.value
        else { return nil }

        let trimmed = String(rawText.prefix(CodeExtractor.maxInputLength))
        guard !trimmed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return .importText(trimmed)
    }
}
