import StampCore
import SwiftUI

/// 持ち主の流れの入口: 選択の画面かホーム
struct OwnerRootView: View {
    let flow: OwnerFlow

    var body: some View {
        if let session = flow.homeSession {
            HomeScreen(session: session)
                #if DEBUG
                .background { CurrentOwnerMarker(flow: flow, session: session) }
                #endif
        } else {
            OwnerChoiceView(flow: flow)
        }
    }
}

#if DEBUG
/// owner.current: 見えない要素。ホームが出ている間だけ置き、value はサインイン中の auth ユーザーの id（小文字）
private struct CurrentOwnerMarker: View {
    let flow: OwnerFlow
    let session: HomeSession

    var body: some View {
        if session.signInState == .signedIn, let id = flow.currentUserID {
            Color.clear
                .frame(width: 1, height: 1)
                .accessibilityElement()
                .accessibilityValue(id)
                .accessibilityIdentifier("owner.current")
                .allowsHitTesting(false)
        }
    }
}
#endif

/// 「この iPhone はどちら？」。宇宙の背景の上にガラスのパネル 1 枚。2 つの選択肢は同じ大きさ・同じ扱い
struct OwnerChoiceView: View {
    let flow: OwnerFlow

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var store: OwnerStore { flow.store }
    private var isSigningIn: Bool { store.signingIn != nil }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                panel
                    .padding(24)
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var panel: some View {
        VStack(spacing: 20) {
            HStack(spacing: 8) {
                Image(systemName: "iphone")
                    .foregroundStyle(Theme.cyan)
                    .accessibilityHidden(true)
                Text(OwnerText.title)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("owner.title")
            }
            .font(.system(.title2, design: .rounded, weight: .bold))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)

            Text(OwnerText.guidance)
                .font(.system(.body, design: .rounded, weight: .semibold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("owner.guidance")

            choices

            if isSigningIn {
                ProgressView()
                    .controlSize(.large)
                    .tint(Theme.cyan)
                    .accessibilityIdentifier("owner.progress")
            } else if let message = store.message {
                SentenceText(message)
                    .font(.system(.body, design: .rounded, weight: .semibold))
                    .foregroundStyle(.white)
                    .accessibilityIdentifier("owner.message")
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .glassPanel()
    }

    /// 文字を大きくする設定のときは縦に並べ、切れないようにする
    private var choices: some View {
        let cards = ForEach(flow.accounts.all, id: \.slot) { account in
            ChoiceCard(name: account.displayName) {
                Task { await flow.choose(account.slot) }
            }
            .disabled(isSigningIn)
        }
        return Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 14) { cards }
            } else {
                HStack(spacing: 14) { cards }
            }
        }
    }
}

/// 選択肢のカード。2 枚は色も大きさも同じ。パネルのガラスの上にガラスを重ねない（塗りだけ）
private struct ChoiceCard: View {
    let name: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 14) {
                Image(systemName: "person")
                    .font(.system(size: 40, weight: .regular))
                    .foregroundStyle(Theme.cyan)
                    .accessibilityHidden(true)
                Text(name)
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 150)
            .padding(.horizontal, 8)
            .background(Theme.choiceFill, in: .rect(cornerRadius: 22))
            .overlay {
                RoundedRectangle(cornerRadius: 22).strokeBorder(Theme.cyan, lineWidth: 1.5)
            }
            .contentShape(.rect(cornerRadius: 22))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityIdentifier("owner.choice")
    }
}

/// 2 アカウントが無いときの画面（D-123）
struct MissingConfigurationView: View {
    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 8) {
                Image(systemName: "gearshape")
                    .foregroundStyle(Theme.cyan)
                    .accessibilityHidden(true)
                Text(AppIdentity.displayName)
            }
            .font(.system(.title2, design: .rounded, weight: .bold))
            .foregroundStyle(.white)

            SentenceText(OwnerText.notConfigured)
                .font(.system(.body, design: .rounded, weight: .semibold))
                .foregroundStyle(.white)
                .accessibilityIdentifier("owner.missingMessage")
        }
        .padding(28)
        .frame(maxWidth: .infinity)
        .glassPanel()
        .padding(24)
    }
}
