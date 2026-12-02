import Foundation
import StampCore
import XCTest

final class FamilyDayTests: XCTestCase {
    private let headings = [
        "2026-12-01": "12月1日(火)",
        "2027-01-03": "1月3日(日)",
        "2024-02-29": "2月29日(木)"
    ]

    func testHeadingAndIsoDate() {
        for (isoDate, heading) in headings {
            let day = FamilyDay(isoDate: isoDate)
            XCTAssertEqual(day?.heading, heading, isoDate)
            XCTAssertEqual(day?.isoDate, isoDate)
        }
    }

    func testHeadingDoesNotDependOnDeviceTimeZone() throws {
        let original = NSTimeZone.default
        defer { NSTimeZone.default = original }
        for hours in [-10, 14] {
            NSTimeZone.default = try XCTUnwrap(TimeZone(secondsFromGMT: hours * 3600))
            for (isoDate, heading) in headings {
                XCTAssertEqual(FamilyDay(isoDate: isoDate)?.heading, heading, "UTC\(hours) \(isoDate)")
            }
        }
    }

    func testInvalidStringsAreNil() {
        let invalid = [
            "2026-13-01", "2026-02-30", "abc", "", "2025-02-29", "2026-00-10", "2026-12-00",
            "2026-1-3", "2026/12/01", "2026-12-01T00:00:00Z", " 2026-12-01", "+026-12-01",
            "2026-12-+1", "２０２６-12-01", "2026--12-01"
        ]
        for string in invalid {
            XCTAssertNil(FamilyDay(isoDate: string), string)
        }
    }
}
