import StampCore
import SwiftUI

@main
struct StampCruiseApp: App {
    var body: some Scene {
        WindowGroup {
            ZStack {
                Color(red: 0.025, green: 0.055, blue: 0.13)
                    .ignoresSafeArea()

                Text(AppIdentity.displayName)
                    .font(.title2)
                    .foregroundStyle(.white)
                    .padding(32)
                    .glassEffect(.regular.tint(.cyan.opacity(0.2)), in: .rect(cornerRadius: 24))
                    .accessibilityIdentifier("sample.coreValue")
            }
        }
    }
}
