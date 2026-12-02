public enum HomeText {
    public static let sectionTitle = "今日のやること"
    public static let anytimeTitle = "いつでも"
    public static func routineTime(_ timeOfDay: String) -> String { "\(timeOfDay)ごろ" }
    public static let empty = "今日のやることはまだありません"
    public static let offline = "つながらないみたい。つながったらもう一度ためしてね"
    public static let retry = "もう一度"
    public static let unstampedValue = "未押印"
    public static let stampedValue = "押印済み"
}
