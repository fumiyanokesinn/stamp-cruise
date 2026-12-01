import StampCore
import SwiftUI

struct HomeScreen: View {
    let session: HomeSession

    var body: some View {
        content
            .task {
                // 画面の出直しではサインインし直さない
                if session.signInState == .signingIn {
                    await session.start()
                }
            }
    }

    @ViewBuilder private var content: some View {
        switch session.phase {
        case .loading:
            ProgressView()
                .controlSize(.large)
                .tint(Theme.cyan)
                .accessibilityIdentifier("home.loading")
        case .offline:
            OfflineView {
                Task { await session.start() }
            }
        case .loaded(let snapshot):
            if let today = session.store.today {
                HomeDayView(today: today) {
                    ForEach(snapshot.rows, id: \.routineId) { row in
                        RoutineRowView(row: row, store: session.store)
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    if let notice = session.store.notice {
                        StampNoticeView(text: notice)
                    }
                }
            }
        case .empty(let today):
            HomeDayView(today: today) {
                Text(HomeText.empty)
                    .foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
                    .accessibilityIdentifier("home.emptyMessage")
            }
        }
    }
}

/// 日付の見出しと「今日のやること」パネル。
private struct HomeDayView<Content: View>: View {
    let today: FamilyDay
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 8) {
                    Image(systemName: "calendar")
                        .fontWeight(.regular)
                        .foregroundStyle(Theme.cyan)
                        .accessibilityHidden(true)
                    Text(today.heading)
                        .accessibilityIdentifier("home.dateHeading")
                }
                .font(.system(.title2, design: .rounded, weight: .bold))
                .foregroundStyle(.white)

                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.square")
                            .foregroundStyle(Theme.cyan)
                            .accessibilityHidden(true)
                        Text(HomeText.sectionTitle)
                            .foregroundStyle(.white)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("home.sectionTitle")
                    }
                    .font(.system(.headline, design: .rounded, weight: .bold))

                    content
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassPanel()
            }
            .padding(16)
        }
    }
}

private struct OfflineView: View {
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            SentenceText(HomeText.offline)
                .foregroundStyle(.white)
                .accessibilityIdentifier("home.offlineMessage")

            Button(action: retry) {
                Text(HomeText.retry)
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(minWidth: 140, minHeight: 32)
            }
            .buttonStyle(.glass(.regular.tint(Theme.buttonTint)))
            .accessibilityIdentifier("home.retryButton")
        }
        .padding(28)
        .glassPanel()
        .padding(24)
    }
}

/// 語の途中で折り返さないよう「。」で改行して見せる。読み上げと label は元の文言のまま。
private struct SentenceText: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text.replacingOccurrences(of: "。", with: "。\n"))
            .multilineTextAlignment(.center)
            .accessibilityLabel(text)
    }
}

/// 押印失敗の短い案内。警告の色やアイコンは使わない（D-026）。
private struct StampNoticeView: View {
    let text: String

    var body: some View {
        SentenceText(text)
            .font(.system(.subheadline, design: .rounded, weight: .medium))
            .foregroundStyle(.white)
            .accessibilityIdentifier("home.stampNotice")
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .glassPanel(cornerRadius: 20)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
    }
}
