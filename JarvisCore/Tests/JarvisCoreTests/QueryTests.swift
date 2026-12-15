import XCTest
@testable import JarvisCore

private let calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Asia/Kolkata")!
    return c
}()

private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    var parts = DateComponents()
    parts.year = 2026
    parts.month = 12
    parts.day = day
    parts.hour = hour
    parts.minute = minute
    return calendar.date(from: parts)!
}

private let now = date(15, 10, 20)   // Tuesday

private func item(_ kind: ItemKind, _ title: String, due: Date?, doneAt: Date? = nil) -> Item {
    Item(kind: kind, title: title, due: due,
         leadMinutes: kind == .meeting ? 10 : 0, doneAt: doneAt, createdAt: now)
}

private func ask(_ text: String, detected: Date? = nil, in items: [Item]) -> [Item] {
    Query.items(for: text, detected: detected, in: items, now: now, calendar: calendar)
}

final class QueryTests: XCTestCase {
    func testTomorrowReturnsOnlyThatDayInTimeOrder() {
        let late = item(.reminder, "pay rent", due: date(16, 17))
        let early = item(.meeting, "standup", due: date(16, 9))
        let today = item(.reminder, "today thing", due: date(15, 18))
        let friday = item(.reminder, "friday thing", due: date(18, 9))
        let note = item(.note, "tomorrow is busy", due: nil)
        let result = ask("what do I have tomorrow", detected: date(16, 0),
                         in: [late, today, friday, note, early])
        XCTAssertEqual(result, [early, late])
    }

    func testWhatsNextReturnsTheEleven() {
        let past = item(.reminder, "earlier", due: date(15, 9))
        let eleven = item(.meeting, "client call", due: date(15, 11))
        let evening = item(.reminder, "gym", due: date(15, 19))
        let done = item(.reminder, "done soon", due: date(15, 10, 30), doneAt: date(15, 10))
        let result = ask("what's next", in: [evening, past, done, eleven])
        XCTAssertEqual(result, [eleven])
    }

    func testWhatsNextShowsARepeatingItemAtItsNextOccurrence() {
        // Last due yesterday 21:00 and never moved on: next is tonight at 21:00.
        let pills = Item(kind: .reminder, title: "pills", due: date(14, 21), repeatRule: .daily, createdAt: now)
        let result = ask("what's next", in: [pills])
        XCTAssertEqual(result.map { $0.id }, [pills.id])
        XCTAssertEqual(result.first?.due, date(15, 21))
    }

    func testMorningBriefDoesNotCountARepeatingItemAsOverdue() {
        let pills = Item(kind: .reminder, title: "pills", due: date(14, 21), repeatRule: .daily, createdAt: now)
        XCTAssertEqual(Phrases.morningBrief([pills], now: now, calendar: calendar),
                       "No meetings today. 1 reminder today.")
    }

    func testNextMeetingSkipsReminders() {
        let reminder = item(.reminder, "gym", due: date(15, 11))
        let meeting = item(.meeting, "review", due: date(15, 15))
        XCTAssertEqual(ask("when is my next meeting", in: [reminder, meeting]), [meeting])
    }

    func testThisWeekReturnsNextSevenDays() {
        let inside = item(.reminder, "inside", due: date(21, 9))
        let outside = item(.reminder, "outside", due: date(22, 9))
        let earlier = item(.reminder, "earlier", due: date(16, 9))
        let result = ask("what's on this week", in: [inside, outside, earlier])
        XCTAssertEqual(result, [earlier, inside])
    }

    func testSearchFindsTheNoteByWords() {
        let note = item(.note, "Client wants delivery by Friday", due: nil)
        let other = item(.reminder, "buy milk", due: date(16, 9))
        XCTAssertEqual(ask("what did the client say about delivery", in: [other, note]), [note])
    }

    func testSearchWithNoMatchIsEmpty() {
        let other = item(.reminder, "buy milk", due: date(16, 9))
        XCTAssertEqual(ask("what about the invoice", in: [other]), [])
    }

