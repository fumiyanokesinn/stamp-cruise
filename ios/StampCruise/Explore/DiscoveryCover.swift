import StampCore
import SwiftUI

/// 演出の瞬間を外へ知らせる。音（SoundPlayer）へのつなぎは組み込みの側が書く（D-439）
enum DiscoveryCue: Equatable {
    /// 洞くつに着いた
    case cave
    /// 種類が届き、その種類の演出を始めた。出会いの音の頭。ここから先は演出案の秒数で進む。
    /// 動きを減らす設定では、すぐ結果を出した瞬間
    case revealStarted(Rarity)
    /// 出会いの演出を飛ばした（始まる前に飛ばしたときは revealStarted を知らせない）
    case skipped(Rarity)
}

/// 全画面（fullScreenCover）の中身。洞くつ（E2）→ 場面 5 の演出 → 発見（E3）
struct DiscoveryCover: View {
    let store: ExploreStore
    /// 発見の「アクアリウムで見る」。アクアリウムのタブへ移る
    let openAquarium: () -> Void
    var onCue: @MainActor (DiscoveryCue) -> Void = { _ in }
    var announce: @MainActor (String) -> Void = VoiceOver.announce

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var stage: DiscoveryStage = .still
    /// 返事を待つ間にタップした。届いたら、演出を飛ばして結果を出す
    @State private var skipsReveal = false
    /// この 1 匹を、もう読み上げたか
    @State private var didAnnounce = false
    @State private var normalHaptic = 0
    @State private var strongHaptic = 0
    @State private var field = LightField()
    @State private var spots = LightSpots()

