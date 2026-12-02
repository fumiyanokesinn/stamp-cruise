import StampCore
import SwiftUI

/// 全画面（fullScreenCover）の中身。ExploreStore の状態で、洞くつ（E2）と発見（E3）を切り替える
struct DiscoveryCover: View {
    let store: ExploreStore
    /// 発見の「アクアリウムで見る」。アクアリウムのタブへ移る
    let openAquarium: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            // 切り替えの間と、閉じる間に見える色
            ExploreStyle.navy.ignoresSafeArea()
            switch store.phase {
            case .idle: EmptyView()
            case .waiting: cave(.waiting)
            case .opening: cave(.opening)
            case .retry: cave(.retry)
            case .revealed(let item):
                FoundScreen(
                    item: item,
                    seeAquarium: {
                        store.closeForAquarium()
                        openAquarium()
                    },
                    goHome: { store.close() }
                )
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: reduceMotion ? 0.8 : 0.35), value: isRevealed)
    }

    private var isRevealed: Bool {
        if case .revealed = store.phase { return true }
        return false
    }

    private func cave(_ status: CaveScreen.Status) -> some View {
        CaveScreen(
            status: status,
            peek: { Task { await store.peek() } },
            close: { store.close() }
        )
        // 状態が変わっても同じ画面のまま（ゆらぎを最初からやり直さない）
        .id("cave")
        .transition(.opacity)
    }
}

extension View {
    /// 洞くつと発見を全画面で出す
    func discoveryCover(store: ExploreStore, openAquarium: @escaping () -> Void) -> some View {
        fullScreenCover(isPresented: Binding(
            get: { store.isPresented },
            // 閉じる操作は store が持つ
            set: { if !$0 { store.close() } }
        )) {
            DiscoveryCover(store: store, openAquarium: openAquarium)
        }
    }
}

#if DEBUG
#Preview("のぞく流れ") {
    @Previewable @State var store = ExplorePreview.store()
    ExploreHeader(
        planetName: "アクアリス星", exploration: ExplorePreview.deeper, canPeek: store.canPeek,
        peek: { store.enterCave() }
    )
    .padding(20)
    .frame(maxHeight: .infinity, alignment: .top)
    .background { ExploreBackdrop(fraction: ExplorePreview.deeper.fraction) }
    .discoveryCover(store: store) {}
}
#endif
