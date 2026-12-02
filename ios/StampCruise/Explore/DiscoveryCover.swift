import StampCore
import SwiftUI

/// 音を鳴らす場面。SoundPlayer へのつなぎは組み込みの側が書く
enum DiscoverySound: Equatable {
    /// 洞くつに着いた
    case cave
    /// 発見。種類が届いた時に鳴らし始める
    case found(Rarity)
}

/// 全画面（fullScreenCover）の中身。洞くつ（E2）→ 場面 5 の演出 → 発見（E3）
struct DiscoveryCover: View {
    let store: ExploreStore
    /// 発見の「アクアリウムで見る」。アクアリウムのタブへ移る
    let openAquarium: () -> Void
    var playSound: @MainActor (DiscoverySound) -> Void = { _ in }
    var announce: @MainActor (String) -> Void = VoiceOver.announce

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var stage: DiscoveryStage = .still
    /// 返事を待つ間にタップした。届いたら、演出を飛ばして結果を出す
    @State private var skipsReveal = false
    /// この 1 匹を、もう読み上げたか・現れた振動を済ませたか
    @State private var didAnnounce = false
    @State private var didAppear = false
    @State private var normalHaptic = 0
    @State private var strongHaptic = 0

    var body: some View {
        TimelineView(.animation(paused: reduceMotion || !stage.isMoving)) { timeline in
            scene(at: timeline.date)
        }
        .background { ExploreStyle.navy.ignoresSafeArea() }
        .onAppear { follow(store.phase) }
        .onChange(of: store.phase) { _, phase in follow(phase) }
        .task(id: stage.revealingItem?.id) { await runReveal() }
        .sensoryFeedback(.impact(weight: .medium), trigger: normalHaptic)
        .sensoryFeedback(.impact(weight: .heavy), trigger: strongHaptic)
    }

    private func scene(at date: Date) -> some View {
        // 動きを減らす設定では、光の筋も生き物のゆれも止める
        let time = reduceMotion ? 0 : date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10_000)
        let frame = stage.frame(at: date)
        return ZStack {
            if (frame?.result ?? 0) < 1 {
                CaveScreen(
                    status: stage.caveStatus,
                    peek: { Task { await store.peek() } },
                    close: { store.close() },
                    announce: announce,
                    approach: stage.approach(at: date),
                    reveal: frame,
                    lightColor: stage.revealingItem.map { ExploreStyle.light(of: $0.rarity) } ?? ExploreStyle.caveLight,
                    time: time
                )
                .accessibilityHidden(stage.item != nil)
            }
            if let item = stage.item, let frame {
                FoundScreen(
                    item: item, frame: frame, time: time,
                    seeAquarium: {
                        store.closeForAquarium()
                        openAquarium()
                    },
                    goHome: { store.close() }
                )
                flashColor(item.rarity)
                    .opacity(frame.flash)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            if stage.canSkip && !reduceMotion { skipArea }
        }
    }

