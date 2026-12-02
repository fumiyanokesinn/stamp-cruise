import StampCore
import SwiftUI

struct HomeScreen: View {
    let session: HomeSession

    @Environment(\.scenePhase) private var scenePhase
    @State private var isShowingRoutines = false

    var body: some View {
        content
            .task {
                // 画面の出直しではサインインし直さない
                if session.signInState == .signingIn {
                    await session.start()
                }
            }
            // 日付の変わり目の見張り。画面にいる間だけ動き、変わり目かサインインの状態が変わったら張り直す
            .task(id: session.watchKey) {
                await session.watchDayChange()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    Task { await session.refresh() }
                }
            }
            .fullScreenCover(isPresented: $isShowingRoutines, onDismiss: {
                Task { await session.refresh() }
            }) {
                routineList
            }
    }

    /// 歯車の入口は、サインイン済みで routineGateway があるときだけ
    private var settingsAction: (() -> Void)? {
        guard session.signInState == .signedIn, session.routineGateway != nil else { return nil }
        return { isShowingRoutines = true }
    }

    @ViewBuilder private var routineList: some View {
        if let gateway = session.routineGateway {
            ZStack {
                SpaceBackground()
                    .ignoresSafeArea()
                RoutineListView(gateway: gateway, onClose: { isShowingRoutines = false }) { store, onClose, onDuplicate in
                    RoutineEditorView(store: store, onClose: onClose, onDuplicate: onDuplicate)
                }
            }
        }
    }

    @ViewBuilder private var content: some View {
        if session.signInState == .rejected {
            // D-307 (1): 選択は消さず、ホームの通信失敗と同じ形で owner.message と「もう一度」を出す
            OfflineView(message: OwnerText.rejected, messageID: "owner.message") {
                Task { await session.start() }
            }
        } else {
            phaseContent
        }
    }

    @ViewBuilder private var phaseContent: some View {
        switch session.phase {
        case .loading:
            ProgressView()
                .controlSize(.large)
                .tint(Theme.cyan)
                .accessibilityIdentifier("home.loading")
        case .offline:
            OfflineView(message: HomeText.offline, messageID: "home.offlineMessage") {
                Task { await session.start() }
            }
        case .loaded(let snapshot):
            if let today = session.store.today {
                HomeDayView(today: today, openSettings: settingsAction) {
                    ForEach(snapshot.rows.filter { $0.section == .scheduled }, id: \.routineId) { row in
                        RoutineRowView(row: row, store: session.store) { key in
                            Task { await session.tap(key) }
                        }
                    }
                    if snapshot.rows.contains(where: { $0.section == .anytime }) {
                        Text(HomeText.anytimeTitle)
                            .font(Theme.font(.headline))
                            .foregroundStyle(.white)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("home.anytimeTitle")

                        ForEach(snapshot.rows.filter { $0.section == .anytime }, id: \.routineId) { row in
                            RoutineRowView(row: row, store: session.store) { key in
                                Task { await session.tap(key) }
                            }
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
            HomeDayView(today: today, openSettings: settingsAction) {
                Text(HomeText.empty)
                    .font(Theme.font(.body))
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
    let openSettings: (() -> Void)?
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .top, spacing: 12) {
                    IconHeading {
                        Image(systemName: "calendar")
                            .font(Theme.iconFont(.title2))
                            .foregroundStyle(Theme.cyan)
                            .accessibilityHidden(true)
                    } title: {
                        Text(today.heading)
                            .font(Theme.font(.title2))
                            .accessibilityIdentifier("home.dateHeading")
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if let openSettings {
                        Button(action: openSettings) {
                            Image(systemName: "gearshape")
                                .font(Theme.iconFont(.title2))
                                .foregroundStyle(Theme.cyan)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(RoutineText.listTitle)
                        .accessibilityIdentifier("home.settingsButton")
                    }
                }

                VStack(alignment: .leading, spacing: 12) {
                    IconHeading {
                        Image(systemName: "checkmark.square")
                            .font(Theme.iconFont(.headline, weight: .bold))
                            .foregroundStyle(Theme.cyan)
                            .accessibilityHidden(true)
                    } title: {
                        Text(HomeText.sectionTitle)
                            .font(Theme.font(.headline))
                            .foregroundStyle(.white)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("home.sectionTitle")
                    }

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
    let message: String
    let messageID: String
    let retry: () -> Void

    var body: some View {
        CenteredScroll { panel }
    }

    private var panel: some View {
        VStack(spacing: 20) {
            SentenceText(message)
                .font(Theme.font(.body))
                .foregroundStyle(.white)
                .accessibilityIdentifier(messageID)

            Button(action: retry) {
                // 「もう一度」は見出しではないので Bold（大きさは headline と同じ 17pt）
                Text(HomeText.retry)
                    .font(Theme.font(.body))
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

/// 押印失敗の短い案内。警告の色やアイコンは使わない（D-026）。
private struct StampNoticeView: View {
    let text: String

    var body: some View {
        SentenceText(text)
            .font(Theme.font(.subheadline))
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
