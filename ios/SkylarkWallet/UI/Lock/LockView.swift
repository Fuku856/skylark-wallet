import SwiftUI

/// 起動時／復帰時のロック解除画面（Android 版 LockScreen.kt 準拠）。
public struct LockView: View {
    public let authenticating: Bool
    public let onUnlock: () -> Void
    @State private var prompted = false

    public init(authenticating: Bool, onUnlock: @escaping () -> Void) {
        self.authenticating = authenticating
        self.onUnlock = onUnlock
    }

    public var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "lock.fill")
                .font(.system(size: 56))
                .foregroundStyle(SkylarkColors.primary)
            Text("ロックされています")
                .font(.title2.weight(.semibold))
            Button(action: onUnlock) {
                Text("ロックを解除")
                    .font(.body.weight(.semibold))
                    .frame(minWidth: 160)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(SkylarkColors.primary)
            .disabled(authenticating)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(SkylarkColors.pageBackground.ignoresSafeArea())
        .task(id: authenticating) {
            if !authenticating && !prompted {
                prompted = true
                onUnlock()
            }
        }
    }
}
