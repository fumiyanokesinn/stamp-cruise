import StampCore
import SwiftUI

/// ホーム: 上半分は惑星か探検、下は 2 人の今日
struct FamilyHomeScreen: View {
    let session: FamilySession

    @State private var sheet: RoutineSheet?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var store: CoreStore { session.store }
    private var director: VoyageDirector { session.director }
    private var isMine: Bool { store.viewing == .mine }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if scrollsAll {
                    // 送った行が、上のボタンの裏に回らないようにする（上端に着いた ScrollView は裏まで描く）
                    Color.clear.frame(height: 1)
                } else {
                    top
                        .padding(.horizontal, 20)
                        .padding(.bottom, 8)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        if scrollsAll { top.padding(.horizontal, 20) }
                        VStack(alignment: .leading, spacing: 18) {
                            if store.sections.isEmpty { empty } else { sections }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                        .padding(.top, 10)
                        .padding(.bottom, 24)
                        // 全体を送ると、行が明るい絵の上に来る
                        .background(scrollsAll ? VoyageStyle.navy.opacity(0.9) : .clear)
                    }
                }
                .refreshable { await session.refresh() }
            }
            .background { background }
            .toolbar { toolbar }
            .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        }
        .homeCompact()
        .foregroundStyle(.white)
        .sheet(item: $sheet, onDismiss: { session.isSheetOpen = false }) { sheet in
            RoutineEditSheet(store: store, routine: sheet.routine)
        }
        .onChange(of: sheet) { _, sheet in if sheet != nil { session.isSheetOpen = true } }
        .task(id: store.notice) {
            guard let notice = store.notice else { return }
            VoiceOver.announce(notice)
            guard (try? await Task.sleep(for: .seconds(4))) != nil else { return }
            store.notice = nil
        }
    }

    // MARK: 上半分

    /// 大きい文字では上半分だけで画面が埋まるので、全体を送る
    private var scrollsAll: Bool { dynamicTypeSize.isAccessibilitySize }

    /// ふだんは動かさない所
    private var top: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            switcher
            ReportNoticeView(notice: session.sender.notice)
            if let notice = store.notice { ReportNoticeView(notice: notice) }
        }
    }

    @ViewBuilder private var header: some View {
        if director.isVoyaging {
            VoyageHeaderView(director: director)
        } else if let exploration = session.exploration, let voyage = director.voyage {
            ExploreHeader(
                planetName: voyage.planetName,
                exploration: exploration,
                canPeek: session.explore.canPeek,
                hammy: director.hammy,
                isThanking: director.isThanking,
                onBarFrame: { director.setBar($0) },
                peek: { session.explore.enterCave() }
            )
        }
    }

    @ViewBuilder private var background: some View {
        if director.isVoyaging {
            PlanetSkyView(nearness: director.nearness, haloCount: director.haloCount)
        } else {
            ExploreBackdrop(fraction: session.exploration?.fraction ?? 0)
        }
    }

    // MARK: 2 人の今日

    private var switcher: some View {
        Picker(CoreText.whoseToday, selection: Binding(
            get: { store.viewing }, set: { store.viewing = $0 }
        )) {
            Text(CoreText.mine(store.state?.mine?.displayName ?? "")).tag(CoreViewing.mine)
            if let partner = store.state?.partner {
                Text(partner.displayName).tag(CoreViewing.partner)
            }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("home.switcher")
    }

    @ViewBuilder private var empty: some View {
        if isMine {
            VStack(alignment: .leading, spacing: 12) {
                Text(CoreText.emptyTitle)
                    .font(Theme.font(.title3))
                    .accessibilityAddTraits(.isHeader)
                Text(director.isVoyaging ? CoreText.emptyVoyaging : CoreText.emptyExploring)
                    .font(Theme.font(.body))
                GoldButton(title: CoreText.addRoutine, symbol: "plus") { add() }
                    .disabled(!store.canWrite)
                    .accessibilityIdentifier("home.addFirst")
            }
            .fixedSize(horizontal: false, vertical: true)
        } else {
            Text(CoreText.partnerEmpty(store.viewedMember?.displayName ?? ""))
                .font(Theme.font(.body))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var sections: some View {
        ForEach(store.sections) { section in
            VStack(alignment: .leading, spacing: 0) {
                Label(section.cue.title, systemImage: section.cue.iconName)
                    .font(Theme.font(.subheadline))
                    .foregroundStyle(VoyageStyle.sea)
                    .accessibilityAddTraits(.isHeader)
                ForEach(section.routines) { routine in
                    if isMine {
                        row(routine, cue: section.cue)
                    } else {
                        PartnerReportRow(
                            title: routine.title, outcome: session.sender.outcome(routineId: routine.id)
                        )
                    }
                }
            }
        }
    }

    private func row(_ routine: Routine, cue: Cue) -> some View {
        HStack(spacing: 8) {
            Button { sheet = RoutineSheet(routine: routine) } label: {
                Text(routine.title)
                    .font(Theme.font(.title3))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: ReportButton.side, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(CoreText.sentence(cue: cue.title, routine: routine.title))
            .accessibilityIdentifier("home.routine")
            ReportButton(
                routineId: routine.id, title: routine.title, sender: session.sender, director: director
            )
        }
        .disabled(!store.canWrite)
    }

    // MARK: 上のボタン

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) { SoundMenu() }
            .sharedBackgroundVisibility(.hidden)
        if isMine, !store.sections.isEmpty {
            ToolbarItem(placement: .topBarTrailing) {
                Button(CoreText.addRoutine, systemImage: "plus") { add() }
                    // 明るい探検の背景でも見分けられる濃さにする
                    .buttonStyle(.glassProminent)
                    .tint(VoyageStyle.navy)
                    .disabled(!store.canWrite)
                    .accessibilityIdentifier("home.add")
            }
        }
    }

    private func add() {
        SoundPlayer.shared.play(.tap)
        sheet = RoutineSheet(routine: nil)
    }
}

/// 開いているシート。routine が nil なら登録
private struct RoutineSheet: Identifiable, Equatable {
    let routine: Routine?
    var id: UUID? { routine?.id }
}
