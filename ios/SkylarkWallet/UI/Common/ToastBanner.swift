import Foundation
import Observation
import SwiftUI

public struct ToastMessage: Identifiable, Equatable {
    public let id = UUID()
    public let text: String
    public let actionLabel: String?
    public let duration: TimeInterval
    private let action: (() -> Void)?

    public init(
        text: String,
        actionLabel: String? = nil,
        duration: TimeInterval = 3.5,
        action: (() -> Void)? = nil
    ) {
        self.text = text
        self.actionLabel = actionLabel
        self.duration = duration
        self.action = action
    }

    public func performAction() {
        action?()
    }

    public static func == (lhs: ToastMessage, rhs: ToastMessage) -> Bool {
        lhs.id == rhs.id
    }
}

@MainActor
@Observable
public final class ToastCenter {
    public private(set) var current: ToastMessage?
    private var dismissTask: Task<Void, Never>?

    public init() {}

    public func show(
        _ text: String,
        actionLabel: String? = nil,
        long: Bool = false,
        action: (() -> Void)? = nil
    ) {
        let duration: TimeInterval = (long || actionLabel != nil) ? 5.5 : 3.2
        show(ToastMessage(text: text, actionLabel: actionLabel, duration: duration, action: action))
    }

    public func show(_ message: ToastMessage) {
        dismissTask?.cancel()
        withAnimation(.snappy(duration: 0.25)) {
            current = message
        }
        dismissTask = Task { [weak self] in
            let nanos = UInt64(max(message.duration, 1.0) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: nanos)
            guard !Task.isCancelled else { return }
            self?.dismiss()
        }
    }

    public func dismiss() {
        dismissTask?.cancel()
        dismissTask = nil
        withAnimation(.snappy(duration: 0.2)) {
            current = nil
        }
    }
}

/// Snackbar 相当のスワイプで閉じられるトーストバナー。
public struct ToastBannerOverlay: View {
    @Bindable private var center: ToastCenter
    private let bottomPadding: CGFloat
    @State private var dragOffset: CGFloat = 0

    public init(center: ToastCenter, bottomPadding: CGFloat = 16) {
        self.center = center
        self.bottomPadding = bottomPadding
    }

    public var body: some View {
        VStack {
            Spacer()
            if let toast = center.current {
                HStack(alignment: .center, spacing: 12) {
                    Text(toast.text)
                        .font(.subheadline)
                        .foregroundStyle(Color(.systemBackground))
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let label = toast.actionLabel {
                        Button {
                            toast.performAction()
                            center.dismiss()
                        } label: {
                            Text(label)
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 12)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .foregroundStyle(SkylarkColors.primary)
                        .padding(.vertical, -8)
                        .padding(.trailing, -6)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color(.label).opacity(0.92))
                        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
                )
                .padding(.horizontal, 16)
                .padding(.bottom, bottomPadding)
                .offset(y: dragOffset)
                .gesture(
                    DragGesture()
                        .onChanged { value in
                            if value.translation.height > 0 {
                                dragOffset = value.translation.height
                            }
                        }
                        .onEnded { value in
                            if value.translation.height > 40 {
                                center.dismiss()
                            }
                            dragOffset = 0
                        }
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.25), value: center.current)
        .allowsHitTesting(center.current != nil)
    }
}
