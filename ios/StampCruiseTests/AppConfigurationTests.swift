import Foundation
import StampCore
import XCTest

final class AppConfigurationTests: XCTestCase {
    func testBundleIdentifier() {
        XCTAssertEqual(Bundle.main.bundleIdentifier, "io.github.fumiyanokesinn.stampcruise")
    }

    func testDisplayName() {
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String, "スタンプクルーズ")
    }

    func testCoreIdentityMatchesApp() {
        XCTAssertEqual(
            Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String,
            AppIdentity.displayName
        )
    }
}
