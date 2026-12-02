import AVFoundation
import Observation
import UIKit

/// 効果音。名前は Audio/ の CAF のファイル名と同じ（E-066-audio）
enum SoundEffect: String, CaseIterable, Sendable {
    case reportDone, reportNotDone, arrive, cave, foundCommon, foundRare, foundUltra, tap
}

/// BGM。名前は Audio/ のファイル名と同じ
enum BGMTrack: String, CaseIterable, Sendable {
    /// 惑星に向かう（32 秒のループ）
    case bgmVoyage
    /// 探検・アクアリウム
    case bgmSea

    var fileExtension: String {
        switch self {
        case .bgmVoyage: "caf"
        case .bgmSea: "m4a"
        }
    }
}

/// 効果音と BGM を鳴らす。音が出せなくても例外・クラッシュ・待ちを起こさない。
/// - ambient: ほかのアプリの音楽を止めない。消音スイッチに従う
/// - BGM は裏に回ったら止め、表に戻ったら続きの曲を頭から流す
/// - 効果音・BGM の ON/OFF は UserDefaults に保存する（既定は両方 ON）
@MainActor
@Observable
final class SoundPlayer {
    static let shared = SoundPlayer()

    /// BGM の切り替え・ON/OFF のフェードの長さ
    static let fadeDuration: TimeInterval = 1.2

    private(set) var isSoundEffectsEnabled: Bool
    private(set) var isBGMEnabled: Bool
    /// 最後に setBGM で頼まれた曲。OFF や裏にいる間も覚えておく
    private(set) var requestedBGM: BGMTrack?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var effectPlayers: [SoundEffect: AVAudioPlayer] = [:]
    @ObservationIgnored private var bgmPlayer: AVAudioPlayer?
    @ObservationIgnored private var playingBGM: BGMTrack?
    @ObservationIgnored private var isInForeground: Bool
    @ObservationIgnored private var isSessionActive = false
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []

    private enum Key {
        static let effects = "soundPlayer.effectsEnabled"
        static let bgm = "soundPlayer.bgmEnabled"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isSoundEffectsEnabled = defaults.object(forKey: Key.effects) as? Bool ?? true
        isBGMEnabled = defaults.object(forKey: Key.bgm) as? Bool ?? true
        isInForeground = UIApplication.shared.applicationState != .background
        observeLifecycle()
    }

    // MARK: 呼び出し口

    func play(_ effect: SoundEffect) {
        guard isSoundEffectsEnabled, isInForeground else { return }
        activateSession()
        guard let player = effectPlayer(effect) else { return }
        player.currentTime = 0
        player.play()
    }

    /// nil で止める。同じ曲を続けて頼んでも切り替えない
    func setBGM(_ track: BGMTrack?) {
        requestedBGM = track
        syncBGM()
    }

    func setSoundEffectsEnabled(_ isOn: Bool) {
        isSoundEffectsEnabled = isOn
        defaults.set(isOn, forKey: Key.effects)
        if !isOn {
            for player in effectPlayers.values { player.stop() }
        }
    }

    func setBGMEnabled(_ isOn: Bool) {
        isBGMEnabled = isOn
        defaults.set(isOn, forKey: Key.bgm)
        syncBGM()
    }

    // MARK: BGM

    /// 鳴らすべき曲（ON・表・頼まれた曲）と鳴っている曲を合わせる
    private func syncBGM() {
        let wanted: BGMTrack? = isBGMEnabled && isInForeground ? requestedBGM : nil
        guard wanted != playingBGM else { return }
        // 裏では端末が音を止めるので、フェードせず今止める
        let fade = isInForeground ? Self.fadeDuration : 0
        if let old = bgmPlayer { retire(old, fade: fade) }
        bgmPlayer = nil
        playingBGM = nil
        guard let wanted else { return }
        activateSession()
        guard let player = makeBGMPlayer(wanted) else { return }
        bgmPlayer = player
        playingBGM = wanted
        player.setVolume(1, fadeDuration: fade)
    }

    private func makeBGMPlayer(_ track: BGMTrack) -> AVAudioPlayer? {
        guard let url = Bundle.main.url(forResource: track.rawValue, withExtension: track.fileExtension),
              let player = try? AVAudioPlayer(contentsOf: url) else { return nil }
        player.numberOfLoops = -1
        player.volume = 0
        player.prepareToPlay()
        return player.play() ? player : nil
    }

    private func retire(_ player: AVAudioPlayer, fade: TimeInterval) {
        guard fade > 0, player.isPlaying else {
            player.stop()
            return
        }
        player.setVolume(0, fadeDuration: fade)
        Task {
            try? await Task.sleep(for: .seconds(fade + 0.1))
            player.stop()
        }
    }

    // MARK: 効果音

    private func effectPlayer(_ effect: SoundEffect) -> AVAudioPlayer? {
        if let cached = effectPlayers[effect] { return cached }
        guard let url = Bundle.main.url(forResource: effect.rawValue, withExtension: "caf"),
              let player = try? AVAudioPlayer(contentsOf: url) else { return nil }
        player.prepareToPlay()
        effectPlayers[effect] = player
        return player
    }

    // MARK: セッションと表・裏

    /// ambient: ほかのアプリの音楽と混ざり、消音スイッチで消える。失敗しても次の呼び出しでやり直す
    private func activateSession() {
        guard !isSessionActive else { return }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.ambient, mode: .default)
            try session.setActive(true)
            isSessionActive = true
        } catch {
            isSessionActive = false
        }
    }

    private func observeLifecycle() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.didEnterBackground() }
        })
        observers.append(center.addObserver(
            forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.willEnterForeground() }
        })
        observers.append(center.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            MainActor.assumeIsolated { self?.interruption(endedRaw: raw) }
        })
    }

    private func didEnterBackground() {
        isInForeground = false
        isSessionActive = false
        syncBGM()
    }

    private func willEnterForeground() {
        isInForeground = true
        syncBGM()
    }

    /// 電話などで止まった BGM を、終わったら続きから戻す
    private func interruption(endedRaw raw: UInt?) {
        guard let raw, AVAudioSession.InterruptionType(rawValue: raw) == .ended else { return }
        isSessionActive = false
        guard isInForeground, let bgmPlayer, !bgmPlayer.isPlaying else { return }
        activateSession()
        bgmPlayer.play()
    }
}
