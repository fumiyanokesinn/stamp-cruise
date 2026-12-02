import SwiftUI

/// 音のオン・オフ
struct SoundMenu: View {
    private let player = SoundPlayer.shared

    var body: some View {
        Menu {
            Toggle("効果音", isOn: Binding(
                get: { player.isSoundEffectsEnabled }, set: { player.setSoundEffectsEnabled($0) }
            ))
            Toggle("音楽", isOn: Binding(get: { player.isBGMEnabled }, set: { player.setBGMEnabled($0) }))
        } label: {
            // ツールバーの Menu は外からの色の指定が効かないので、濃い丸をここで敷く
            Image(systemName: isSilent ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(VoyageStyle.navy, in: .circle)
        }
        .accessibilityLabel("音")
        .accessibilityIdentifier("sound.menu")
    }

    private var isSilent: Bool { !player.isSoundEffectsEnabled && !player.isBGMEnabled }
}