    func testDoneItemsCountForSevenDays() {
        let eightDays = item(.reminder, "old report", due: date(10, 9),
                             doneAt: now.addingTimeInterval(-8 * 24 * 3600))
        let sixDays = item(.reminder, "recent report", due: date(10, 9),
                           doneAt: now.addingTimeInterval(-6 * 24 * 3600))
        let result = ask("what about the report", in: [eightDays, sixDays])
        XCTAssertEqual(result, [sixDays])
    }

    func testAtMostEightItems() {
        let many = (0..<12).map { item(.reminder, "task \($0)", due: date(16, 8, $0)) }
        XCTAssertEqual(ask("what do I have tomorrow", detected: date(16, 0), in: many).count, 8)
    }

    func testAnswerPhrases() {
        XCTAssertEqual(Phrases.answer([], now: now, calendar: calendar), "Nothing found.")
        XCTAssertEqual(Phrases.answer([], day: date(15, 0), now: now, calendar: calendar), "Nothing today.")
        XCTAssertEqual(Phrases.answer([], day: date(16, 0), now: now, calendar: calendar), "Nothing tomorrow.")
        XCTAssertEqual(Phrases.answer([], day: date(18, 0), now: now, calendar: calendar), "Nothing on Friday.")

        let call = item(.reminder, "client call", due: date(18, 16))
        let note = item(.note, "gate code is 1234", due: nil)
        XCTAssertEqual(Phrases.answer([call, note], now: now, calendar: calendar),
                       "client call Friday 4 pm, gate code is 1234.")
    }

    func testAnswerReadsAtMostFiveItems() {
        let many = (0..<7).map { item(.reminder, "task \($0)", due: date(16, 8 + $0)) }
        XCTAssertEqual(Phrases.answer(many, now: now, calendar: calendar),
                       "task 0 tomorrow 8 am, task 1 tomorrow 9 am, task 2 tomorrow 10 am, "
                       + "task 3 tomorrow 11 am, task 4 tomorrow 12 pm, and 2 more.")
    }

    func testConfirmationUsesAnswer() {
        XCTAssertEqual(Phrases.confirmation(for: .answer(items: []), now: now, calendar: calendar),
                       "Nothing found.")
        XCTAssertEqual(Phrases.confirmation(for: .answer(items: []), now: now, calendar: calendar,
                                            askedDay: date(18, 0)),
                       "Nothing on Friday.")
    }

    func testPlannerAnswersAQuestion() {
        let call = item(.reminder, "client call", due: date(16, 16))
        let heard = Heard(text: "what do I have tomorrow", kind: .question, title: "", detected: date(16, 0))
        XCTAssertEqual(Planner.plan(heard, items: [call], lastSavedID: nil, isFollowUp: false,
                                    now: now, calendar: calendar),
                       .answer(items: [call]))
        let empty = Heard(text: "what do I have on Friday", kind: .question, title: "", detected: date(18, 0))
        XCTAssertEqual(Planner.plan(empty, items: [call], lastSavedID: nil, isFollowUp: false,
                                    now: now, calendar: calendar),
                       .answer(items: []))
    }

    func testMorningBriefWithThreeMeetingsAndTwoOverdue() {
        let items = [
            item(.meeting, "standup", due: date(15, 11)),
            item(.meeting, "client call", due: date(15, 14)),
            item(.meeting, "review", due: date(15, 16)),
            item(.reminder, "pay rent", due: date(15, 18)),
            item(.reminder, "old one", due: date(14, 9)),
            item(.reminder, "older one", due: date(13, 9)),
            item(.reminder, "finished", due: date(14, 9), doneAt: date(14, 10)),
            item(.note, "just a note", due: nil)
        ]
        XCTAssertEqual(Phrases.morningBrief(items, now: now, calendar: calendar),
                       "Three meetings today. The first is standup at 11 am. 1 reminder today. 2 overdue.")
    }

    func testMorningBriefWhenEmpty() {
        XCTAssertEqual(Phrases.morningBrief([], now: now, calendar: calendar), "No meetings today.")
        let one = item(.meeting, "standup", due: date(15, 11, 30))
        XCTAssertEqual(Phrases.morningBrief([one], now: now, calendar: calendar),
                       "One meeting today. The first is standup at 11:30 am.")
    }
}
