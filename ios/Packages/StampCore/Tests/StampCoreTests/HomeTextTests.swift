import StampCore
import XCTest

final class HomeTextTests: XCTestCase {
    func testStrings() {
        XCTAssertEqual(HomeText.sectionTitle, "今日のやること")
        XCTAssertEqual(HomeText.empty, "今日のやることはまだありません")
        XCTAssertEqual(HomeText.offline, "つながらないみたい。つながったらもう一度ためしてね")
        XCTAssertEqual(HomeText.retry, "もう一度")
        XCTAssertEqual(HomeText.signInPending, "ログインは準備中です")
        XCTAssertEqual(HomeText.unstampedValue, "未押印")
        XCTAssertEqual(HomeText.stampedValue, "押印済み")
    }
}
