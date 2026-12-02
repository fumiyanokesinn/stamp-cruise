import StampCore
import SwiftUI

/// 演出の進み具合を外へ知らせる合図。音をつなぐのは E-064-ios。
/// 頭は「印が灯る瞬間」（相手の報告や起動で見せるときは、演出を始める瞬間）。1 回の報告で鳴らすのは 1 つ
enum VoyageEffectCue: Sendable, Equatable {
    case reportDone, reportNotDone, allReported, arrive
    /// タップで飛ばした
    case skipped
}

/// バーが 1 つのびる動き。fraction は、のびた後の長さ（0〜1）
struct BarStep {
    let fraction: Double
    let land: @MainActor () -> Void
}

/// 全部報告の星座
struct Constellation: Equatable {
    struct Star: Equatable {
        let point: CGPoint
        let outcome: ReportOutcome
        var isLit = false
    }

    var stars: [Star]
    /// 見出しのすぐ上。文はここより上に置く
    let bannerBottom: CGFloat
    var isLinked = false
    var showsBanner = false
}

/// 到着の演出の段階
enum ArrivalStage: Int, Comparable {
    case dive, flash, sea, hammy, title, message, button

    static func < (left: Self, right: Self) -> Bool { left.rawValue < right.rawValue }
}

/// ホームの上半分に見せる値と、場面 1〜4 の演出（D-438）。
/// 数・バー・到着は、サーバーの確定が届いてから動かす
@MainActor
@Observable
final class VoyageDirector {
    let light = LightField()

    /// 見せている航行。progress は演出に合わせて少しずつ進む
    private(set) var voyage: VoyageState?
    private(set) var progress = 0
    /// 上半分に航行を見せるか。false なら explore の View にする
    private(set) var isVoyaging = true
    private(set) var isBarFull = false
    private(set) var haloCount = 0
    private(set) var hammy = HammyPerch.Pose.sit
    private(set) var isThanking = false
    private(set) var constellation: Constellation?
    private(set) var arrivalStage: ArrivalStage?
    private var lit: [UUID: Int] = [:]

    /// 到着後の報告で、探検のバーを動かす手順。E-064-ios がつなぐ。数はサーバーが返した差から作る
    @ObservationIgnored var exploreSteps: (@MainActor (VoyageSnapshot) -> [BarStep])?

    /// 報告の返事も演出も待っていない状態になったときに呼ぶ
    @ObservationIgnored var onIdle: (@MainActor () -> Void)?

    /// 見せ終えた出来事をサーバーに知らせる口。E-064-ios がつなぐ
    @ObservationIgnored private let ack: @MainActor (UUID) -> Void
    @ObservationIgnored private let onCue: @MainActor (VoyageEffectCue) -> Void
    @ObservationIgnored private let announce: @MainActor (String) -> Void

    @ObservationIgnored private var latest: VoyageState?
    @ObservationIgnored private var planned = 0
    @ObservationIgnored private var held: Set<UUID> = []
    @ObservationIgnored private var scenes: [EffectTimeline] = []
    @ObservationIgnored private var snapshot: VoyageSnapshot?
    /// サーバーが届けた、まだ見せていない出来事（古い順）
    @ObservationIgnored private var moments: [VoyageMoment] = []
    /// 今見せている到着
    @ObservationIgnored private var arrival: VoyageMoment?
    /// 見せ始めた出来事。サーバーから消えるまでの間に、もう一度出さない
    @ObservationIgnored private var taken: Set<UUID> = []
    @ObservationIgnored private var isShowingMoment = false
    @ObservationIgnored private var routineIds: [UUID] = []
    @ObservationIgnored private var marks: [UUID: CGPoint] = [:]
    @ObservationIgnored private var bar = CGRect.zero
    @ObservationIgnored private var screen = CGRect.zero

    init(
        ack: @escaping @MainActor (UUID) -> Void,
        onCue: @escaping @MainActor (VoyageEffectCue) -> Void = { _ in },
        announce: @escaping @MainActor (String) -> Void = VoiceOver.announce
    ) {
        self.ack = ack
        self.onCue = onCue
        self.announce = announce
    }

    var nearness: Double {
        VoyageState.nearness(progress: progress, required: voyage?.required ?? 0)
    }

    var isIdle: Bool { held.isEmpty && scenes.isEmpty && arrivalStage == nil }

