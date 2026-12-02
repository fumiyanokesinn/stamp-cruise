import SwiftUI

/// 音のオン・オフ
struct SoundMenu: View {
    private let player = SoundPlayer.shared

    var body: some View {
        Menu("音", systemImage: isSilent ? "speaker.slash.fill" : "speaker.wave.2.fill") {
            Toggle("効果音", isOn: Binding(
                get: { player.isSoundEffectsEnabled }, set: { player.setSoundEffectsEnabled($0) }
            ))
            Toggle("音楽", isOn: Binding(get: { player.isBGMEnabled }, set: { player.setBGMEnabled($0) }))
        }
        .accessibilityIdentifier("sound.menu")
    }

    private var isSilent: Bool { !player.isSoundEffectsEnabled && !player.isBGMEnabled }
}
