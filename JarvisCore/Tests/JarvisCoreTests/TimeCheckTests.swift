import XCTest
@testable import JarvisCore

final class TimeCheckTests: XCTestCase {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return c
    }

    /// A date in December 2026 (15 is Tuesday).
    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        var parts = DateComponents()
        parts.year = 2026
        parts.month = 12
        parts.day = day
        parts.hour = hour
        parts.minute = minute
        return calendar.date(from: parts)!
    }

    private var now: Date { date(15, 10, 20) }

    private func gap(_ text: String, _ detected: Date?) -> TimeGap {
        TimeCheck.gap(in: text, detected: detected, now: now, calendar: calendar)
    }

    func testHourWithoutAmPm() {
        XCTAssertEqual(gap("remind me at 4", date(15, 16)), .missingAmPm(hour: 4, minute: 0))
        XCTAssertEqual(gap("remind me at 4:30", date(15, 16, 30)), .missingAmPm(hour: 4, minute: 30))
    }

    func testCompleteTimes() {
        XCTAssertEqual(gap("remind me at 4 pm", date(15, 16)), .none)
        XCTAssertEqual(gap("remind me at 4 in the afternoon", date(15, 16)), .none)
        XCTAssertEqual(gap("remind me at 16:00", date(15, 16)), .none)
        XCTAssertEqual(gap("remind me in 20 minutes", date(15, 10, 40)), .none)
        XCTAssertEqual(gap("remind me at noon", date(15, 12)), .none)
        XCTAssertEqual(gap("remind me tonight at 9", date(15, 21)), .none)
    }

    func testMissingTime() {
        XCTAssertEqual(gap("remind me on Friday", date(18, 12)), .missingTime)
        XCTAssertEqual(gap("remind me tomorrow morning", date(16, 9)), .missingTime)
        XCTAssertEqual(gap("remind me about the bill", nil), .missingTime)
    }

    func testPastWithDayNamed() {
        XCTAssertEqual(gap("remind me yesterday at 5 pm", date(14, 17)), .inThePast)
        XCTAssertEqual(gap("remind me today at 9 am", date(15, 9)), .inThePast)
    }

    func testPastWithoutDayRollsToTomorrow() {
        let detected = date(15, 9)
        XCTAssertEqual(gap("remind me at 9 am", detected), .none)
        let result = TimeCheck.resolved(detected, text: "remind me at 9 am", now: now, calendar: calendar)
        XCTAssertEqual(result, date(16, 9))
    }

    func testResolvedKeepsFutureAndNamedDays() {
        let future = date(15, 16)
        XCTAssertEqual(TimeCheck.resolved(future, text: "at 4 pm", now: now, calendar: calendar), future)
        let named = date(15, 9)
        XCTAssertEqual(TimeCheck.resolved(named, text: "today at 9 am", now: now, calendar: calendar), named)
    }

    func testBareNumberThatIsNotATimeIsIgnored() {
        XCTAssertEqual(gap("remind me to buy 4 apples at 6 pm", date(15, 18)), .none)
    }

    func testCalendarDateCountsAsDay() {
        XCTAssertEqual(gap("remind me on December 20", date(20, 12)), .missingTime)
        XCTAssertEqual(gap("remind me on the 20th at 3 pm", date(20, 15)), .none)
    }
}