    func litCount(_ routineId: UUID) -> Int { lit[routineId] ?? 0 }

    // MARK: 土台から

    /// 土台の状態が変わるたびに呼ぶ。isFresh は、サーバーから届いた状態なら true（端末に置いた前の状態なら false）
    func update(_ new: VoyageSnapshot, routineIds: [UUID], isFresh: Bool) {
        self.routineIds = routineIds
        receive(new, isFresh: isFresh)
        settle()
    }

    /// ReportSender の onEvent につなぐ
    func handle(_ event: ReportEvent) {
        switch event {
        case .started(let report):
            held.insert(report.clientId)
        case .ended(let report):
            held.remove(report.clientId)
            settle()
        case .confirmed(let report, let snapshot):
            held.remove(report.clientId)
            let wasVoyaging = isVoyaging
            receive(snapshot, isFresh: true)
            guard report.outcome != .pending else {
                settle()
                return
            }
            let steps = wasVoyaging ? voyageSteps() : exploreSteps?(snapshot) ?? []
            playReport(report, steps: steps)
        }
    }

    /// 持ち主を選び直したとき
    func reset() {
        skip()
        light.clear()
        snapshot = nil
        moments = []
        arrival = nil
        taken = []
        isShowingMoment = false
        constellation = nil
        voyage = nil
        latest = nil
        progress = 0
        planned = 0
        held = []
        lit = [:]
        isVoyaging = true
        isBarFull = false
        arrivalStage = nil
        marks = [:]
    }

    // MARK: 操作

    /// タップで飛ばす。結果は同じ
    func skip() {
        guard !scenes.isEmpty else { return }
        onCue(.skipped)
        light.clear()
        scenes.forEach { $0.skip() }
    }

    /// 「探検を始める」
    func finishArrival() {
        skip()
        if let arrival { ack(arrival.id) }
        arrival = nil
        isShowingMoment = false
        arrivalStage = nil
        isVoyaging = false
        isBarFull = false
        settle()
    }

    // MARK: 場所

    func setMark(_ routineId: UUID, _ center: CGPoint) { marks[routineId] = center }
    func setBar(_ frame: CGRect) { bar = frame }
    func setScreen(_ frame: CGRect) { screen = frame }

    private func barEnd(_ fraction: Double) -> CGPoint {
        CGPoint(x: bar.minX + max(14, bar.width * fraction), y: bar.midY)
    }

    // MARK: 見せる値

    private func receive(_ newSnapshot: VoyageSnapshot, isFresh: Bool) {
        snapshot = newSnapshot
        let new = newSnapshot.voyage
        // 端末に置いた前の状態の出来事は、もう見せたものかもしれないので使わない
        moments = isFresh ? newSnapshot.moments.filter { !taken.contains($0.id) } : []
        latest = new
        if voyage?.id != new?.id {
            progress = new?.progress ?? 0
            planned = progress
            isVoyaging = new?.status != .arrived || hasMoment(.arrived)
        }
        voyage = new
    }

    /// 報告の返事も演出も待っていないときだけ、最新の値に合わせる（相手の報告・取り直し）
    private func settle() {
        guard isIdle, let latest else { return }
        progress = latest.progress
        planned = progress
        if let moment = moments.first {
            take(moment)
            switch moment.kind {
            case .arrived:
                isVoyaging = true
                playArrival(moment)
            case .allReported:
                isVoyaging = latest.status == .traveling || hasMoment(.arrived)
                playAllReported(moment)
            }
        } else {
            isVoyaging = latest.status == .traveling
            onIdle?()
        }
    }

    private func hasMoment(_ kind: VoyageMoment.Kind) -> Bool { moments.contains { $0.kind == kind } }

    private func take(_ moment: VoyageMoment) {
        isShowingMoment = true
        taken.insert(moment.id)
        moments.removeAll { $0.id == moment.id }
    }

    private func voyageSteps() -> [BarStep] {
        guard let latest, latest.progress > planned else { return [] }
        let values = Array((planned + 1)...latest.progress)
        planned = latest.progress
        return values.map { value in
            BarStep(fraction: VoyageState.nearness(progress: value, required: latest.required)) { [weak self] in
                guard let self else { return }
                progress = max(progress, value)
            }
        }
    }

    // MARK: 演出

