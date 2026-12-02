import AVFoundation
import Observation
import os
import UIKit

/// 効果音。名前は Audio/ の CAF のファイル名と同じ（E-066-audio・E-067-audio）。
/// 鳴らし始めは演出に合わせてある（秒数も演出に合わせて作ってあるので、頭を詰めたり遅らせたりしない）。
///
/// 使う側の決まり:
/// - 同じ回で arrive・allReported を鳴らすなら、その回の reportDone を鳴らさない（最後の報告の印が灯る瞬間は、
///   reportDone ではなく allReported か arrive だけを鳴らす。reportDone と重ねると音が濁る）
/// - 演出を飛ばしたら `SoundPlayer.stop(_:)` で止める（短くフェードして消える）
enum SoundEffect: String, CaseIterable, Sendable {
    /// 星が灯る瞬間（2.2 秒）
    case reportDone
    /// 月が灯る瞬間（2.4 秒）
    case reportNotDone
    /// 最後の報告の印が灯る瞬間。全部報告し終えた回に、reportDone の代わりに鳴らす（5.2 秒）
    case allReported
    /// 最後の報告の印が灯る瞬間。惑星に着く回に、reportDone の代わりに鳴らす（6.4 秒）
    case arrive
    /// 洞くつに着いた
    case cave
    /// 光へ近づき始める瞬間: ふつう（3.2 秒）・レア（4.6 秒）・超レア（6.6 秒）
    case foundCommon, foundRare, foundUltra
    /// ボタン
    case tap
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
    /// 同じ効果音を重ねて鳴らせる数（報告を続けて押したとき前の音を切らない）。超えたら一番古いのを短いフェードで消す
    static let maxOverlap = 3
    /// 重ねすぎで古い音を消すときと、stop(_:) の既定のフェードの長さ
    static let effectFadeDuration: TimeInterval = 0.25

    private(set) var isSoundEffectsEnabled: Bool
    private(set) var isBGMEnabled: Bool
    /// 最後に setBGM で頼まれた曲。OFF や裏にいる間も覚えておく
    private(set) var requestedBGM: BGMTrack?

    @ObservationIgnored private let defaults: UserDefaults
    /// 効果音ごとの鳴らし中・再利用待ちのプレーヤー。古い順
    @ObservationIgnored private var effectVoices: [SoundEffect: [AVAudioPlayer]] = [:]
    @ObservationIgnored private var bgmPlayer: AVAudioPlayer?
    @ObservationIgnored private var playingBGM: BGMTrack?
    @ObservationIgnored private var isInForeground: Bool
    @ObservationIgnored private var isSessionActive = false
    /// 準備の途中。終わると nil
    @ObservationIgnored private var activation: Task<Bool, Never>?
    /// 準備を待っている効果音
    @ObservationIgnored private var waitingEffects: [SoundEffect: Task<Void, Never>] = [:]
    /// BGM を切り替えるたびに変わる。準備を待つ間に変わった頼みを捨てる
    @ObservationIgnored private var bgmRequest = 0
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []

