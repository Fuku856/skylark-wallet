import SwiftUI

/// バーコード表示画面（全面再構築版）。
/// - 全体表示: 画面いっぱいに1枚ずつ大きく表示し、横スワイプで切り替え
/// - 単体表示: 画面中央にバランスよく表示
/// - 自動最大輝度・スリープ抑止・手動切替ボタン・公式画面ダイアログ対応
public struct BarcodeView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var viewModel: BarcodeViewModel
    @State private var selectedId: String?
    @State private var bright: Bool
    @State private var officialTarget: Voucher?

    let disableScreenshotProtection: Bool
    let onOpenSaved: (String) -> Void
    let onOpenLatest: (String) -> Void

    public init(
        initialVoucherId: String?,
        repository: any VoucherRepositoryProtocol,
        order: BarcodeOrder,
        autoBrightness: Bool,
        disableScreenshotProtection: Bool,
        onOpenSaved: @escaping (String) -> Void,
        onOpenLatest: @escaping (String) -> Void
    ) {
        self._viewModel = State(
            initialValue: BarcodeViewModel(
                initialVoucherId: initialVoucherId,
                repository: repository,
                barcodeOrder: order,
                autoBrightness: autoBrightness
            )
        )
        self._selectedId = State(initialValue: initialVoucherId)
        self._bright = State(initialValue: autoBrightness)
        self.disableScreenshotProtection = disableScreenshotProtection
        self.onOpenSaved = onOpenSaved
        self.onOpenLatest = onOpenLatest
    }

    private var currentVoucher: Voucher? {
        if let selectedId, let matched = viewModel.vouchers.first(where: { $0.id == selectedId }) {
            return matched
        }
        return viewModel.vouchers.first
    }

    private var currentIndex: Int {
        guard let currentVoucher else { return 0 }
        return viewModel.vouchers.firstIndex(where: { $0.id == currentVoucher.id }) ?? 0
    }

    public var body: some View {
        ZStack {
            SkylarkColors.pageBackground.ignoresSafeArea()

            if viewModel.loading {
                ProgressView()
            } else if viewModel.vouchers.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "barcode")
                        .font(.system(size: 48))
                        .foregroundStyle(.secondary)
                    Text("表示できるバーコードがありません。\n優待券を照会するとバーコードを取得できます。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(32)
            } else if viewModel.vouchers.count == 1, let single = viewModel.vouchers.first {
                // 単体表示: 画面中央に配置
                VStack {
                    Spacer()
                    barcodeCard(voucher: single, fillVertical: false)
                        .padding(.horizontal, 16)
                    Spacer()
                    bottomControlBar(showPosition: false)
                        .padding(.bottom, 16)
                }
            } else {
                // 全体表示: 1画面に1枚を大きく表示し、横スワイプで切り替え
                VStack(spacing: 0) {
                    TabView(selection: $selectedId) {
                        ForEach(viewModel.vouchers) { voucher in
                            VStack {
                                Spacer(minLength: 8)
                                barcodeCard(voucher: voucher, fillVertical: true)
                                    .padding(.horizontal, 16)
                                Spacer(minLength: 8)
                            }
                            .tag(Optional(voucher.id))
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    bottomControlBar(showPosition: true)
                        .padding(.bottom, 16)
                }
            }
        }
        .secureScreen(
            active: true,
            disableScreenshotProtection: disableScreenshotProtection
        )
        .navigationTitle("バーコード")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            viewModel.startObserving()
        }
        .onAppear {
            ScreenBrightnessController.shared.setFullBrightness(bright)
        }
        .onDisappear {
            viewModel.stopObserving()
            ScreenBrightnessController.shared.restore()
        }
        .onChange(of: bright) { _, enabled in
            if scenePhase == .active {
                ScreenBrightnessController.shared.setFullBrightness(enabled)
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                ScreenBrightnessController.shared.setFullBrightness(bright)
            } else {
                ScreenBrightnessController.shared.restore()
            }
        }
        .onChange(of: viewModel.vouchers) { _, list in
            guard !list.isEmpty else { return }
            if selectedId == nil || !list.contains(where: { $0.id == selectedId }) {
                selectedId = list.first?.id
            }
        }
    }

    private func barcodeCard(voucher: Voucher, fillVertical: Bool) -> some View {
        VStack(spacing: 14) {
            if fillVertical { Spacer(minLength: 4) }

            VStack(spacing: 4) {
                Text(voucher.memo.isEmpty ? "優待券" : voucher.memo)
                    .font(.title2.weight(.bold))
                    .multilineTextAlignment(.center)
                Text("末尾 \(voucher.last3)")
                    .font(.subheadline.monospaced())
                    .foregroundStyle(.secondary)
            }

            if let balance = voucher.balance {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(Format.yen(balance))
                        .font(.system(size: 44, weight: .bold).monospacedDigit())
                    Text("円")
                        .font(.title2.weight(.semibold))
                }
            }

            if let bc = voucher.barcode13 {
                Ean13BarcodeView(code: bc)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 8)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .shadow(color: .black.opacity(0.08), radius: 8, y: 2)
                    .scaleEffect(bright ? 1.03 : 1.0)
                    .animation(.snappy(duration: 0.25), value: bright)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        bright.toggle()
                    }
            }

            Text("画面を明るくしてご提示ください。\nバーコードをタップすると明るさを切り替えます。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            VStack(spacing: 4) {
                if let expiry = voucher.expiryAt {
                    Text("有効期限 \(Format.dateTime(expiry))")
                        .font(.subheadline.weight(.medium))
                }
                if let checkedAt = voucher.balanceCheckedAt {
                    Text("\(Format.dateTime(checkedAt)) 時点の残高")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if fillVertical { Spacer(minLength: 4) }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(SkylarkColors.cardBackground)
                .shadow(color: .black.opacity(0.08), radius: 12, y: 4)
        )
    }

    private func bottomControlBar(showPosition: Bool) -> some View {
        SkylarkGlassContainer(spacing: 12) {
            HStack(spacing: 12) {
                if showPosition {
                    Text("\(currentIndex + 1) / \(viewModel.vouchers.count)")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .skylarkGlassCapsule(interactive: false)
                }

                // 画面輝度切替ボタン
                Button {
                    bright.toggle()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: bright ? "sun.max.fill" : "sun.min")
                            .font(.body.weight(.semibold))
                        Text(bright ? "最大輝度" : "通常輝度")
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(bright ? SkylarkColors.onPrimary : Color.primary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                }
                .skylarkGlassCapsuleButton(prominent: bright)
                .tint(bright ? SkylarkColors.primary : nil)
                .accessibilityLabel(bright ? "画面の明るさを元に戻す" : "画面の明るさを最大にする")

                // 公式画面表示ボタン
                if let voucher = currentVoucher {
                    Button {
                        officialTarget = voucher
                    } label: {
                        Image(systemName: "globe")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(SkylarkColors.primary)
                            .frame(width: 28, height: 28)
                    }
                    .skylarkGlassCircleButton(prominent: false)
                    .accessibilityLabel("公式画面で表示")
                    .confirmationDialog(
                        "公式画面",
                        isPresented: Binding(
                            get: { officialTarget != nil },
                            set: { if !$0 { officialTarget = nil } }
                        ),
                        titleVisibility: .visible,
                        presenting: officialTarget
                    ) { target in
                        Button("最新を表示（照会する）") {
                            officialTarget = nil
                            onOpenLatest(target.id)
                        }
                        if target.hasResultHtml {
                            Button("保存済みを表示") {
                                officialTarget = nil
                                onOpenSaved(target.id)
                            }
                        }
                        Button("キャンセル", role: .cancel) {
                            officialTarget = nil
                        }
                    } message: { _ in
                        Text("最新の公式画面を表示するには、認証のチェックが必要です。保存済みの画面は前回照会した時点のものです。")
                    }
                }
            }
        }
    }
}
