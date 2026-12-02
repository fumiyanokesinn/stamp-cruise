import Foundation
import StampCore
import XCTest

final class FamilyDayNextStartTests: XCTestCase {
    private func iso(_ text: String) -> Date {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)!
    }

    private func nextStart(_ day: String, _ zone: String, _ hour: Int) -> Date? {
        FamilyDay(isoDate: day)!.nextStart(timeZoneIdentifier: zone, dayStartHour: hour)
    }

    func testTokyoFourAM() {
        XCTAssertEqual(nextStart("2026-12-01", "Asia/Tokyo", 4), iso("2026-12-02T04:00:00+09:00"))
    }

    func testMidnight() {
        XCTAssertEqual(nextStart("2026-12-01", "Asia/Tokyo", 0), iso("2026-12-02T00:00:00+09:00"))
    }

    func testOtherTimeZone() {
        XCTAssertEqual(nextStart("2026-12-01", "Pacific/Honolulu", 4), iso("2026-12-02T04:00:00-10:00"))
        XCTAssertEqual(nextStart("2026-12-31", "UTC", 5), iso("2027-01-01T05:00:00Z"))
    }

    func testDaylightSavingTimeSkippedHourUsesNextValidTime() {
        // America/New_York は 2026-03-08 02:00 が存在しない（01:59 の次が 03:00）
        XCTAssertEqual(nextStart("2026-03-07", "America/New_York", 2), iso("2026-03-08T03:00:00-04:00"))
    }

    func testDaylightSavingTimeOrdinaryDay() {
        XCTAssertEqual(nextStart("2026-03-08", "America/New_York", 4), iso("2026-03-09T04:00:00-04:00"))
        XCTAssertEqual(nextStart("2026-11-01", "America/New_York", 4), iso("2026-11-02T04:00:00-05:00"))
    }

    func testInvalidTimeZoneIsNil() {
        XCTAssertNil(nextStart("2026-12-01", "Mars/Olympus", 4))
        XCTAssertNil(nextStart("2026-12-01", "", 4))
    }

    func testIgnoresDeviceDefaultTimeZone() {
        let original = NSTimeZone.default
        defer { NSTimeZone.default = original }
        for zone in ["Pacific/Auckland", "America/Los_Angeles"] {
            NSTimeZone.default = TimeZone(identifier: zone)!
            XCTAssertEqual(nextStart("2026-12-01", "Asia/Tokyo", 4), iso("2026-12-02T04:00:00+09:00"), zone)
            XCTAssertEqual(
                nextStart("2026-03-07", "America/New_York", 2), iso("2026-03-08T03:00:00-04:00"), zone
            )
        }
    }
}
