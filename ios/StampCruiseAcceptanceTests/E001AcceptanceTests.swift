import XCTest

/// E-001 受入テスト（QA 作成）。実装役のテストとは独立に、受入条件 3・4・6 を UI から確かめる。
final class E001AcceptanceTests: XCTestCase {
    private let bundleIdentifier = "io.github.fumiyanokesinn.stampcruise"
    private let displayName = "スタンプクルーズ"

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    /// 受入条件 3: Bundle ID で起動でき、ホームに出る名前（app の label）が表示名と一致する
    @MainActor
    func testAppLaunchesByBundleIdentifierWithDisplayName() {
        let app = XCUIApplication(bundleIdentifier: bundleIdentifier)
        app.launch()

        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15), "Bundle ID \(bundleIdentifier) で前面起動しない")
        XCTAssertEqual(app.label, displayName)
    }

    /// 受入条件 4・6: サンプル画面に StampCore の値（AppIdentity.displayName）が画面内に見える状態で出る
    @MainActor
    func testSampleScreenShowsCoreValueOnScreen() {
        let app = XCUIApplication(bundleIdentifier: bundleIdentifier)
        app.launch()

        let coreValue = app.staticTexts[displayName]
        XCTAssertTrue(coreValue.waitForExistence(timeout: 15), "サンプル画面に「\(displayName)」が出ない")
        XCTAssertTrue(coreValue.isHittable, "表示要素が画面上で操作可能な位置にない")

        let window = app.windows.firstMatch.frame
        let frame = coreValue.frame
        XCTAssertGreaterThan(frame.width, 0)
        XCTAssertGreaterThan(frame.height, 0)
        XCTAssertTrue(window.contains(frame), "表示要素が画面外: \(frame) / \(window)")
        XCTAssertEqual(app.state, .runningForeground, "起動後にクラッシュまたは背面化")

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.lifetime = .keepAlways
        attachment.name = "E-001-acceptance-sample-screen"
        add(attachment)
    }
}
