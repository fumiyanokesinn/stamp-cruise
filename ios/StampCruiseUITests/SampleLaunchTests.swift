import XCTest

final class SampleLaunchTests: XCTestCase {
    @MainActor
    func testSampleLaunch() {
        let app = XCUIApplication()
        app.launch()

        let coreValue = app.staticTexts["sample.coreValue"]
        XCTAssertTrue(coreValue.waitForExistence(timeout: 10))
        XCTAssertEqual(coreValue.label, "スタンプクルーズ")

        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.lifetime = .keepAlways
        attachment.name = "sample-launch"
        add(attachment)
    }
}
