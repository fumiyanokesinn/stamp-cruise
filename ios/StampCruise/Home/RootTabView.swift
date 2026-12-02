import StampCore
import SwiftUI

/// サインインの後の画面の入口: 下のタブ 2 つと、その上に重なる演出・洞くつ
struct RootTabView: View {
    enum TabID: Hashable {
        case home, aquarium
    }

    let session: FamilySession

    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = TabID.home

    private var store: CoreStore { session.store }

    var body: some View {
        content
            .task(id: session.attempt) { await session.run() }
            .task(id: session.watchKey) { await session.watchDayChange() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await session.refresh() } }
            }
            .onChange(of: bgm, initial: true) { _, track in SoundPlayer.shared.setBGM(track) }
            .onDisappear { SoundPlayer.shared.setBGM(nil) }
    }

    @ViewBuilder private var content: some View {
        if session.signInState == .rejected {
            OfflineView(message: OwnerText.rejected, messageID: "owner.message") { session.retry() }
        } else if store.phase == .failed || (session.signInState == .failed && store.state == nil) {
            OfflineView(
                message: store.failureMessage ?? HomeText.offline, messageID: "home.offlineMessage"
            ) { session.retry() }
        } else if store.state == nil {
            ProgressView()
                .controlSize(.large)
                .tint(Theme.cyan)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityIdentifier("home.loading")
        } else {
            tabs
        }
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            Tab(CoreText.homeTab, systemImage: "house.fill", value: TabID.home) {
                FamilyHomeScreen(session: session)
            }
            Tab(CoreText.aquariumTab, systemImage: "fish.fill", value: TabID.aquarium) {
                AquariumScreen(aquarium: session.explore.snapshot?.aquarium) { id in
                    store.state?.members.first { $0.id == id }?.displayName
                }
            }
        }
        .tint(VoyageStyle.sea)
        .voyageEffects(session.director)
        .discoveryCover(
            store: session.explore,
            openAquarium: { tab = .aquarium },
            onCue: { SoundPlayer.shared.follow($0) }
        )
    }

    /// 向かっている間は宇宙の曲、探検とアクアリウムは海の曲
    private var bgm: BGMTrack? {
        guard store.state != nil else { return nil }
        return session.director.isVoyaging && tab == .home ? .bgmVoyage : .bgmSea
    }
}
