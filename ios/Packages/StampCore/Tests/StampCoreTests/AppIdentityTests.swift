import StampCore
import XCTest

final class AppIdentityTests: XCTestCase {
    func testDisplayName() {
        XCTAssertEqual(AppIdentity.displayName, "スタンプクルーズ")
    }
}
