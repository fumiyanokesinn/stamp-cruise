import Foundation
import Observation
import StampCore
import SwiftUI

/// 起動の流れ: サインイン → ホームの読み込み。失敗したら「もう一度」でサインインからやり直す。
@MainActor
@Observable
final class HomeSession {
    enum SignInState: Equatable {
        case signingIn
        case failed
        case signedIn
    }

    private(set) var signInState: SignInState = .signingIn
    let store: HomeStore

    private let signIn: @MainActor () async throws -> Void
    private let announce: @MainActor (String) -> Void
    private var isRunning = false

    init(
        store: HomeStore,
        announce: @escaping @MainActor (String) -> Void = HomeSession.postAnnouncement,
        signIn: @escaping @MainActor () async throws -> Void
    ) {
        self.store = store
        self.announce = announce
        self.signIn = signIn
    }

    convenience init(configuration: LaunchConfiguration) {
        let client = SupabaseBackend.makeClient(url: configuration.url, key: configuration.key)
        self.init(store: HomeStore(gateway: SupabaseHomeGateway(client: client))) {
            try await SupabaseBackend.signIn(client, email: configuration.email, password: configuration.password)
        }
    }

    /// 画面に出す状態。サインインの途中と失敗は、読み込み中・オフラインと同じ見せ方にする。
    var phase: HomePhase {
        switch signInState {
        case .signingIn: .loading
        case .failed: .offline
        case .signedIn: store.phase
        }
    }

    func start() async {
        guard !isRunning else { return }
        isRunning = true
        defer { isRunning = false }

        signInState = .signingIn
        do {
            try await signIn()
        } catch {
            signInState = .failed
            return
        }
        signInState = .signedIn
        await store.load()
    }

    /// 押印する。失敗したら案内を VoiceOver で読み上げる（同じ案内が続いても毎回）。
    func tap(_ key: SlotKey) async {
        // 押印済み・送信中の丸は何も起きないので、前の案内を読み直さない
        guard store.slotState(key) == .unstamped else { return }
        await store.tap(key)
        if store.slotState(key) == .unstamped, let notice = store.notice {
            announce(notice)
        }
    }

    private static func postAnnouncement(_ text: String) {
        var message = AttributedString(text)
        // ボタンの読み上げに打ち消されないようにする
        message.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(message).post()
    }
}