    /// 画面のどこを押しても、演出を飛ばす
    private var skipArea: some View {
        Color.clear
            .contentShape(.rect)
            .ignoresSafeArea()
            .onTapGesture(perform: skip)
            .accessibilityElement()
            .accessibilityLabel(ExploreText.skip)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, skip)
            .accessibilityAction(.escape, skip)
    }

    private func flashColor(_ rarity: Rarity) -> Color {
        switch rarity {
        case .common: .white
        case .rare: Color(red: 0.93, green: 0.89, blue: 1)
        case .superRare: Color(red: 1, green: 0.91, blue: 0.66)
        }
    }

    // MARK: 状態

    private func follow(_ phase: ExplorePhase) {
        let now = Date.now
        switch phase {
        case .idle:
            // 閉じる間は、今の見た目のまま
            break
        case .waiting:
            stage = .still
            playSound(.cave)
        case .opening:
            skipsReveal = false
            didAnnounce = false
            didAppear = false
            stage = .approaching(since: now)
        case .retry:
            // 近づく動きをやめて、元の画面に戻す
            stage = .retreating(since: now, from: reduceMotion ? 0 : stage.approach(at: now))
        case .revealed(let item):
            if reduceMotion || skipsReveal {
                playSound(.found(item.rarity))
                finish(item)
            } else {
                stage = .revealing(item, since: now, from: stage.approach(at: now))
            }
        }
    }

    private func skip() {
        switch stage {
        case .approaching: skipsReveal = true
        case .revealing(let item, _, _): finish(item)
        case .still, .retreating, .done: break
        }
    }

    /// 結果を出す。飛ばしても、最後まで見ても同じ
    private func finish(_ item: AquariumItem) {
        stage = .done(item)
        // 飛ばしたときも、出会ったしるしに 1 回ふるえる
        if !didAppear {
            didAppear = true
            if item.rarity == .superRare { strongHaptic += 1 } else { normalHaptic += 1 }
        }
        announceOnce(item)
    }

    private func announceOnce(_ item: AquariumItem) {
        guard !didAnnounce else { return }
        didAnnounce = true
        announce(ExploreText.foundSpoken(item))
    }

    /// 演出の振動と読み上げ。飛ばすと取り消される
    private func runReveal() async {
        guard let item = stage.revealingItem else { return }
        let timeline = RevealTimeline(rarity: item.rarity)
        playSound(.found(item.rarity))
        var elapsed = 0.0
        for (time, haptic) in timeline.haptics {
            guard await wait(time - elapsed) else { return }
            elapsed = time
            switch haptic {
            case .normal: normalHaptic += 1
            case .strong: strongHaptic += 1
            }
        }
        didAppear = true
        guard await wait(timeline.textTime - elapsed) else { return }
        announceOnce(item)
        guard await wait(timeline.end - timeline.textTime) else { return }
        stage = .done(item)
    }

    private func wait(_ seconds: Double) async -> Bool {
        do {
            try await Task.sleep(for: .seconds(max(0, seconds)))
            return true
        } catch {
            return false
        }
    }
}

/// 演出の段階。どれも、始まった時刻から見た目を決める
private enum DiscoveryStage {
    case still
    /// 返事を待つ間、光へ近づく
    case approaching(since: Date)
    /// つながらず、元の画面へ戻る
    case retreating(since: Date, from: Double)
    case revealing(AquariumItem, since: Date, from: Double)
    case done(AquariumItem)

    var caveStatus: CaveScreen.Status {
        switch self {
        case .still: .waiting
        case .retreating: .retry
        case .approaching, .revealing, .done: .opening
        }
    }

    /// 毎回のコマで描き直すか。発見の後も、生き物がゆっくりゆれる
    var isMoving: Bool {
        if case .still = self { return false }
        return true
    }

    var canSkip: Bool {
        switch self {
        case .approaching, .revealing: true
        case .still, .retreating, .done: false
        }
    }

    var item: AquariumItem? {
        switch self {
        case .revealing(let item, _, _), .done(let item): item
        case .still, .approaching, .retreating: nil
        }
    }

    var revealingItem: AquariumItem? {
        if case .revealing(let item, _, _) = self { return item }
        return nil
    }

    func approach(at date: Date) -> Double {
        switch self {
        case .still: 0
        case .approaching(let since): CaveApproach.waiting(date.timeIntervalSince(since))
        case .retreating(let since, let start):
            CaveApproach.retreating(from: start, elapsed: date.timeIntervalSince(since))
        case .revealing(let item, let since, let start):
            CaveApproach.revealing(
                from: start, elapsed: date.timeIntervalSince(since), push: RevealTimeline(rarity: item.rarity).push
            )
        case .done: 1
        }
    }

    func frame(at date: Date) -> RevealFrame? {
        switch self {
        case .revealing(let item, let since, _):
            RevealTimeline(rarity: item.rarity).frame(at: date.timeIntervalSince(since))
        case .done(let item): .final(item.rarity)
        case .still, .approaching, .retreating: nil
        }
    }
}

extension View {
    /// 洞くつと発見を全画面で出す
    func discoveryCover(
        store: ExploreStore,
        openAquarium: @escaping () -> Void,
        playSound: @escaping @MainActor (DiscoverySound) -> Void = { _ in }
    ) -> some View {
        fullScreenCover(isPresented: Binding(
            get: { store.isPresented },
            // 閉じる操作は store が持つ
            set: { if !$0 { store.close() } }
        )) {
            DiscoveryCover(store: store, openAquarium: openAquarium, playSound: playSound)
        }
    }
}

#if DEBUG
#Preview("ふつう") { ExplorePreview.Flow(kind: .fish) }

#Preview("レア") { ExplorePreview.Flow(kind: .eel) }

#Preview("超レア") { ExplorePreview.Flow(kind: .ray) }

#Preview("1 回目はつながらない") { ExplorePreview.Flow(kind: .eel, failsFirst: true) }
#endif
