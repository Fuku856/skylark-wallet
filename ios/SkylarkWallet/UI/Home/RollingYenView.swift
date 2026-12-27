import SwiftUI

/// 金額が変化したときに数値をロール表示するビュー。
public struct RollingYenView: View {
    public let amount: Int
    public let font: Font

    public init(amount: Int, font: Font) {
        self.amount = amount
        self.font = font
    }

    public var body: some View {
        Text(Format.yen(amount))
            .font(font.monospacedDigit())
            .contentTransition(.numericText(value: Double(amount)))
            .animation(.snappy(duration: 0.45), value: amount)
    }
}
