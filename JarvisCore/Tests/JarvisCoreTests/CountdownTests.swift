import XCTest
@testable import JarvisCore

final class CountdownTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }
    /// 21 December 2026, 10:05 AM.
    private var now: Date { at(21, 10, 5) }

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private func words(_ due: Date) -> String? {
        Countdown.words(to: due, now: now, calendar: calendar)
    }

    func testAhead() {
        XCTAssertEqual(words(now), "now")
        XCTAssertEqual(words(at(21, 10, 6)), "in 1 min")
        XCTAssertEqual(words(at(21, 10, 30)), "in 25 min")
        XCTAssertEqual(words(at(21, 11, 5)), "in 1 h")
        XCTAssertEqual(words(at(21, 11, 25)), "in 1 h 20 min")
        XCTAssertEqual(words(at(21, 15, 30)), "in 5 h")
        XCTAssertEqual(words(at(22, 9)), "Tomorrow")
        XCTAssertNil(words(at(24, 9)))
    }

    func testLate() {
        XCTAssertEqual(words(at(21, 9, 55)), "10 min late")
        XCTAssertEqual(words(at(21, 8)), "2 h late")
        XCTAssertEqual(words(at(20, 17)), "Yesterday")
        XCTAssertEqual(words(at(18, 17)), "3 days late")
    }

    func testTicksRunDown() {
        XCTAssertEqual(Countdown.ticks(of: 30, to: at(21, 14), now: now), 30)
        XCTAssertEqual(Countdown.ticks(of: 30, to: at(21, 10, 30), now: now), 13)
        XCTAssertEqual(Countdown.ticks(of: 30, to: at(21, 10), now: now), 0)
    }

    func testMomentsAreAheadInOrderAndFew() {
        let due = at(21, 10, 30)
        let moments = Countdown.moments(dues: [due, at(21, 12), at(21, 13)], now: now)
        XCTAssertEqual(moments, moments.sorted())
        XCTAssertTrue(moments.allSatisfy { $0 > now })
        XCTAssertTrue(moments.contains(at(21, 10, 10)))
        XCTAssertTrue(moments.contains(at(21, 10, 27)))
        XCTAssertLessThan(moments.count, 60)
    }

    func testDaySpan() {
        let plain = DaySpan(hours: [10, 17])
        XCTAssertEqual(plain.marks.map(\.label), ["8 AM", "12", "4", "8 PM"])
        XCTAssertEqual(plain.place(14), 0.5, accuracy: 0.001)
        XCTAssertEqual(plain.place(2), 0)
        XCTAssertEqual(DaySpan(hours: [6, 21.5]).marks.map(\.label), ["4 AM", "8", "12", "4", "8", "12 AM"])
        XCTAssertEqual(DaySpan(hours: []), plain)
    }
}
