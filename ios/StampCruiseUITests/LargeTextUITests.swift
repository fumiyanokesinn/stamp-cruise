import XCTest

/// 文字を最大（AccessibilityXXXL）にしても、全部の画面で文字が切れず、スクロールで全部に届く（D-504・D-309）。
/// 確かめること:
/// - 要素の枠の全体が画面の中に入るまでスクロールする（isHittable は一部が見えるだけで true になるので使わない）。
///   画面より大きい要素は、上端と下端の両方に届くこと
/// - 文字の要素の枠の高さが、標準の文字のときの 2 倍以上（文字の設定が効いている。起動引数が効かず標準のままだと落ちる）
/// - 2 文の文言（message）は、行数の分の高さがある（標準で 2 行、最大でも 2 行以上。lineLimit で省略されると、
///   標準と最大のどちらでも落ちる。比だけでは標準も同じく省略されるので見つけられない）
/// スクリーンショットは名前の末尾に -large を付けて残す。-bottom-large はスクロールした後に撮る。
/// 押印の案内（home.stampNotice）は、押印の通信を失敗させる手段がテスト用の家族のデータを変えずには無いので開かない。
@MainActor
final class LargeTextUITests: XCTestCase {
    private let timeout: TimeInterval = 15
    private let seedTitles = ["水を飲む", "ストレッチ", "早めに寝る", "絵本を読む"]

    /// 本文（body）の 1 行の高さ。標準と最大（実測）
    private static let bodyLine: CGFloat = 24
    private static let bodyLineLarge: CGFloat = 67

    private struct Probe {
        let name: String
        /// 標準の文字の高さの 2 倍以上あることを確かめる文字の要素か（ボタン・カードは確かめない）
        var isText = true
        /// 文言が出す行数の下限（「。」で改行する 2 文の文言は 2）。省略（lineLimit）や切り取りを見つける
        var minLines = 1
        let find: (XCUIApplication) -> XCUIElement
    }

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    // MARK: - 持ち主の画面

    func testOwnerChoice() {
        verify("owner-choice", probes: [
            id("owner.title"), id("owner.guidance"), choice("パパ"), choice("ママ")
        ]) { large in
            self.launchOwner(large: large, reset: true)
        }
    }

    func testOwnerError() {
        verify("owner-error", probes: [id("owner.title"), choice("ママ"), message("owner.message")]) { large in
            let app = self.launchOwner(large: large, reset: true, mamaPassword: LocalSupabase.wrongPassword)
            self.choose("ママ", in: app)
            return app
        }
    }

    func testOwnerOffline() {
        verify("owner-offline", probes: [id("owner.title"), choice("ママ"), message("owner.message")]) { large in
            let app = self.launchOwner(large: large, reset: true, url: LocalSupabase.unreachableURL)
            self.choose("ママ", in: app)
            return app
        }
    }

    func testMissingConfiguration() {
        verify("owner-missing", probes: [
            Probe(name: "アプリ名") { $0.staticTexts["スタンプクルーズ"] }, message("owner.missingMessage")
        ]) { large in
            let app = XCUIApplication()
            if large { app.launchArguments = Self.largestText }
            app.launch()
            return app
        }
    }

    // MARK: - ホーム

    func testHome() {
        verify("home", probes: [
            id("home.dateHeading"), id("home.sectionTitle")
        ] + seedTitles.map(titleText) + [
            Probe(name: "いちばん下の丸", isText: false) {
                $0.buttons.matching(identifier: "home.stampButton")
                    .matching(NSPredicate(format: "label == %@", "絵本を読む ママ")).firstMatch
            }
        ]) { large in
            let app = XCUIApplication()
            app.launchEnvironment = LocalSupabase.launchEnvironment(email: LocalSupabase.mamaEmail)
            if large { app.launchArguments = Self.largestText }
            app.launch()
            return app
        }
    }

    func testHomeEmpty() {
        verify("home-empty", probes: [id("home.dateHeading"), id("home.emptyMessage")]) { large in
            let app = XCUIApplication()
            app.launchEnvironment = LocalSupabase.launchEnvironment(email: LocalSupabase.emptyFamilyEmail)
            if large { app.launchArguments = Self.largestText }
            app.launch()
            return app
        }
    }