    private func play(_ steps: [EffectTimeline.Step]) {
        let scene = EffectTimeline()
        scenes.append(scene)
        scene.play(steps, still: light.isStill) { [weak self] in
            guard let self else { return }
            scenes.removeAll { $0 === scene }
            settle()
        }
    }

    private func playReport(_ report: PendingReport, steps bars: [BarStep]) {
        // 出来事の演出は 1 つずつ。動いている間に届いた出来事は、終わってから settle が見せる
        let moment = isShowingMoment
            ? nil
            : moments.first { $0.kind == .arrived } ?? moments.first { $0.kind == .allReported }
        if let moment { take(moment) }
        let arrives = moment?.kind == .arrived
        let celebrates = moment?.kind == .allReported
        let isDone = report.outcome == .done
        let color = VoyageStyle.color(of: report.outcome)
        let mark = marks[report.routineId]

        var steps: [EffectTimeline.Step] = [.init(0) { [self] pace in
            lit[report.routineId, default: 0] += 1
            let cue: VoyageEffectCue = arrives ? .arrive : celebrates ? .allReported
                : isDone ? .reportDone : .reportNotDone
            if pace.allowsHaptic {
                onCue(cue)
                if isDone { EffectHaptic.light.play() }
            }
            guard pace.isTimed, let mark else { return }
            if isDone {
                light.ring(at: mark, color: color)
                light.burst(at: mark, color: color)
            }
            light.ring(at: mark, color: color, duration: 1.7, delay: isDone ? 0.22 : 0)
        }]

        // 光が届くたびに、バーが 1 ずつのびる
        let first = isDone ? 0.2 : 0.3
        let flight = isDone ? 0.62 : 0.9
        var end = first + flight
        for (index, step) in bars.enumerated() {
            let start = first + Double(index) * 0.22
            end = start + flight
            steps.append(.init(start) { [self] pace in
                guard pace.isTimed, let mark else { return }
                light.orb(from: mark, to: barEnd(step.fraction), color: color, duration: flight)
            })
            steps.append(.init(end) { [self] pace in
                step.land()
                if pace.isTimed { light.burst(at: barEnd(step.fraction), color: color, count: 5, speed: 87) }
            })
        }
        if !bars.isEmpty, isVoyaging, !arrives, let voyage {
            let remaining = voyage.remaining
            steps.append(.init(end) { [self] _ in
                haloCount += 1
                announce(VoyageText.progressSpoken(voyage.planetName, remaining: remaining))
            })
        }

        if let moment, arrives {
            arrival = moment
            steps += arrivalSteps(from: end)
        } else if let moment, celebrates {
            steps += constellationSteps(from: end, moment: moment)
        } else {
            steps += nodSteps(from: end, isDone: isDone)
        }
        play(steps)
    }

    private func nodSteps(from end: TimeInterval, isDone: Bool) -> [EffectTimeline.Step] {
        [
            .init(end + (isDone ? 0.25 : 0.2)) { [self] pace in
                guard pace.isTimed else { return }
                hammy = .nod
                isThanking = !isDone
            },
            .init(end + (isDone ? 1.5 : 2.6)) { [self] _ in
                hammy = .sit
                isThanking = false
            }
        ]
    }

