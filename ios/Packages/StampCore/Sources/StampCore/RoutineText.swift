public enum RoutineText {
    public static let listTitle = "やること管理"
    public static let add = "＋ やることを新規登録"
    public static let empty = "まだやることがありません。新しく登録しよう"
    public static let everyone = "みんな"
    public static let finished = "おわり"
    public static let nameRequired = "名前を入れてね"
    public static let assigneeRequired = "担当する人をえらんでね"
    public static let weekdayRequired = "曜日をえらんでね"
    public static let invalidUntil = "終了日は開始日より後にしてね"
    public static let noNextDays = "次の予定はありません"
    public static let custom = "カスタム…"
    public static let duplicate = "複製"
    public static let delete = "このやることを削除"
    public static let deleteConfirmation = "このやることを削除する？ これまでのスタンプは残ります"
    public static let deleteConfirm = "削除する"
    public static let deleteCancel = "やめる"
    public static let reorderAgain = "もう一度ならべてね"
    public static let routineLimit = "やることは 50 件までです。つかわないものを削除してね"
    public static let alreadyDeleted = "このやることは、もう削除されています"

    public static func sectionTitle(_ freq: RoutineFreq, count: Int) -> String {
        "\(freq.sectionTitle) (\(count))"
    }

    public static func timeLabel(_ timeOfDay: String) -> String { HomeText.routineTime(timeOfDay) }
}