    var body: some View {
        TimelineView(.animation(paused: reduceMotion || !stage.isMoving)) { timeline in
            scene(at: timeline.date)
        }
        .overlay { LightLayer(field: field) }
        .background {
            ExploreStyle.navy
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { spots.screen = $0 }
                .ignoresSafeArea()
        }
        .onAppear { follow(store.phase) }
        .onChange(of: store.phase) { _, phase in follow(phase) }
        .task(id: stage.isApproaching) { await gatherWhileWaiting() }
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
                    approach: reduceMotion ? 0 : stage.approach(at: date),
                    reveal: frame,
                    lightColor: stage.revealingItem.map { ExploreStyle.light(of: $0.rarity) } ?? ExploreStyle.caveLight,
                    time: time
                )
                .accessibilityHidden(stage.item != nil)
            }
            if let item = stage.item, let frame {
                FoundScreen(
                    item: item, frame: frame, time: time,
                    onCreatureMoved: { spots.creature = $0 },
                    onStarMoved: { spots.stars[$0] = $1 },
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
            field.clear()
            onCue(.cave)
        case .opening:
            skipsReveal = false
            didAnnounce = false
            spots.stars = [:]
            stage = .approaching(since: now)
        case .retry:
            // 近づく動きをやめて、元の画面に戻す
            field.clear()
            stage = .retreating(since: now, from: reduceMotion ? 0 : stage.approach(at: now))
        case .revealed(let item):
            if skipsReveal {
                field.clear()
                onCue(.skipped(item.rarity))
                finish(item)
            } else if reduceMotion {
                onCue(.revealStarted(item.rarity))
                if item.rarity == .superRare { strongHaptic += 1 } else { normalHaptic += 1 }
                finish(item)
            } else {
                stage = .revealing(item, since: now, from: stage.approach(at: now))
            }
        }
    }

    private func skip() {
        switch stage {
        case .approaching: skipsReveal = true
        case .revealing(let item, _, _):
            field.clear()
            onCue(.skipped(item.rarity))
            finish(item)
        case .still, .retreating, .done: break
        }
    }

    /// 結果を出す。飛ばしても、最後まで見ても同じ
    private func finish(_ item: AquariumItem) {
        stage = .done(item)
        announceOnce(item)
    }

    private func announceOnce(_ item: AquariumItem) {
        guard !didAnnounce else { return }
        didAnnounce = true
        announce(ExploreText.foundSpoken(item))
    }

    /// 返事を待つ間、光が集まり続ける。どの生き物でも同じ色・同じ数
    private func gatherWhileWaiting() async {
        guard stage.isApproaching else { return }
        repeat {
            field.gather(to: spots.caveLight, color: ExploreStyle.sea, count: 10, duration: 0.9)
        } while await wait(0.9)
    }

    /// 演出の光の粒・振動・読み上げ。飛ばすと取り消される
    private func runReveal() async {
        guard let item = stage.revealingItem else { return }
        let timeline = RevealTimeline(rarity: item.rarity)
        onCue(.revealStarted(item.rarity))
        var elapsed = 0.0
        for step in steps(for: item, timeline).sorted(by: { $0.time < $1.time }) {
            guard await wait(step.time - elapsed) else { return }
            elapsed = step.time
            step.action()
        }
        guard await wait(timeline.end - elapsed) else { return }
        stage = .done(item)
    }

    private func steps(for item: AquariumItem, _ timeline: RevealTimeline) -> [RevealStep] {
        let rarity = item.rarity
        let color = ExploreStyle.color(of: rarity)
        var steps = timeline.haptics.map { time, haptic in
            RevealStep(time: time) {
                switch haptic {
                case .normal: normalHaptic += 1
                case .strong: strongHaptic += 1
                }
            }
        }
        steps.append(RevealStep(time: timeline.textTime) { announceOnce(item) })
        steps.append(RevealStep(time: 0) {
            field.gather(
                to: spots.caveLight, color: color, count: timeline.gatherCount, duration: timeline.push
            )
        })
        steps.append(RevealStep(time: timeline.revealTime) {
            field.bubbles(in: spots.bubbleArea, count: rarity == .common ? 10 : 8)
            if let burst = timeline.burst {
                field.burst(at: spots.creature, color: color, count: burst.count, speed: burst.speed)
            }
            if rarity == .superRare {
                field.flakes(in: spots.screen, color: ExploreStyle.goldFlake, count: 70, over: 2.4)
            }
        })
        // ふつうは、星から光を散らさない
        if rarity != .common {
            steps += (0..<rarity.stars).map { index in
                RevealStep(time: timeline.starTime(index)) {
                    guard let star = spots.stars[index] else { return }
                    field.burst(at: star, color: color, count: 6, speed: 87)
                }
            }
        }
        return steps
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

/// 演出の途中で 1 回だけ行うこと
private struct RevealStep {
    let time: Double
    let action: @MainActor () -> Void
}

/// 光の粒を出す場所（画面全体の座標）。画面の描き直しを起こさない
@MainActor
private final class LightSpots {
    var screen = CGRect.zero
    var creature = CGPoint.zero
    var stars: [Int: CGPoint] = [:]

    var caveLight: CGPoint {
        let point = ExploreStyle.caveLightPoint.point(in: screen.size)
        return CGPoint(x: screen.minX + point.x, y: screen.minY + point.y)
    }

    /// 泡は、画面の下から 5 分の 1 ほど上から出る（演出案の 1400 のうち 1100）
    var bubbleArea: CGRect {
        screen.insetBy(dx: screen.width * 0.06, dy: 0).offsetBy(dx: 0, dy: -screen.height * 0.214)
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

    var isApproaching: Bool {
        if case .approaching = self { return true }
        return false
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
        onCue: @escaping @MainActor (DiscoveryCue) -> Void = { _ in }
    ) -> some View {
        fullScreenCover(isPresented: Binding(
            get: { store.isPresented },
            // 閉じる操作は store が持つ
            set: { if !$0 { store.close() } }
        )) {
            DiscoveryCover(store: store, openAquarium: openAquarium, onCue: onCue)
        }
    }
}

#if DEBUG
#Preview("ふつう") { ExplorePreview.Flow(kind: .fish) }

#Preview("レア") { ExplorePreview.Flow(kind: .eel) }

#Preview("超レア") { ExplorePreview.Flow(kind: .ray) }

#Preview("1 回目はつながらない") { ExplorePreview.Flow(kind: .eel, failsFirst: true) }
#endif