    /// 場面 3: 今日の印が空へのぼり、星座になる
    private func constellationSteps(from end: TimeInterval, moment: VoyageMoment) -> [EffectTimeline.Step] {
        let ids = routineIds
        let points = ConstellationLayout.points(count: ids.count, in: screen)
        let stars = zip(ids, points).map {
            Constellation.Star(point: $1, outcome: snapshot?.outcome(routineId: $0) ?? .pending)
        }
        let gap = min(0.09, 1 / Double(max(1, ids.count)))
        var steps: [EffectTimeline.Step] = [.init(end) { [self] _ in 
            constellation = Constellation(stars: stars, bannerBottom: bar.minY - 44)
        }]
        for (index, star) in stars.enumerated() {
            let start = end + 0.25 + Double(index) * gap
            let id = ids[index]
            steps.append(.init(start) { [self] pace in
                lit[id, default: 0] += 1
                guard pace.isTimed, let mark = marks[id] else { return }
                light.orb(from: mark, to: star.point, color: VoyageStyle.color(of: star.outcome), duration: 0.65)
            })
            steps.append(.init(start + 0.65) { [self] _ in constellation?.stars[index].isLit = true })
        }
        let gathered = end + 0.25 + Double(max(0, stars.count - 1)) * gap + 0.65
        let area = screen
        steps += [
            .init(gathered + 0.08) { [self] pace in
                constellation?.isLinked = true
                if pace.allowsHaptic { EffectHaptic.light.play() }
            },
            .init(gathered + 0.22) { pace in if pace.allowsHaptic { EffectHaptic.light.play() } },
            .init(gathered + 0.35) { [self] pace in
                constellation?.showsBanner = true
                hammy = .cheer
                if pace.isTimed {
                    light.rain(in: area, color: Color(red: 0.75, green: 0.91, blue: 1), count: 26, over: 2.2)
                    light.rain(in: area, color: VoyageStyle.gold, count: 10, over: 2.2)
                    light.orb(
                        from: CGPoint(x: area.maxX, y: area.minY + 20),
                        to: CGPoint(x: area.minX + area.width * 0.5, y: area.minY + area.height * 0.18),
                        color: .white, duration: 0.8
                    )
                } else if pace == .still {
                    announce(VoyageText.constellation.replacing("\n", with: ""))
                }
            },
            .init(gathered + 2) { [self] _ in
                ack(moment.id)
                isShowingMoment = false
                hammy = .sit
                // 動きを減らす設定では、止まった絵をしばらく見せてから消す
                if light.isStill { fadeStillConstellation() } else { constellation = nil }
            }
        ]
        return steps
    }

    private func fadeStillConstellation() {
        Task { [self] in
            try? await Task.sleep(for: .seconds(3))
            constellation = nil
        }
    }

    /// 場面 4: 惑星に飛びこみ、到着の画面へ
    private func arrivalSteps(from end: TimeInterval) -> [EffectTimeline.Step] {
        let dive = end + 0.5
        var steps: [EffectTimeline.Step] = [
            .init(end) { [self] _ in
                progress = voyage?.required ?? progress
                isBarFull = true
            },
            .init(dive) { [self] _ in arrivalStage = .dive },
            .init(dive + 1.05) { [self] _ in arrivalStage = .flash },
            .init(dive + 1.3) { [self] pace in
                arrivalStage = .sea
                isVoyaging = false
                if pace.isTimed { light.bubbles(in: screen, count: 16) }
            },
            .init(dive + 1.45) { [self] pace in
                arrivalStage = .hammy
                if pace.allowsHaptic { EffectHaptic.success.play() }
            },
            .init(dive + 1.9) { [self] _ in arrivalStage = .title },
            .init(dive + 2.15) { [self] _ in arrivalStage = .message },
            .init(dive + 2.5) { [self] _ in arrivalStage = .button }
        ]
        for (index, time) in [0.15, 0.4, 0.65, 0.9].enumerated() {
            steps.append(.init(dive + time) { pace in
                if pace.isTimed { EffectHaptic.soft(0.4 + 0.2 * Double(index)).play() }
            })
        }
        return steps
    }

    /// 印が灯ってから光が届き終わるまで。報告なしで見せるときも、音と絵の間をそろえる（D-439）
    private static let lightsLanded: TimeInterval = 1.04

    /// 相手の報告や起動で着いたとき
    private func playArrival(_ moment: VoyageMoment) {
        arrival = moment
        onCue(.arrive)
        play(arrivalSteps(from: Self.lightsLanded))
    }

    /// 見せ終える前にアプリが閉じた全部報告を、もう一度見せるとき
    private func playAllReported(_ moment: VoyageMoment) {
        onCue(.allReported)
        play(constellationSteps(from: Self.lightsLanded, moment: moment))
    }
}

/// 星座の星の並び。空の左上に置き、5 つまでは演出案の形、それより多いときは横に広げる
enum ConstellationLayout {
    private static let five: [(Double, Double)] = [
        (0.12, 0.19), (0.22, 0.11), (0.36, 0.085), (0.33, 0.16), (0.23, 0.225)
    ]

    static func points(count: Int, in area: CGRect) -> [CGPoint] {
        let spots: [(Double, Double)]
        if count <= five.count {
            spots = Array(five.prefix(count))
        } else {
            spots = (0..<count).map { index in
                let along = Double(index) / Double(count - 1)
                return (0.1 + 0.75 * along, 0.15 + 0.06 * sin(Double(index) * 2.4))
            }
        }
        return spots.map { CGPoint(x: area.minX + area.width * $0.0, y: area.minY + area.height * $0.1) }
    }
}