    /// 選択済みで接続先に届かない起動（D-040・D-302）
    func testHomeOffline() {
        chooseMamaOnce()
        verify("home-offline", probes: [
            message("home.offlineMessage"), Probe(name: "もう一度", isText: false) { $0.buttons["home.retryButton"] }
        ]) { large in
            self.launchOwner(large: large, url: LocalSupabase.unreachableURL)
        }
    }

    /// 選択済みで、サーバーに資格情報を断られた起動（D-307 (1)）
    func testHomeRejected() {
        chooseMamaOnce()
        verify("home-rejected", probes: [
            message("owner.message"), Probe(name: "もう一度", isText: false) { $0.buttons["home.retryButton"] }
        ]) { large in
            self.launchOwner(large: large, sessionBreak: true, mamaPassword: LocalSupabase.wrongPassword)
        }
    }

    // MARK: - 確認の流れ

    /// 標準の文字で開いて高さを測り、最大の文字で開き直して、高さと届くことを確かめる
    private func verify(_ name: String, probes: [Probe], open: (_ large: Bool) -> XCUIApplication) {
        var standardHeights: [String: CGFloat] = [:]
        let standardApp = open(false)
        for probe in probes {
            let element = probe.find(standardApp)
            XCTAssertTrue(element.waitForExistence(timeout: timeout), "標準: \(probe.name) が出ない")
            standardHeights[probe.name] = element.frame.height
            if probe.minLines > 1 {
                XCTAssertGreaterThanOrEqual(
                    element.frame.height, CGFloat(probe.minLines) * Self.bodyLine * 0.9,
                    "標準: \(probe.name) の高さ \(element.frame.height) が \(probe.minLines) 行分に足りない（省略されている）"
                )
            }
        }
        standardApp.terminate()

        let app = open(true)
        for probe in probes {
            XCTAssertTrue(probe.find(app).waitForExistence(timeout: timeout), "最大: \(probe.name) が出ない")
        }
        // 高さの記録（標準 → 最大の比）
        let report = probes.compactMap { probe -> String? in
            guard let standard = standardHeights[probe.name] else { return nil }
            let large = probe.find(app).frame.height
            return "\(probe.name): \(standard) -> \(large) (x\(large / standard))"
        }.joined(separator: "\n")
        let heights = XCTAttachment(string: report)
        heights.lifetime = .keepAlways
        heights.name = "\(name)-heights"
        add(heights)
        attachScreenshot(of: app, name: "\(name)-large")

        for probe in probes {
            let element = probe.find(app)
            if probe.isText, let standard = standardHeights[probe.name] {
                XCTAssertGreaterThanOrEqual(
                    element.frame.height, standard * 2,
                    "\(probe.name): 最大の文字の高さ \(element.frame.height) が標準 \(standard) の 2 倍未満（省略されたか、文字の設定が効いていない）"
                )
            }
            if probe.minLines > 1 {
                XCTAssertGreaterThanOrEqual(
                    element.frame.height, CGFloat(probe.minLines) * Self.bodyLineLarge * 0.9,
                    "最大: \(probe.name) の高さ \(element.frame.height) が \(probe.minLines) 行分に足りない（省略されている）"
                )
            }
            reveal(element, named: probe.name, in: app)
        }
        // 最後の要素までスクロールした後の画面
        attachScreenshot(of: app, name: "\(name)-bottom-large")
    }

    // MARK: - スクロール

