import XCTest
@testable import JarvisCore

final class FollowUpTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return calendar
    }()

    /// December 2026: the 14th is a Monday, the 20th a Sunday.
    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private func due(_ action: String, ended: Date, now: Date) -> Date {
        FollowUp.suggestion(for: action, meetingEnded: ended, now: now, calendar: calendar).due
    }

    func testNoDayOnAWeekdayIsTheNextMorning() {
        let now = date(16, 15)
        XCTAssertEqual(due("Update the pitch deck", ended: now, now: now), date(17, 10))
    }

    func testNoDayOnASaturdayEveningSkipsSunday() {
        let now = date(19, 18)
        XCTAssertEqual(due("Update the pitch deck", ended: now, now: now), date(21, 10))
    }

    func testNoDayOnAFridayEveningUsesSaturday() {
        let now = date(18, 18)
        XCTAssertEqual(due("Update the pitch deck", ended: now, now: now), date(19, 10))
    }

    func testNamedWeekdayIsTenInTheMorning() {
        let ended = date(14, 11)
        XCTAssertEqual(due("Send the revised quote to Rao by Friday", ended: ended, now: date(14, 12)), date(18, 10))
    }

    func testTomorrow() {
        let now = date(16, 15)
        XCTAssertEqual(due("Call Mehta tomorrow", ended: now, now: now), date(17, 10))
    }

    func testTimeGiven() {
        let now = date(16, 15)
        XCTAssertEqual(due("Call Rao at 4:30 pm on Friday", ended: now, now: now), date(18, 16, 30))
        XCTAssertEqual(due("Review the contract tomorrow at 9 am", ended: now, now: now), date(17, 9))
        XCTAssertEqual(due("Ping the team at 5", ended: now, now: now), date(16, 17))
    }

    func testTimeAlreadyGoneMovesToTomorrow() {
        let now = date(16, 15)
        XCTAssertEqual(due("Call Rao at 9 am", ended: now, now: now), date(17, 9))
    }

    func testDayAlreadyPastRollsToTheNextOne() {
        // Said on Monday, opened on Saturday: Wednesday has gone, so the next Wednesday.
        XCTAssertEqual(due("Share the numbers by Wednesday", ended: date(14, 11), now: date(19, 9)), date(23, 10))
    }

    func testCountedTimeIsFromNow() {
        let now = date(16, 15)
        XCTAssertEqual(due("Check the server in 2 hours", ended: now, now: now), date(16, 17))
    }

    func testTitleIsTidied() {
        let now = date(16, 15)
        let title = { (line: String) in
            FollowUp.suggestion(for: line, meetingEnded: now, now: now, calendar: self.calendar).title
        }
        XCTAssertEqual(title("- to send the revised quote to Rao by Friday."), "Send the revised quote to Rao by Friday")
        XCTAssertEqual(title("  1. To book the venue. "), "Book the venue")
        XCTAssertEqual(title("Call Mehta"), "Call Mehta")
        XCTAssertEqual(title("  "), "Follow up")
    }
}
