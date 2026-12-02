import Foundation
import StampCore

/// 場面 5「のぞく → 出会い」の、ある瞬間の見た目（演出案 effects.html の deai の秒数）。
/// 時刻はすべて、種類が届いてからの秒
struct RevealFrame {
    /// 画面を暗くする量（超レアだけ）
    var dim = 0.0
    /// 光の筋（超レアだけ）
    var rays = 0.0
    /// 鼓動のふるえ。0〜1
    var beat = 0.0
    /// 広がる輪。0〜1
    var rings: [Double] = []
    /// 発見の画面の濃さ
    var result = 1.0
    /// 0 は影、1 は姿が見える
    var lit = 1.0
    var creature = 1.0
    var creatureScale = 1.0
    /// 横から泳いでくる距離（画面の幅に対する割合）
    var creatureShift = 0.0
    var flash = 0.0
    var text = 1.0
    /// 星の大きさ。1 つずつ順にともる
    var stars: [Double]
    var buttons = 1.0
    /// 名前の上を金色が流れる位置（超レアだけ）。0〜1
    var shine = 0.0

    /// 演出が終わった後
    static func final(_ rarity: Rarity) -> RevealFrame {
        RevealFrame(stars: Array(repeating: 1, count: rarity.stars))
    }
}

struct RevealTimeline {
    enum Haptic {
        case normal, strong
    }

    let rarity: Rarity

    /// 光へ近づく長さ
    var push: Double {
        switch rarity {
        case .common: 0.9
        case .rare: 1.3
        case .superRare: 2.1
        }
    }

    /// 集まる光の数。めずらしいほど多い
    var gatherCount: Int {
        switch rarity {
        case .common: 10
        case .rare: 26
        case .superRare: 54
        }
    }

    /// 姿が現れるときに散る光（演出案の 644 幅の速さを 402 幅に直した値）。ふつうは散らさない
    var burst: (count: Int, speed: CGFloat)? {
        switch rarity {
        case .common: nil
        case .rare: (22, 125)
        case .superRare: (46, 187)
        }
    }

    /// 輪が広がり始める時刻。超レアでは鼓動も同じ
    var ringTimes: [Double] {
        switch rarity {
        case .common: []
        case .rare: [0.35, 0.75]
        case .superRare: [0.6, 1.2]
        }
    }

    /// 発見の画面（レア・超レアでは影）が出る
    var resultTime: Double {
        switch rarity {
        case .common: 1.03
        case .rare: 1.15
        case .superRare: 1.95
        }
    }

    /// 姿が現れる
    var revealTime: Double {
        switch rarity {
        case .common: 1.03
        case .rare: 1.85
        case .superRare: 3.05
        }
    }

    var textTime: Double { revealTime + (rarity == .common ? 0.42 : 0.35) }
    var buttonsTime: Double { textTime + 0.3 + 0.22 * Double(rarity.stars) }
    /// ボタンが出そろったら終わる（その後のタップはボタンに届く）
    var end: Double { buttonsTime + 0.4 }

    func starTime(_ index: Int) -> Double { textTime + 0.1 + 0.22 * Double(index) }

    /// ふつうは 1 回。レアは輪に合わせて 2 回。超レアは鼓動に合わせて 2 回と、現れるときに強く 1 回
    var haptics: [(time: Double, haptic: Haptic)] {
        switch rarity {
        case .common: [(revealTime, .normal)]
        case .rare: ringTimes.map { ($0, .normal) }
        case .superRare: ringTimes.map { ($0, .normal) } + [(revealTime, .strong)]
        }
    }

    func frame(at time: Double) -> RevealFrame {
        var frame = RevealFrame.final(rarity)
        frame.result = Self.ramp(time, from: resultTime, over: 0.35)
        frame.creature = Self.ramp(time, from: resultTime, over: 0.3)
        let flashTime = revealTime - (rarity == .common ? 0.23 : 0.12)
        frame.flash = Self.ramp(time, from: flashTime, over: 0.22)
            * (1 - Self.ramp(time, from: flashTime + 0.23, over: 0.7))
        frame.text = Self.ramp(time, from: textTime, over: 0.35)
        frame.stars = (0..<rarity.stars).map { Self.easeOut(Self.ramp(time, from: starTime($0), over: 0.35)) }
        frame.buttons = Self.ramp(time, from: buttonsTime, over: 0.4)
        if rarity == .common {
            frame.creatureShift = -0.8 * (1 - Self.easeOut(Self.ramp(time, from: resultTime + 0.06, over: 0.9)))
            return frame
        }
        frame.lit = Self.ramp(time, from: revealTime, over: 0.35)
        frame.creatureScale = 0.62 + 0.38 * Self.easeOut(Self.ramp(time, from: resultTime + 0.06, over: 1.1))
        frame.rings = ringTimes.map { Self.ramp(time, from: $0, over: 1.7) }
        if rarity == .superRare {
            frame.dim = 0.62 * Self.ramp(time, from: 0, over: 0.7)
            frame.rays = Self.ramp(time, from: 0.35, over: 0.8)
            frame.beat = ringTimes.map { sin(.pi * Self.ramp(time, from: $0, over: 0.5)) }.max() ?? 0
            frame.shine = Self.ramp(time, from: textTime + 0.2, over: 1.1)
        }
        return frame
    }

    /// start から duration 秒かけて 0 → 1
    static func ramp(_ time: Double, from start: Double, over duration: Double) -> Double {
        min(1, max(0, (time - start) / duration))
    }

    static func easeOut(_ value: Double) -> Double { 1 - pow(1 - value, 3) }
    static func easeIn(_ value: Double) -> Double { value * value }
}

/// 洞くつの光へ近づく動き。0（元の画面）〜1（光の中）。種類が届くまでは、どの生き物でも同じ
enum CaveApproach {
    /// 返事を待つ間。だんだんゆっくりになりながら、近づき続ける
    static func waiting(_ elapsed: Double) -> Double {
        0.6 * (1 - exp(-max(0, elapsed) / 1.2))
    }

    /// 種類が届いた後。今の近さから、光の中まで
    static func revealing(from start: Double, elapsed: Double, push: Double) -> Double {
        start + (1 - start) * RevealTimeline.easeIn(RevealTimeline.ramp(elapsed, from: 0, over: push))
    }

    /// つながらなかったとき。元の画面に戻る
    static func retreating(from start: Double, elapsed: Double) -> Double {
        start * (1 - RevealTimeline.easeOut(RevealTimeline.ramp(elapsed, from: 0, over: 0.6)))
    }
}
