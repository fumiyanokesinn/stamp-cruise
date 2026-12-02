import StampCore
import SwiftUI

/// 生き物が泳ぐ水槽。動きを減らす設定では、決まった場所に置き、泡も出さない
struct AquariumTank: View {
    let aquarium: AquariumState
    let tap: (AquariumItem) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion {
            scene(at: 0, showsBubbles: false)
        } else {
            TimelineView(.animation) { timeline in
                let seconds = timeline.date.timeIntervalSinceReferenceDate
                scene(at: seconds.truncatingRemainder(dividingBy: 10_000), showsBubbles: true)
            }
        }
    }

    private func scene(at time: Double, showsBubbles: Bool) -> some View {
        GeometryReader { proxy in
            if showsBubbles { bubbles(at: time, in: proxy.size) }
            ForEach(swimmers) { swimmer in
                let side = swimmer.motion.side(count: swimmer.count, in: proxy.size)
                let pose = swimmer.motion.pose(
                    at: time, index: swimmer.index, count: swimmer.count, in: proxy.size
                )
                ArtImage(name: swimmer.item.asset, fallbackSymbol: "fish.fill")
                    .frame(width: side, height: side)
                    .rotationEffect(pose.angle, anchor: swimmer.motion.anchor)
                    .scaleEffect(x: pose.facing, y: pose.stretch)
                    .shadow(color: .black.opacity(0.25), radius: 8, y: 10)
                    .contentShape(.circle)
                    .onTapGesture { tap(swimmer.item) }
                    .position(pose.point)
            }
        }
    }

    private func bubbles(at time: Double, in size: CGSize) -> some View {
        Canvas { context, _ in
            for index in 0..<14 {
                let speed = 0.04 + Double(index % 4) * 0.012
                let rise = (time * speed + Double(index) * 0.137).truncatingRemainder(dividingBy: 1)
                let side = Double(5 + index % 5 * 3)
                let left = size.width * (0.08 + 0.065 * Double(index)) + 8 * sin(time + Double(index))
                let top = size.height * (0.85 - 0.8 * rise)
                let circle = CGRect(x: left - side / 2, y: top - side / 2, width: side, height: side)
                context.stroke(
                    Path(ellipseIn: circle), with: .color(.white.opacity(0.5 * (1 - rise))), lineWidth: 1.2
                )
            }
        }
        .allowsHitTesting(false)
    }

    /// 奥（エイ）から手前の順
    private var swimmers: [Swimmer] {
        aquarium.groups
            .flatMap { group in
                let items = aquarium.swimming(in: group)
                return items.enumerated().map { index, item in
                    Swimmer(
                        item: item, index: index, count: items.count, motion: SwimMotion(speciesId: item.speciesId)
                    )
                }
            }
            .sorted { $0.motion.depth < $1.motion.depth }
    }
}

private struct Swimmer: Identifiable {
    var id: UUID { item.id }
    let item: AquariumItem
    /// 同じ種類の中の番号と、泳いでいる数。場所を分ける
    let index: Int
    let count: Int
    let motion: SwimMotion
}

private struct SwimPose {
    var point: CGPoint
    /// 1 は絵のまま、-1 は左右の反転
    var facing: CGFloat = 1
    var stretch: CGFloat = 1
    var angle: Angle = .zero
}

/// 種類ごとの泳ぎ方
private enum SwimMotion {
    case fish, jellyfish, shrimp, eel, ray

    init(speciesId: String) {
        switch speciesId {
        case "aquaris-jellyfish": self = .jellyfish
        case "aquaris-shrimp": self = .shrimp
        case "aquaris-garden-eel": self = .eel
        case "aquaris-ray": self = .ray
        default: self = .fish
        }
    }

    /// 1 匹のときの大きさ
    private var fullSide: CGFloat {
        switch self {
        case .fish: 150
        case .jellyfish: 185
        case .shrimp: 115
        case .eel: 150
        case .ray: 215
        }
    }

    /// 種類ごとの泳ぐ深さ（0 が上）。種類どうしが重なりすぎないように分ける
    private var lane: CGFloat {
        switch self {
        case .jellyfish: 0.15
        case .fish: 0.33
        case .ray: 0.51
        case .eel: 0.76
        case .shrimp: 0.91
        }
    }

    /// 横は数で等分した幅に、縦は泳ぐ深さの幅に収まる大きさ
    func side(count: Int, in size: CGSize) -> CGFloat {
        min(fullSide, size.width / CGFloat(max(1, count)) * 0.94, size.height * fullSide / 620)
    }

    var depth: Int {
        switch self {
        case .ray: 0
        case .jellyfish: 1
        case .fish: 2
        case .shrimp: 3
        case .eel: 4
        }
    }

    /// スナニョロは砂に入った根元で揺れる
    var anchor: UnitPoint { self == .eel ? .bottom : .center }

    /// 横は、数で等分した自分の幅の中だけを動く。画面の外に出ず、同じ種類どうしが重ならない
    func pose(at time: Double, index: Int, count: Int, in size: CGSize) -> SwimPose {
        let slot = size.width / CGFloat(max(1, count))
        let side = side(count: count, in: size)
        let reach = max(0, (slot - side) / 2)
        let middle = slot * (CGFloat(index) + 0.5)
        let phase = time + Double(index) * 7.3

        func point(x: Double, y: Double = 0) -> CGPoint {
            // ゆれても上下にはみ出さない
            let edge = side * 0.54
            let wanted = size.height * (lane + y)
            return CGPoint(x: middle + reach * x, y: min(max(wanted, edge), max(edge, size.height - edge)))
        }

        switch self {
        case .fish:
            let turn = phase * 0.32
            return SwimPose(
                point: point(x: sin(turn), y: 0.02 * sin(phase * 0.9)),
                facing: cos(turn) >= 0 ? 1 : -1, angle: .degrees(3 * sin(phase * 2))
            )
        case .jellyfish:
            return SwimPose(
                point: point(x: 0.6 * sin(phase * 0.12 + 4), y: 0.02 * sin(phase * 0.5)),
                stretch: 1 + 0.04 * sin(phase * 1.6), angle: .degrees(4 * sin(phase * 0.6))
            )
        case .shrimp:
            let turn = phase * 0.2 + 1
            return SwimPose(
                point: point(x: sin(turn), y: 0.006 * abs(sin(phase * 3))),
                facing: cos(turn) >= 0 ? 1 : -1
            )
        case .eel:
            // 砂に入ったまま動かない。1 匹のときは右寄り
            return SwimPose(
                point: point(x: 0.6), facing: -1, angle: .degrees(5 * sin(phase * 0.9))
            )
        case .ray:
            let turn = phase * 0.18 + 2.2
            return SwimPose(
                point: point(x: sin(turn), y: 0.03 * sin(phase * 0.35)),
                facing: cos(turn) >= 0 ? 1 : -1, angle: .degrees(5 * sin(phase * 0.7))
            )
        }
    }
}

#if DEBUG
#Preview("水槽") {
    AquariumTank(aquarium: ExplorePreview.many) { _ in }
        .background { ArtBackground(name: "background-aquaris") }
}
#endif
