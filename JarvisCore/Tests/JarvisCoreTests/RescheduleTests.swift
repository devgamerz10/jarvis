import XCTest
@testable import JarvisCore

final class RescheduleTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata") ?? .gmt
        return calendar
    }

    private func date(_ day: Int, _ hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour)) ?? .distantPast
    }

    private func item(_ title: String, _ due: Date?, kind: ItemKind = .reminder, rule: RepeatRule? = nil) -> Item {
        Item(kind: kind, title: title, due: due, repeatRule: rule, createdAt: date(1, 9))
    }

    func testLengths() {
        let cases: [(String, Int)] = [
            ("Push everything today by one hour", 60),
            ("push everything by an hour", 60),
            ("delay all my tasks by 2 hours", 120),
            ("shift everything today by half an hour", 30),
            ("move everything by one and a half hours", 90),
            ("postpone everything by forty five minutes", 45),
            ("push the rest of the day's schedule back by 15 minutes", 15)
        ]
        for (text, minutes) in cases {
            XCTAssertEqual(RescheduleCommand.parse(text), RescheduleCommand(shift: .minutes(minutes)), text)
        }
    }

    func testTomorrowAndScope() {
        XCTAssertEqual(RescheduleCommand.parse("move everything to tomorrow"), RescheduleCommand(shift: .tomorrow))
        XCTAssertEqual(
            RescheduleCommand.parse("Move all my meetings to tomorrow"),
            RescheduleCommand(shift: .tomorrow, scope: .meetings))
        XCTAssertEqual(
            RescheduleCommand.parse("delay today's reminders by 10 minutes"),
            RescheduleCommand(shift: .minutes(10), scope: .reminders))
    }

    func testOneNamedItemIsLeftToThePlanner() {
        for text in [
            "move the Mehta meeting to tomorrow", "push the client call by one hour", "move everything",
            "move everything to Friday", "remind me to move all boxes tomorrow", "move all Mehta meetings to tomorrow",
            "what is everything today", "move everything earlier by one hour"
        ] {
            XCTAssertNil(RescheduleCommand.parse(text), text)
        }
    }

    func testMovesOnlyWhatIsLeftToday() {
        let items = [
            item("past", date(20, 9)), item("call", date(20, 15)), item("meet", date(20, 17), kind: .meeting),
            item("later", date(21, 10)), item("pill", date(20, 21), rule: .daily), item("note", nil, kind: .note)
        ]
        let plan = RescheduleCommand(shift: .minutes(60)).plan(items, now: date(20, 12), calendar: calendar)
        XCTAssertEqual(plan.moved.map(\.title), ["call", "meet"])
        XCTAssertEqual(plan.moved.map(\.due), [date(20, 16), date(20, 18)])
        XCTAssertEqual(plan.repeating, 1)

        let next = RescheduleCommand(shift: .tomorrow, scope: .meetings)
            .plan(items, now: date(20, 12), calendar: calendar)
        XCTAssertEqual(next.moved.map(\.due), [date(21, 17)])
        XCTAssertEqual(next.repeating, 0)
    }

    func testSentences() {
        XCTAssertEqual(
            RescheduleCommand(shift: .minutes(90)).sentence(moved: 2, repeating: 1),
            "Moved 2 things by 1 hour 30 minutes. Repeating ones stay where they are.")
        XCTAssertEqual(
            RescheduleCommand(shift: .tomorrow).sentence(moved: 0, repeating: 0), "Nothing left today to move.")
    }

    func testUndoPutsEveryItemBack() {
        let before = [item("a", date(20, 15)), item("b", date(20, 16))]
        let after = RescheduleCommand(shift: .tomorrow).plan(before, now: date(20, 12), calendar: calendar).moved
        XCTAssertEqual(ItemChange.moved(previous: before).reverted(in: after), before)
    }
}
