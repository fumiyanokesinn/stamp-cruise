import Foundation
@testable import StampCruise
import XCTest

final class LaunchConfigurationTests: XCTestCase {
    private let complete = [
        "STAMPCRUISE_SUPABASE_URL": "http://backend.invalid:1234",
        "STAMPCRUISE_SUPABASE_KEY": "dummy-key",
        "STAMPCRUISE_TEST_EMAIL": "member@test.invalid",
        "STAMPCRUISE_TEST_PASSWORD": "dummy-password"
    ]

    func testCompleteEnvironment() throws {
        let configuration = try XCTUnwrap(LaunchConfiguration.load(from: complete))

        XCTAssertEqual(configuration.url, URL(string: "http://backend.invalid:1234"))
        XCTAssertEqual(configuration.key, "dummy-key")
        XCTAssertEqual(configuration.email, "member@test.invalid")
        XCTAssertEqual(configuration.password, "dummy-password")
    }

    func testHTTPSURL() {
        var environment = complete
        environment["STAMPCRUISE_SUPABASE_URL"] = "https://backend.invalid"

        XCTAssertNotNil(LaunchConfiguration.load(from: environment))
    }

    func testEachMissingValue() {
        for name in complete.keys {
            var environment = complete
            environment[name] = nil

            XCTAssertNil(LaunchConfiguration.load(from: environment), "missing: \(name)")
        }
    }

    func testEachEmptyValue() {
        for name in complete.keys {
            var environment = complete
            environment[name] = ""

            XCTAssertNil(LaunchConfiguration.load(from: environment), "empty: \(name)")
        }
    }

    func testInvalidURL() {
        let addresses = [
            "not a url",
            "backend.invalid",
            "backend.invalid:1234",
            "ftp://backend.invalid",
            "file:///tmp/backend",
            "http://",
            "https:///path"
        ]
        for address in addresses {
            var environment = complete
            environment["STAMPCRUISE_SUPABASE_URL"] = address

            XCTAssertNil(LaunchConfiguration.load(from: environment), "URL: \(address)")
        }
    }
}
