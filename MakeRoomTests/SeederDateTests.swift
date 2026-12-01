#if DEBUG && targetEnvironment(simulator)
import XCTest
@testable import MakeRoom

/// The seeded photos must sit in one month, whatever time the UI tests run (a run at 00:50 on Dec 1 split them).
@MainActor
final class SeederDateTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Edmonton")!
        return calendar
    }

    private func date(_ text: String) -> Date {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = calendar.timeZone
        formatter.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime, .withDashSeparatorInDate]
        return formatter.date(from: text)!
    }

    func test_photosJustAfterAMonthStartsStayInThePreviousMonth() {
        let now = date("2026-12-01T00:50:00")
        let base = TestLibrarySeeder.photoBase(photos: 12, now: now, calendar: calendar)
        XCTAssertLessThanOrEqual(base, now)
        let oldest = base.addingTimeInterval(-11 * 3600)
        XCTAssertTrue(calendar.isDate(base, equalTo: oldest, toGranularity: .month))
        XCTAssertEqual(calendar.component(.month, from: base), 11)
    }

    func test_photosMidMonthStartNow() {
        let now = date("2026-11-30T23:00:00")
        XCTAssertEqual(TestLibrarySeeder.photoBase(photos: 12, now: now, calendar: calendar), now)
    }

    func test_newYearStaysInDecember() {
        let now = date("2027-01-01T03:00:00")
        let base = TestLibrarySeeder.photoBase(photos: 12, now: now, calendar: calendar)
        XCTAssertEqual(calendar.component(.year, from: base), 2026)
        XCTAssertEqual(calendar.component(.month, from: base), 12)
    }
}
#endif
