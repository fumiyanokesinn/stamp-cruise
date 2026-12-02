import SwiftUI

enum VoiceOver {
    /// 案内を VoiceOver で読み上げる。ボタンの読み上げに打ち消されないよう優先度を高くする。
    /// 画面の側は、この関数を直接呼ばず、注入された announce を使う（テストで差し替える）
    static func announce(_ text: String) {
        var message = AttributedString(text)
        message.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(message).post()
    }
}
