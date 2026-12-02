import SwiftUI

@main
struct StampCruiseApp: App {
    /// 起動の設定で決まる（D-306 (b)）。読み方は AppRoot.load
    @State private var root = AppRoot.load()

    init() {
        Theme.registerFonts()
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                SpaceBackground()

                switch root {
                case .legacy(let session):
                    HomeScreen(session: session)
                case .owner(let flow):
                    OwnerRootView(flow: flow)
                case .notConfigured:
                    MissingConfigurationView()
                }
            }
            .preferredColorScheme(.dark)
        }
    }
}
