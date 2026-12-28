import SwiftUI

/// ホームの設定アイコン長押しで開く裏設定（詳細設定・試験的機能）シート。
public struct SecretSettingsSheet: View {
    public let debugLogEnabled: Bool
    public let onToggleDebugLog: (Bool) -> Void
    public let disableScreenshotProtection: Bool
    public let onToggleDisableScreenshotProtection: (Bool) -> Void
    public let onDismiss: () -> Void

    public init(
        debugLogEnabled: Bool,
        onToggleDebugLog: @escaping (Bool) -> Void,
        disableScreenshotProtection: Bool,
        onToggleDisableScreenshotProtection: @escaping (Bool) -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.debugLogEnabled = debugLogEnabled
        self.onToggleDebugLog = onToggleDebugLog
        self.disableScreenshotProtection = disableScreenshotProtection
        self.onToggleDisableScreenshotProtection = onToggleDisableScreenshotProtection
        self.onDismiss = onDismiss
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(
                        isOn: Binding(get: { debugLogEnabled }, set: onToggleDebugLog)
                    ) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("デバッグログを出力")
                                .font(.body)
                            Text("アプリの動作と失敗した段階を端末のログ（os.Logger）に出力します。ご優待番号は出力しません。デフォルトはOFFです。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Toggle(
                        isOn: Binding(
                            get: { disableScreenshotProtection },
                            set: onToggleDisableScreenshotProtection
                        )
                    ) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("スクリーンショット保護を無効化")
                                .font(.body)
                            Text("iOS アップデート等で画面が真っ暗になるなどの不具合が起きた場合のみ ON にしてください。デフォルトはOFFです。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section("診断情報（画面保護）") {
                    let diagnostics = SecureScreenDiagnostics.shared
                    LabeledContent("セキュアキャンバス") {
                        Text(diagnostics.isCanvasExtracted ? "抽出済み" : "未適用・フォールバック")
                            .foregroundStyle(.secondary)
                    }
                    LabeledContent("キャンバス種別") {
                        Text(diagnostics.lastCanvasClassName)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                    LabeledContent("スクリーンショット検知回数") {
                        Text("\(diagnostics.screenshotDetectedCount)")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("詳細設定（試験的機能）")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("閉じる", action: onDismiss)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
