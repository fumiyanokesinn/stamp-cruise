import StampCore
import SwiftUI

struct HomeScreen: View {
    let session: HomeSession

    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        content
            .task {
                // 画面の出直しではサインインし直さない
                if session.signInState == .signingIn {
                    await session.start()
                }
            }
            // 日付の変わり目の見張り。画面にいる間だけ動き、変わり目が更新されたら張り直す
            .task(id: session.store.nextDayStart) {
                await session.watchDayChange()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    Task { await session.refresh() }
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
                        RoutineRowView(row: row, store: session.store) { key in
                            Task { await session.tap(key) }
                        }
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
                    .font(.system(.body, design: .rounded, weight: .semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("home.emptyMessage")
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 28)
                    .background(Theme.rowFill, in: .rect(cornerRadius: 18))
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
                    .padding(.horizontal, 24)
                    .frame(minWidth: 180, minHeight: 48)
                    .background(Theme.buttonFill, in: .capsule)
                    .overlay {
                        Capsule().strokeBorder(Theme.cyan, lineWidth: 1.5)
                    }
                    .contentShape(.capsule)
            }
            // パネルがガラスなので、ボタンは塗りだけにする（ガラスを重ねない）
            .buttonStyle(.plain)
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
            // 下のガラスのパネルに重なるので、不透明な塗りにする
            .background(Theme.noticeFill, in: .rect(cornerRadius: 20))
            .overlay {
                RoundedRectangle(cornerRadius: 20)
                    .strokeBorder(Theme.panelEdge, lineWidth: 1)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
    }
}
