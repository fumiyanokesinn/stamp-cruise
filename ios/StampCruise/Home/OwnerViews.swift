import StampCore
import SwiftUI

/// 持ち主の流れの入口: 選択の画面かホーム
struct OwnerRootView: View {
    let flow: OwnerFlow

    var body: some View {
        if let session = flow.familySession {
            RootTabView(session: session)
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
    let session: FamilySession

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

/// 「この iPhone を使うのは？」。選ぶ →「はじめる」。2 つの選択肢は同じ大きさ・同じ扱い
struct OwnerChoiceView: View {
    let flow: OwnerFlow

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var store: OwnerStore { flow.store }
    private var isSigningIn: Bool { store.signingIn != nil }

    var body: some View {
        CenteredScroll {
            VStack(alignment: .leading, spacing: 18) {
                Spacer(minLength: 24)
                ArtImage(name: "hammy-nod")
                    .frame(height: 210)
                    .frame(maxWidth: .infinity)
                    .accessibilityHidden(true)
                Spacer(minLength: 24)
                Text(OwnerText.startTitle)
                    .font(Theme.font(.title2))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("owner.title")
                choices
                if let message = store.message {
                    SentenceText(message)
                        .font(Theme.font(.body))
                        .accessibilityIdentifier("owner.message")
                }
                GoldButton(title: OwnerText.start, isBusy: isSigningIn) {
                    SoundPlayer.shared.play(.tap)
                    Task { await flow.start() }
                }
                .disabled(!store.canStart)
                .accessibilityIdentifier("owner.start")
            }
            .padding(24)
        }
        .foregroundStyle(.white)
        .background {
            ArtBackground(name: "background-space")
                .overlay { VoyageStyle.navy.opacity(0.25).ignoresSafeArea() }
        }
    }

    /// 文字を大きくする設定のときは縦に並べ、切れないようにする
    private var choices: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 14))
            : AnyLayout(HStackLayout(spacing: 14))

        return layout {
            ForEach(flow.accounts.all, id: \.slot) { account in
                ChoiceCard(name: account.displayName, isPicked: store.picked == account.slot) {
                    store.pick(account.slot)
                }
                .disabled(isSigningIn)
            }
        }
    }
}

/// 選択肢のカード。選ぶと、枠の色とチェックの両方が変わる
private struct ChoiceCard: View {
    let name: String
    let isPicked: Bool
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            VStack(spacing: 10) {
                Image(systemName: isPicked ? "checkmark.circle.fill" : "person.fill")
                    .font(Theme.iconFont(size: 34))
                    .foregroundStyle(isPicked ? VoyageStyle.gold : VoyageStyle.sea)
                    .accessibilityHidden(true)
                Text(name)
                    .font(Theme.font(.title2))
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 128)
            .background(.white.opacity(isPicked ? 0.2 : 0.09), in: .rect(cornerRadius: 26))
            .overlay {
                RoundedRectangle(cornerRadius: 26)
                    .strokeBorder(isPicked ? VoyageStyle.gold : .white.opacity(0.2), lineWidth: isPicked ? 3 : 1)
            }
            .contentShape(.rect(cornerRadius: 26))
        }
        .buttonStyle(.plain)
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .snappy, value: isPicked)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
        .accessibilityIdentifier("owner.choice")
    }
}

/// 2 アカウントが無いときの画面（D-123）
struct MissingConfigurationView: View {
    var body: some View {
        CenteredScroll { panel }
    }

    private var panel: some View {
        VStack(spacing: 16) {
            IconHeading(alignment: .center) {
                Image(systemName: "gearshape")
                    .font(Theme.iconFont(.title2, weight: .bold))
                    .foregroundStyle(Theme.cyan)
                    .accessibilityHidden(true)
            } title: {
                Text(AppIdentity.displayName)
                    .font(Theme.font(.title2))
            }
            .foregroundStyle(.white)

            SentenceText(OwnerText.notConfigured)
                .font(Theme.font(.body))
                .foregroundStyle(.white)
                .accessibilityIdentifier("owner.missingMessage")
        }
        .padding(28)
        .frame(maxWidth: .infinity)
        .glassPanel()
        .padding(24)
    }
}
