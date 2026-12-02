import SwiftUI

@main
struct StampCruiseApp: App {
    /// 接続先とテストユーザーが渡されないとき（Release では常に）は nil
    @State private var session = LaunchConfiguration
        .load(from: ProcessInfo.processInfo.environment)
        .map { HomeSession(configuration: $0, clock: .load(from: ProcessInfo.processInfo.environment)) }

    var body: some Scene {
        WindowGroup {
            ZStack {
                SpaceBackground()

                if let session {
                    HomeScreen(session: session)
                } else {
                    SignInPendingView()
                }
            }
            .preferredColorScheme(.dark)
        }
    }
}