    /// 要素の枠の全体が画面の中に入るまでスクロールする。画面より大きい要素は上端と下端の両方に届く
    private func reveal(_ element: XCUIElement, named name: String, in app: XCUIApplication) {
        let window = app.windows.firstMatch.frame
        let top = window.minY + 60
        let bottom = window.maxY - 34
        let tolerance: CGFloat = 1.5

        if element.frame.height <= bottom - top {
            for _ in 0..<12 {
                let frame = element.frame
                if frame.minY >= top - tolerance && frame.maxY <= bottom + tolerance { return }
                drag(frame.maxY > bottom ? frame.maxY - bottom + 12 : frame.minY - top - 12, in: app)
            }
            let frame = element.frame
            XCTAssertTrue(
                frame.minY >= top - tolerance && frame.maxY <= bottom + tolerance,
                "\(name) の枠 \(frame) が画面（\(top)〜\(bottom)）に全部入らない"
            )
        } else {
            for _ in 0..<12 where element.frame.minY < top - tolerance {
                drag(element.frame.minY - top - 12, in: app)
            }
            XCTAssertGreaterThanOrEqual(element.frame.minY, top - tolerance, "\(name) の上端に届かない")
            for _ in 0..<12 where element.frame.maxY > bottom + tolerance {
                drag(element.frame.maxY - bottom + 12, in: app)
            }
            XCTAssertLessThanOrEqual(element.frame.maxY, bottom + tolerance, "\(name) の下端に届かない")
        }
    }

    /// 正の値で内容が上へ動く（指を上へ動かす）。1 回の動きは画面の半分まで
    private func drag(_ distance: CGFloat, in app: XCUIApplication) {
        let window = app.windows.firstMatch.frame
        let limit = window.height * 0.5
        let clamped = max(-limit, min(limit, distance))
        let amount = abs(clamped) < 8 ? (clamped < 0 ? -8 : 8) : clamped
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = start.withOffset(CGVector(dx: 0, dy: -amount))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.4)
    }

    // MARK: - 起動と操作

    private static let largestText = [
        "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
    ]

    private func launchOwner(
        large: Bool,
        reset: Bool = false,
        sessionBreak: Bool = false,
        url: String = LocalSupabase.url,
        mamaPassword: String = LocalSupabase.password
    ) -> XCUIApplication {
        var environment = LocalSupabase.ownerEnvironment(url: url, mamaPassword: mamaPassword)
        if reset { environment["STAMPCRUISE_OWNER_RESET"] = "1" }
        if sessionBreak { environment["STAMPCRUISE_SESSION_BREAK"] = "1" }
        let app = XCUIApplication()
        app.launchEnvironment = environment
        if large { app.launchArguments = Self.largestText }
        app.launch()
        return app
    }

    /// 持ち主の選択（ママ）を保存した状態にする（標準の文字で選び、終了する）
    private func chooseMamaOnce() {
        let app = launchOwner(large: false, reset: true)
        choose("ママ", in: app)
        XCTAssertTrue(
            app.descendants(matching: .any).matching(identifier: "home.routineRow").firstMatch
                .waitForExistence(timeout: timeout),
            "ホームが出ない"
        )
        app.terminate()
    }

    /// 「。」で改行する 2 文の文言（SentenceText）
    private func message(_ identifier: String) -> Probe {
        Probe(name: identifier, minLines: 2) {
            $0.descendants(matching: .any).matching(identifier: identifier).firstMatch
        }
    }

    private func id(_ identifier: String) -> Probe {
        Probe(name: identifier) { $0.descendants(matching: .any).matching(identifier: identifier).firstMatch }
    }

    private func choice(_ name: String) -> Probe {
        Probe(name: "選択肢 \(name)", isText: false) { self.choiceButton(name, in: $0) }
    }

    private func titleText(_ title: String) -> Probe {
        Probe(name: "行 \(title)") {
            $0.staticTexts.matching(NSPredicate(format: "label == %@", title)).firstMatch
        }
    }

    private func choiceButton(_ name: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(identifier: "owner.choice").matching(
            NSPredicate(format: "label == %@", name)
        ).firstMatch
    }

    private func choose(_ name: String, in app: XCUIApplication) {
        let button = choiceButton(name, in: app)
        XCTAssertTrue(button.waitForExistence(timeout: timeout), "\(name)の選択肢が出ない")
        reveal(button, named: "選択肢 \(name)", in: app)
        button.tap()
    }

    private func attachScreenshot(of app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.lifetime = .keepAlways
        attachment.name = name
        add(attachment)
    }
}
