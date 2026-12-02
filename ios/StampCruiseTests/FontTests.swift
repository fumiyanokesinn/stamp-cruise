import CoreText
import CryptoKit
import Foundation
import StampCore
@testable import StampCruise
import UIKit
import XCTest

/// D-504・D-309: 文字は M PLUS Rounded 1c（Bold・ExtraBold）。登録できないと落ちる。
final class FontTests: XCTestCase {
    private let boldName = "RoundedMplus1c-Bold"
    private let extraBoldName = "RoundedMplus1c-ExtraBold"

    /// 画面に出る文字: 文言・アプリ名・日付の見出し・seed の名前
    private var shownTexts: [String] {
        let weekdays = ["日", "月", "火", "水", "木", "金", "土"]
        let headings = (1...7).compactMap { FamilyDay(isoDate: "2026-12-0\($0)")?.heading }
        return [
            OwnerText.title, OwnerText.guidance, OwnerText.notConfigured, OwnerText.rejected,
            HomeText.sectionTitle, HomeText.empty, HomeText.offline, HomeText.retry,
            HomeText.unstampedValue, HomeText.stampedValue,
            AppIdentity.displayName,
            weekdays.joined(), "0123456789", "12月31日(水)", "iPhone Mac"
        ] + headings + [
            "水を飲む", "ストレッチ", "早めに寝る", "絵本を読む", "パパ", "ママ", "こども"
        ]
    }

    func testFontsRegisterAndLoadByPostScriptName() {
        XCTAssertTrue(Theme.registerFonts(), "フォントを登録できない")
        for name in [boldName, extraBoldName] {
            XCTAssertNotNil(UIFont(name: name, size: 17), "\(name) で UIFont を作れない")
        }
    }

    func testThemeUsesBoldForBodyAndExtraBoldForHeadings() {
        XCTAssertEqual(Theme.fontName(for: .body), boldName)
        XCTAssertEqual(Theme.fontName(for: .subheadline), boldName)
        XCTAssertEqual(Theme.fontName(for: .footnote), boldName)
        XCTAssertEqual(Theme.fontName(for: .title3), boldName)
        XCTAssertEqual(Theme.fontName(for: .title2), extraBoldName)
        XCTAssertEqual(Theme.fontName(for: .headline), extraBoldName)
    }

    func testJapaneseLatinAndDigitsAreNotReplacedBySystemFont() throws {
        XCTAssertTrue(Theme.registerFonts())
        for role in Theme.TextRole.allCases {
            let font = try XCTUnwrap(UIFont(name: Theme.fontName(for: role), size: 17))
            for sample in ["あいうアイウ漢字", "ABCabc", "0123456789"] {
                let range = CFRange(location: 0, length: sample.utf16.count)
                let used = CTFontCreateForString(font as CTFont, sample as CFString, range)
                XCTAssertEqual(CTFontCopyPostScriptName(used) as String, Theme.fontName(for: role), sample)
            }
        }
    }

    func testEveryShownCharacterIsInBothFonts() throws {
        XCTAssertTrue(Theme.registerFonts())
        for name in [boldName, extraBoldName] {
            let font = try XCTUnwrap(UIFont(name: name, size: 17)) as CTFont
            for text in shownTexts {
                for character in text where !character.isWhitespace && !character.isNewline {
                    for utf16 in String(character).utf16 {
                        var unit = utf16
                        var glyph: CGGlyph = 0
                        XCTAssertTrue(
                            CTFontGetGlyphsForCharacters(font, &unit, &glyph, 1) && glyph != 0,
                            "\(name) に「\(character)」が無い（\(text)）"
                        )
                    }
                }
            }
        }
    }

    func testFontFilesMatchSHA256SUMSAndBundledCopies() throws {
        let fonts = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("StampCruise/Fonts")
        let sums = try String(contentsOf: fonts.appendingPathComponent("SHA256SUMS"), encoding: .utf8)
        var expected: [String: String] = [:]
        for line in sums.split(separator: "\n") {
            let parts = line.split(separator: " ", omittingEmptySubsequences: true)
            if parts.count == 2 { expected[String(parts[1])] = String(parts[0]) }
        }
        XCTAssertEqual(Set(expected.keys), ["MPLUSRounded1c-Bold.ttf", "MPLUSRounded1c-ExtraBold.ttf"])

        for (file, sum) in expected {
            let source = try Data(contentsOf: fonts.appendingPathComponent(file))
            XCTAssertEqual(Self.sha256(source), sum, "\(file) のソースの sha256")
            let name = (file as NSString).deletingPathExtension
            let bundled = try XCTUnwrap(Bundle.main.url(forResource: name, withExtension: "ttf"), "\(file) がアプリに無い")
            XCTAssertEqual(Self.sha256(try Data(contentsOf: bundled)), sum, "\(file) のアプリの中の sha256")
        }
    }

    func testLicenseIsBundledButRecordsAreNot() {
        XCTAssertNotNil(Bundle.main.url(forResource: "OFL", withExtension: "txt"), "OFL.txt がアプリに無い")
        XCTAssertNil(Bundle.main.url(forResource: "README", withExtension: "md"))
        XCTAssertNil(Bundle.main.url(forResource: "SHA256SUMS", withExtension: nil))
    }

    private static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
