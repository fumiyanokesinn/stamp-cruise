public enum RoutineIconCategory: String, CaseIterable, Sendable {
    case body = "からだ"
    case home = "いえ"
    case learning = "まなび"
    case mind = "こころ"
    case outing = "おでかけ"
}

public struct RoutineIcon: Identifiable, Sendable, Equatable {
    public let name: String
    public let accessibilityLabel: String
    public let category: RoutineIconCategory
    public var id: String { name }
}

/// D-310 の線画 48 個。保存済みの未知の名前も、表示するときは星にする。
public enum RoutineIconCatalog {
    public static let all: [RoutineIcon] = [
        RoutineIcon(name: "moon.zzz", accessibilityLabel: "寝る", category: .body),
        RoutineIcon(name: "drop", accessibilityLabel: "水", category: .body),
        RoutineIcon(name: "arrow.left.and.right", accessibilityLabel: "ストレッチ", category: .body),
        RoutineIcon(name: "bed.double", accessibilityLabel: "ベッド", category: .body),
        RoutineIcon(name: "mouth", accessibilityLabel: "歯みがき", category: .body),
        RoutineIcon(name: "bathtub", accessibilityLabel: "お風呂", category: .body),
        RoutineIcon(name: "fork.knife", accessibilityLabel: "食事", category: .body),
        RoutineIcon(name: "cup.and.saucer", accessibilityLabel: "飲みもの", category: .body),
        RoutineIcon(name: "pills", accessibilityLabel: "薬", category: .body),
        RoutineIcon(name: "heart", accessibilityLabel: "ハート", category: .body),
        RoutineIcon(name: "house", accessibilityLabel: "家", category: .home),
        RoutineIcon(name: "washer", accessibilityLabel: "洗濯", category: .home),
        RoutineIcon(name: "bubbles.and.sparkles", accessibilityLabel: "掃除", category: .home),
        RoutineIcon(name: "frying.pan", accessibilityLabel: "料理", category: .home),
        RoutineIcon(name: "trash", accessibilityLabel: "ゴミ出し", category: .home),
        RoutineIcon(name: "leaf", accessibilityLabel: "植物", category: .home),
        RoutineIcon(name: "pawprint", accessibilityLabel: "ペット", category: .home),
        RoutineIcon(name: "fish", accessibilityLabel: "魚", category: .home),
        RoutineIcon(name: "cart", accessibilityLabel: "買い物", category: .home),
        RoutineIcon(name: "archivebox", accessibilityLabel: "片付け", category: .home),
        RoutineIcon(name: "tshirt", accessibilityLabel: "服", category: .home),
        RoutineIcon(name: "book", accessibilityLabel: "本", category: .learning),
        RoutineIcon(name: "graduationcap", accessibilityLabel: "勉強", category: .learning),
        RoutineIcon(name: "pencil", accessibilityLabel: "えんぴつ", category: .learning),
        RoutineIcon(name: "pianokeys", accessibilityLabel: "ピアノ", category: .learning),
        RoutineIcon(name: "paintpalette", accessibilityLabel: "絵", category: .learning),
        RoutineIcon(name: "character.book.closed", accessibilityLabel: "英語", category: .learning),
        RoutineIcon(name: "clock", accessibilityLabel: "時計", category: .learning),
        RoutineIcon(name: "calendar", accessibilityLabel: "カレンダー", category: .learning),
        RoutineIcon(name: "laptopcomputer", accessibilityLabel: "パソコン", category: .learning),
        RoutineIcon(name: "face.smiling", accessibilityLabel: "にこにこ", category: .mind),
        RoutineIcon(name: "star", accessibilityLabel: "星", category: .mind),
        RoutineIcon(name: "music.note", accessibilityLabel: "音楽", category: .mind),
        RoutineIcon(name: "phone", accessibilityLabel: "電話", category: .mind),
        RoutineIcon(name: "envelope", accessibilityLabel: "手紙", category: .mind),
        RoutineIcon(name: "text.book.closed", accessibilityLabel: "日記", category: .mind),
        RoutineIcon(name: "gamecontroller", accessibilityLabel: "ゲーム", category: .mind),
        RoutineIcon(name: "camera", accessibilityLabel: "カメラ", category: .mind),
        RoutineIcon(name: "hands.clap", accessibilityLabel: "ありがとう", category: .mind),
        RoutineIcon(name: "bicycle", accessibilityLabel: "自転車", category: .outing),
        RoutineIcon(name: "car", accessibilityLabel: "車", category: .outing),
        RoutineIcon(name: "tram", accessibilityLabel: "電車", category: .outing),
        RoutineIcon(name: "airplane", accessibilityLabel: "飛行機", category: .outing),
        RoutineIcon(name: "map", accessibilityLabel: "地図", category: .outing),
        RoutineIcon(name: "sunrise", accessibilityLabel: "朝", category: .outing),
        RoutineIcon(name: "umbrella", accessibilityLabel: "かさ", category: .outing),
        RoutineIcon(name: "tree", accessibilityLabel: "公園", category: .outing),
        RoutineIcon(name: "bag", accessibilityLabel: "かばん", category: .outing)
    ]

    public static func icons(in category: RoutineIconCategory) -> [RoutineIcon] {
        all.filter { $0.category == category }
    }

    public static let defaultIcon = RoutineIcon(name: "star", accessibilityLabel: "星", category: .mind)

    public static func icon(named name: String) -> RoutineIcon {
        all.first { $0.name == name } ?? defaultIcon
    }
}
