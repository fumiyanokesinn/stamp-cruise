import CoreText
import SwiftUI
import UIKit

/// アプリの文字の書体を決める 1 か所（D-504・D-309）。M PLUS Rounded 1c の Bold と ExtraBold。
/// 大きさの役割は SwiftUI の文字スタイルのまま、relativeTo で文字の大きさの設定に追従させる。
extension Theme {
    /// フォントの中の PostScript 名（METADATA の名前とは違う）
    static let boldFontName = "RoundedMplus1c-Bold"
    static let extraBoldFontName = "RoundedMplus1c-ExtraBold"

    /// 大きさの役割。title2 と headline は見出しで ExtraBold、ほかは Bold
    enum TextRole: CaseIterable {
        case title2, title3, headline, body, subheadline, footnote

        var style: Font.TextStyle {
            switch self {
            case .title2: .title2
            case .title3: .title3
            case .headline: .headline
            case .body: .body
            case .subheadline: .subheadline
            case .footnote: .footnote
            }
        }

        /// 標準の文字の大きさでの pt
        var size: CGFloat {
            switch self {
            case .title2: 22
            case .title3: 20
            case .headline, .body: 17
            case .subheadline: 15
            case .footnote: 13
            }
        }

        var isHeading: Bool { self == .title2 || self == .headline }
    }

    static func fontName(for role: TextRole) -> String {
        role.isHeading ? extraBoldFontName : boldFontName
    }

    /// 同梱のフォントをこのプロセスに登録する。2 つとも使えるときだけ true。何度呼んでもよい
    @discardableResult
    static func registerFonts() -> Bool { fontsRegistered }

    private static let fontsRegistered: Bool = {
        let names = [boldFontName: "MPLUSRounded1c-Bold", extraBoldFontName: "MPLUSRounded1c-ExtraBold"]
        for file in names.values {
            guard let url = Bundle.main.url(forResource: file, withExtension: "ttf") else { return false }
            var error: Unmanaged<CFError>?
            if !CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error) {
                // 登録済みは成功として扱う
                let code = error.map { CFErrorGetCode($0.takeRetainedValue()) }
                if code != CTFontManagerError.alreadyRegistered.rawValue { return false }
            }
        }
        return names.keys.allSatisfy { UIFont(name: $0, size: 12) != nil }
    }()

    /// 文字の書体。読み込めないときは system の rounded
    static func font(_ role: TextRole) -> Font {
        guard registerFonts() else {
            return .system(role.style, design: .rounded, weight: role.isHeading ? .heavy : .bold)
        }
        return .custom(fontName(for: role), size: role.size, relativeTo: role.style)
    }

    /// SF Symbols の大きさと太さだけを決める。書体（design）は指定しない（2 つの iconFont で同じ）
    static func iconFont(_ style: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        .system(style, weight: weight)
    }

    static func iconFont(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }
}
