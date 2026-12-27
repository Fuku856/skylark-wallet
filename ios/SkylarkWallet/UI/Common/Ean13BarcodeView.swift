import SwiftUI

/// JAN-13 (EAN-13) バーコードを自前モジュール列から SwiftUI Canvas に整数ピクセル幅で描画する。
public struct Ean13BarcodeView: View {
    public let code: String
    private static let quietZoneModules = 11

    public init(code: String) {
        self.code = code
    }

    public var body: some View {
        let modules = Ean13.encodeModules(code)
        VStack(spacing: 8) {
            Canvas { context, size in
                guard let modules else { return }
                let totalModules = CGFloat(modules.count + Self.quietZoneModules * 2)
                let moduleWidth = max(1.0, floor(size.width / totalModules))
                var x = floor((size.width - CGFloat(modules.count) * moduleWidth) / 2.0)
                var i = 0
                while i < modules.count {
                    if modules[i] {
                        var run = 1
                        while i + run < modules.count && modules[i + run] {
                            run += 1
                        }
                        let rect = CGRect(x: x, y: 0, width: moduleWidth * CGFloat(run), height: size.height)
                        context.fill(Path(rect), with: .color(.black))
                        x += moduleWidth * CGFloat(run)
                        i += run
                    } else {
                        x += moduleWidth
                        i += 1
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 120)

            Text(formattedCode)
                .font(.system(size: 20, design: .monospaced))
                .tracking(2)
                .foregroundStyle(.black)
        }
        .padding(.vertical, 16)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var formattedCode: String {
        guard code.count == 13 else { return code }
        let chars = Array(code)
        return "\(chars[0]) \(String(chars[1..<7])) \(String(chars[7..<13]))"
    }
}
