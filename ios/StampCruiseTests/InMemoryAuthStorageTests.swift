import Foundation
@testable import StampCruise
import XCTest

final class InMemoryAuthStorageTests: XCTestCase {
    func testStoreRetrieveRemove() {
        let storage = InMemoryAuthStorage()
        XCTAssertNil(storage.retrieve(key: "session"))

        storage.store(key: "session", value: Data("first".utf8))
        storage.store(key: "other", value: Data("kept".utf8))
        XCTAssertEqual(storage.retrieve(key: "session"), Data("first".utf8))

        storage.store(key: "session", value: Data("second".utf8))
        XCTAssertEqual(storage.retrieve(key: "session"), Data("second".utf8))

        storage.remove(key: "session")
        XCTAssertNil(storage.retrieve(key: "session"))
        XCTAssertEqual(storage.retrieve(key: "other"), Data("kept".utf8))
    }

    func testInstancesDoNotShareValues() {
        InMemoryAuthStorage().store(key: "session", value: Data("value".utf8))

        XCTAssertNil(InMemoryAuthStorage().retrieve(key: "session"))
    }
}
