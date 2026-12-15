import XCTest
@testable import JarvisCore

private func makeCalendar(_ zone: String) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone)!
    return calendar
}

private func makeDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, calendar: Calendar) -> Date {
    var parts = DateComponents()
    parts.year = year
    parts.month = month
    parts.day = day
    parts.hour = hour
    parts.minute = minute
    return calendar.date(from: parts)!
}

final class RepeatRuleTests: XCTestCase {
    private let kolkata = makeCalendar("Asia/Kolkata")

    func testParseDaily() {
        XCTAssertEqual(RepeatRule.parse("every day at 9 pm"), .rule(.daily))
        XCTAssertEqual(RepeatRule.parse("daily"), .rule(.daily))
        XCTAssertEqual(RepeatRule.parse("each day"), .rule(.daily))
        XCTAssertEqual(RepeatRule.parse("Remind me Daily at 8"), .rule(.daily))
    }

    func testParseWeekdays() {
        XCTAssertEqual(RepeatRule.parse("every weekday"), .rule(.weekdays))
        XCTAssertEqual(RepeatRule.parse("Every Weekday at 9"), .rule(.weekdays))
    }

    func testParseWeekly() {
        XCTAssertEqual(RepeatRule.parse("every Monday at 10"), .rule(.weekly(weekday: 2)))
        XCTAssertEqual(RepeatRule.parse("every week on Monday"), .rule(.weekly(weekday: 2)))
        XCTAssertEqual(RepeatRule.parse("EVERY SUNDAY"), .rule(.weekly(weekday: 1)))
        XCTAssertEqual(RepeatRule.parse("every saturday"), .rule(.weekly(weekday: 7)))
    }

    func testParseMonthly() {
        XCTAssertEqual(RepeatRule.parse("every month on the 5th"), .rule(.monthly(day: 5)))
        XCTAssertEqual(RepeatRule.parse("every month on the 22nd"), .rule(.monthly(day: 22)))
        XCTAssertEqual(RepeatRule.parse("every month on the 31st"), .rule(.monthly(day: 31)))
    }

    func testParseUnsupported() {
        XCTAssertEqual(RepeatRule.parse("every other Tuesday"), .unsupported)
        XCTAssertEqual(RepeatRule.parse("every 3 hours"), .unsupported)
        XCTAssertEqual(RepeatRule.parse("each week"), .unsupported)
        XCTAssertEqual(RepeatRule.parse("every month"), .unsupported)
        XCTAssertEqual(RepeatRule.parse("every month on the 40th"), .unsupported)
        XCTAssertEqual(RepeatRule.parse("every"), .unsupported)
    }

    func testParseNone() {
        XCTAssertEqual(RepeatRule.parse("call the bank at 4"), .none)
        XCTAssertEqual(RepeatRule.parse(""), .none)
    }

    func testWeekdaysSkipsWeekend() {
        let friday = makeDate(2026, 12, 18, 21, 0, calendar: kolkata)
        let expected = makeDate(2026, 12, 21, 21, 0, calendar: kolkata)
        XCTAssertEqual(RepeatRule.weekdays.next(after: friday, calendar: kolkata), expected)
    }

    func testWeekdaysMidweek() {
        let tuesday = makeDate(2026, 12, 15, 10, 20, calendar: kolkata)
        let expected = makeDate(2026, 12, 16, 10, 20, calendar: kolkata)
        XCTAssertEqual(RepeatRule.weekdays.next(after: tuesday, calendar: kolkata), expected)
    }

    func testWeeklyIsStrictlyAfter() {
        let monday = makeDate(2026, 12, 14, 10, 0, calendar: kolkata)
        let expected = makeDate(2026, 12, 21, 10, 0, calendar: kolkata)
        XCTAssertEqual(RepeatRule.weekly(weekday: 2).next(after: monday, calendar: kolkata), expected)
    }

    func testWeeklyFromTuesdayToMonday() {
        let tuesday = makeDate(2026, 12, 15, 10, 20, calendar: kolkata)
        let expected = makeDate(2026, 12, 21, 10, 20, calendar: kolkata)
        XCTAssertEqual(RepeatRule.weekly(weekday: 2).next(after: tuesday, calendar: kolkata), expected)
    }

    func testMonthlyClampsToLastDay() {
        let jan31 = makeDate(2027, 1, 31, 9, 0, calendar: kolkata)
        let expected = makeDate(2027, 2, 28, 9, 0, calendar: kolkata)
        XCTAssertEqual(RepeatRule.monthly(day: 31).next(after: jan31, calendar: kolkata), expected)
    }

    func testMonthlySameMonthWhenStillAhead() {
        let dec1 = makeDate(2026, 12, 1, 8, 30, calendar: kolkata)
        let expected = makeDate(2026, 12, 5, 8, 30, calendar: kolkata)
        XCTAssertEqual(RepeatRule.monthly(day: 5).next(after: dec1, calendar: kolkata), expected)
    }

    func testMonthlyRollsIntoNextYear() {
        let dec5 = makeDate(2026, 12, 5, 8, 30, calendar: kolkata)
        let expected = makeDate(2027, 1, 5, 8, 30, calendar: kolkata)
        XCTAssertEqual(RepeatRule.monthly(day: 5).next(after: dec5, calendar: kolkata), expected)
    }

    func testDailyKeepsWallClockAcrossDaylightSaving() {
        let newYork = makeCalendar("America/New_York")
        // US clocks spring forward on Sunday 14 March 2027.
        let before = makeDate(2027, 3, 13, 21, 0, calendar: newYork)
        let next = RepeatRule.daily.next(after: before, calendar: newYork)
        let parts = newYork.dateComponents([.year, .month, .day, .hour, .minute], from: next)
        XCTAssertEqual(parts.year, 2027)
        XCTAssertEqual(parts.month, 3)
        XCTAssertEqual(parts.day, 14)
        XCTAssertEqual(parts.hour, 21)
        XCTAssertEqual(parts.minute, 0)
    }

    func testRuleRoundTripsThroughJSON() throws {
        let rules: [RepeatRule] = [.daily, .weekdays, .weekly(weekday: 3), .monthly(day: 12)]
        for rule in rules {
            let data = try JSONEncoder().encode(rule)
            XCTAssertEqual(try JSONDecoder().decode(RepeatRule.self, from: data), rule)
        }
    }
}
