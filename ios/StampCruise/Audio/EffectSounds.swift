import StampCore

/// 演出の合図と音をつなぐ
extension SoundPlayer {
    func follow(_ cue: VoyageEffectCue) {
        switch cue {
        case .reportDone: play(.reportDone)
        case .reportNotDone: play(.reportNotDone)
        case .allReported: play(.allReported)
        case .arrive: play(.arrive)
        case .skipped:
            for effect in [SoundEffect.reportDone, .reportNotDone, .allReported, .arrive] { stop(effect) }
        }
    }

    func follow(_ cue: DiscoveryCue) {
        switch cue {
        case .cave: play(.cave)
        case .revealStarted(let rarity): play(Self.found(rarity))
        case .skipped(let rarity): stop(Self.found(rarity))
        }
    }

    private static func found(_ rarity: Rarity) -> SoundEffect {
        switch rarity {
        case .common: .foundCommon
        case .rare: .foundRare
        case .superRare: .foundUltra
        }
    }
}
