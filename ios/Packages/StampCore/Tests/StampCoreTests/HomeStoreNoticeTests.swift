import Foundation
import StampCore
import XCTest

/// D-095 (3): 読み直しが成功したら notice を消す
@MainActor
final class HomeStoreNoticeTests: XCTestCase {
    private let waterMama = SlotKey(routineId: Seed.water, memberId: Seed.mama)
    private let sleepPapa = SlotKey(routineId: Seed.sleep, memberId: Seed.papa)

    private func loadedStoreWithNotice(_ gateway: MockHomeGateway) async -> HomeStore {
        let store = HomeStore(gateway: gateway)
        await store.load()
        await gateway.setStampErrors([HomeGatewayError.transport])
        await store.tap(waterMama)
        XCTAssertEqual(store.notice, HomeText.offline)
        return store
    }

    func testRefreshSuccessClearsNotice() async {
        let gateway = MockHomeGateway(Seed.data())
        let store = await loadedStoreWithNotice(gateway)
        await store.refresh()
        XCTAssertNil(store.notice)
    }

    func testLoadSuccessClearsNotice() async {
        let gateway = MockHomeGateway(Seed.data())
        let store = await loadedStoreWithNotice(gateway)
        await store.load()
        XCTAssertNil(store.notice)
    }

    func testFailedRefreshKeepsNotice() async {
        let gateway = MockHomeGateway(Seed.data())
        let store = await loadedStoreWithNotice(gateway)
        await gateway.setLoadResult(.failure(HomeGatewayError.transport))
        await store.refresh()
        XCTAssertEqual(store.notice, HomeText.offline)
    }

    func testNoticeAfterNotTodayStaysAfterItsOwnReload() async {
        let gateway = MockHomeGateway(Seed.data())
        let store = HomeStore(gateway: gateway)
        await store.load()
        await gateway.setStampErrors([HomeGatewayError.server(code: "SC001")])
        await store.tap(waterMama)
        XCTAssertEqual(store.notice, HomeText.offline)
    }

    func testStampFailureDuringRefreshIsNotClearedByThatRefresh() async {
        let gateway = MockHomeGateway(Seed.data())
        let store = HomeStore(gateway: gateway)
        await store.load()

        await gateway.holdNextLoad()
        let refresh = Task { await store.refresh() }
        await gateway.waitUntilLoadIsHeld()

        await gateway.setStampErrors([HomeGatewayError.transport])
        await store.tap(sleepPapa)
        XCTAssertEqual(store.notice, HomeText.offline)

        await gateway.releaseLoad()
        await refresh.value
        XCTAssertEqual(store.notice, HomeText.offline, "失敗より前に始まった読み直しの成功で消さない")

        await store.refresh()
        XCTAssertNil(store.notice, "その後に始めた読み直しの成功で消える")
    }
}