    nonisolated private static let logger = Logger(subsystem: "io.github.fumiyanokesinn.stampcruise", category: "sound")
    /// プレーヤーの操作を順に行う列。play() は中で音の準備をするので、画面の処理（メイン）の外で呼ぶ
    nonisolated private static let queue = DispatchQueue(label: "sound-player", qos: .userInteractive)
    /// 準備がこれより遅れたら、その効果音は鳴らさない（絵とずれて鳴るのを防ぐ）
    private static let longestWait: Duration = .milliseconds(250)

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
        prepareSession()
    }

    // MARK: 呼び出し口

    /// 効果音を鳴らす。同じ音が鳴っている最中でも前の音を切らず重ねる（最大 `maxOverlap`）。
    /// 最後の報告の印が灯る回は、reportDone を鳴らさず allReported か arrive だけを鳴らす（SoundEffect の説明を見る）
    func play(_ effect: SoundEffect) {
        guard isSoundEffectsEnabled, isInForeground else { return }
        if isSessionActive {
            start(effect)
            return
        }
        // ふだんは起動時と表に戻ったときに準備が終わっている。まだのときだけ、短く待つ
        let asked = ContinuousClock.now
        waitingEffects[effect]?.cancel()
        waitingEffects[effect] = Task {
            let isReady = await activateSession()
            guard !Task.isCancelled else { return }
            waitingEffects[effect] = nil
            guard isReady, isSoundEffectsEnabled, isInForeground,
                  asked.duration(to: .now) <= Self.longestWait else { return }
            start(effect)
        }
    }

    /// 鳴っている効果音を、短くフェードして止める。演出を飛ばしたときに使う。鳴っていなければ何もしない
    func stop(_ effect: SoundEffect, fade: TimeInterval = SoundPlayer.effectFadeDuration) {
        waitingEffects.removeValue(forKey: effect)?.cancel()
        guard let voices = effectVoices.removeValue(forKey: effect) else { return }
        for player in voices { retire(player, fade: fade) }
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
            for effect in SoundEffect.allCases { stop(effect, fade: 0.1) }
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
        playingBGM = wanted
        bgmRequest += 1
        guard let wanted else { return }
        let request = bgmRequest
        Task {
            let isReady = await activateSession()
            // 待つ間に、止める・切り替えるを頼まれた
            guard request == bgmRequest else { return }
            guard isReady, let player = makeBGMPlayer(wanted) else {
                // 次に頼まれたとき・表に戻ったときに、やり直せるようにする
                playingBGM = nil
                return
            }
            bgmPlayer = player
            let isPlaying = await Self.begin(player, name: wanted.rawValue, fade: fade)
            guard request == bgmRequest, !isPlaying else { return }
            bgmPlayer = nil
            playingBGM = nil
        }
    }

    private func makeBGMPlayer(_ track: BGMTrack) -> AVAudioPlayer? {
        guard let player = makePlayer(track.rawValue, track.fileExtension) else { return nil }
        player.numberOfLoops = -1
        player.volume = 0
        return player
    }

    /// 列の中で鳴らし始め、音量を上げる。鳴ったかどうかを返す
    private static func begin(_ player: AVAudioPlayer, name: String, fade: TimeInterval) async -> Bool {
        let held = Held(player)
        return await withCheckedContinuation { continuation in
            queue.async {
                held.player.prepareToPlay()
                let isPlaying = held.player.play()
                if isPlaying {
                    held.player.setVolume(1, fadeDuration: fade)
                } else {
                    logger.error("音を再生できない: \(name, privacy: .public)")
                }
                continuation.resume(returning: isPlaying)
            }
        }
    }

    /// ファイルを開く。開けなければ記録に書く
    private func makePlayer(_ name: String, _ fileExtension: String) -> AVAudioPlayer? {
        guard let url = Bundle.main.url(forResource: name, withExtension: fileExtension) else {
            Self.logger.error("音のファイルが無い: \(name, privacy: .public).\(fileExtension, privacy: .public)")
            return nil
        }
        do {
            return try AVAudioPlayer(contentsOf: url)
        } catch {
            Self.logger.error(
                "音のファイルを開けない: \(name, privacy: .public) \(error.localizedDescription, privacy: .public)"
            )
            return nil
        }
    }

    private func retire(_ player: AVAudioPlayer, fade: TimeInterval) {
        let held = Held(player)
        // 鳴らす頼みの後ろに並ぶので、鳴り始める前に止めても、必ず止まる
        Self.queue.async {
            guard fade > 0, held.player.isPlaying else {
                held.player.stop()
                return
            }
            held.player.setVolume(0, fadeDuration: fade)
            Self.queue.asyncAfter(deadline: .now() + fade + 0.1) { held.player.stop() }
        }
    }

    // MARK: 効果音

    private func start(_ effect: SoundEffect) {
        guard let player = voice(for: effect) else { return }
        let held = Held(player)
        Self.queue.async {
            held.player.currentTime = 0
            if !held.player.play() {
                Self.logger.error("音を再生できない: \(effect.rawValue, privacy: .public)")
            }
        }
    }

    /// 鳴らし終わったプレーヤーを使い回す。無ければ足し、上限なら一番古いのを短くフェードして替える。
    /// 返すプレーヤーは古い順の並びの最後に移す
    private func voice(for effect: SoundEffect) -> AVAudioPlayer? {
        var voices = effectVoices[effect] ?? []
        if let index = voices.firstIndex(where: { !$0.isPlaying }) {
            let player = voices.remove(at: index)
            voices.append(player)
            effectVoices[effect] = voices
            return player
        }
        if voices.count >= Self.maxOverlap {
            retire(voices.removeFirst(), fade: Self.effectFadeDuration)
        }
        guard let player = makePlayer(effect.rawValue, "caf") else {
            effectVoices[effect] = voices
            return nil
        }
        let held = Held(player)
        Self.queue.async { held.player.prepareToPlay() }
        voices.append(player)
        effectVoices[effect] = voices
        return player
    }

    // MARK: セッションと表・裏

    /// 音を鳴らす前に準備しておく。どちらも OFF なら何もしない
    private func prepareSession() {
        guard isInForeground, isSoundEffectsEnabled || isBGMEnabled else { return }
        Task { _ = await activateSession() }
    }

    /// ambient: ほかのアプリの音楽と混ざり、消音スイッチで消える。失敗しても次の呼び出しでやり直す。
    /// 時間がかかることがあるので、画面の処理（メイン）の外で行う
    private func activateSession() async -> Bool {
        if isSessionActive { return true }
        if let activation { return await activation.value }
        let task = Task.detached(priority: .userInitiated) { () -> Bool in
            let session = AVAudioSession.sharedInstance()
            do {
                try session.setCategory(.ambient, mode: .default)
                try session.setActive(true)
                return true
            } catch {
                Self.logger.error("音の準備に失敗: \(error.localizedDescription, privacy: .public)")
                return false
            }
        }
        activation = task
        let isReady = await task.value
        // 待つ間に裏へ回った・割り込まれたときは、その準備を使わない
        guard activation == task else { return false }
        activation = nil
        isSessionActive = isReady
        return isReady
    }

    private func deactivate() {
        activation = nil
        isSessionActive = false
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
        deactivate()
        syncBGM()
    }

    private func willEnterForeground() {
        isInForeground = true
        prepareSession()
        syncBGM()
    }

    /// 電話などで止まった BGM を、終わったら続きから戻す
    private func interruption(endedRaw raw: UInt?) {
        guard let raw, AVAudioSession.InterruptionType(rawValue: raw) == .ended else { return }
        deactivate()
        guard isInForeground else { return }
        let request = bgmRequest
        Task {
            guard await activateSession(), request == bgmRequest else { return }
            guard let bgmPlayer, !bgmPlayer.isPlaying else { return }
            _ = await Self.begin(bgmPlayer, name: "BGM（割り込みの後）", fade: 0)
        }
    }
}

/// プレーヤーを列に渡すための入れ物。鳴らす・止める・音量は、SoundPlayer の列の中だけで行う
private struct Held: @unchecked Sendable {
    let player: AVAudioPlayer

    init(_ player: AVAudioPlayer) { self.player = player }
}
