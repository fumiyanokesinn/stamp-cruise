import StampCore
import SwiftUI

/// サインインの値が無いときの画面（D-108）。ログイン画面は E-010。
struct SignInPendingView: View {
    var body: some View {
        VStack(spacing: 16) {
            Text(AppIdentity.displayName)
                .font(.system(.title2, design: .rounded, weight: .bold))
                .foregroundStyle(.white)
                .accessibilityIdentifier("sample.coreValue")

            Text(HomeText.signInPending)
                .foregroundStyle(Theme.secondaryText)
                .accessibilityIdentifier("home.signInPending")
        }
        .multilineTextAlignment(.center)
        .padding(32)
        .glassPanel()
        .padding(24)
    }
}
