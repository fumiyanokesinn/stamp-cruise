import Foundation
@testable import StampCruise
import XCTest

final class SignInErrorTests: XCTestCase {
    func testURLErrorIsTransport() {
        XCTAssertEqual(SignInError(URLError(.cannotConnectToHost)), .transport)
        XCTAssertEqual(SignInError(URLError(.timedOut)), .transport)
    }

    func testBridgedURLErrorIsTransport() {
        let error = NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet)

        XCTAssertEqual(SignInError(error), .transport)
    }

    func testNonCommunicationErrorIsOther() {
        XCTAssertEqual(SignInError(NSError(domain: "test", code: 1)), .other)
    }
}
