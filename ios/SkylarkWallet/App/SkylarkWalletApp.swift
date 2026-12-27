import SwiftUI

@main
struct SkylarkWalletApp: App {
    @State private var container = AppContainer()

    var body: some Scene {
        WindowGroup {
            Phase1PrototypeView(container: container)
                .onOpenURL { url in
                    // Phase 2 で skylarkwallet://import の一括登録シートへ接続する
                    DebugLog.log("app", "openURL scheme=\(url.scheme ?? "?") host=\(url.host ?? "?")")
                }
        }
    }
}
