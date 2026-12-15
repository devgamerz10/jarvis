import XCTest
@testable import JarvisCore

private func makeDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
    var parts = DateComponents()
    parts.year = year
    parts.month = month
    parts.day = day
    parts.hour = hour
    parts.minute = minute
    return calendar.date(from: parts)!
}

final class ItemTests: XCTestCase {
    private let now = makeDate(2026, 12, 15, 10, 20)

    func testMeetingAlertIsLeadMinutesBeforeDue() {
        let item = Item(
            kind: .meeting,
            title: "Standup",
            due: makeDate(2026, 12, 16, 11, 0),
            leadMinutes: 10,
            createdAt: now
        )
        XCTAssertEqual(item.alertAt, makeDate(2026, 12, 16, 10, 50))
    }

    func testReminderAlertIsDueTime() {
        let due = makeDate(2026, 12, 15, 16, 0)
        let item = Item(kind: .reminder, title: "Call the bank", due: due, createdAt: now)
        XCTAssertEqual(item.leadMinutes, 0)
        XCTAssertEqual(item.alertAt, due)
    }

    func testNoteHasNoAlert() {
        let item = Item(kind: .note, title: "Buy milk", due: nil, createdAt: now)
        XCTAssertNil(item.alertAt)
        XCTAssertNil(item.repeatRule)
        XCTAssertNil(item.doneAt)
    }

    func testRoundTripsThroughJSON() throws {
        let item = Item(
            kind: .meeting,
            title: "Review",
            due: makeDate(2026, 12, 16, 11, 0),
            leadMinutes: 10,
            repeatRule: .weekly(weekday: 4),
            doneAt: makeDate(2026, 12, 16, 11, 30),
            createdAt: now
        )
        let data = try JSONEncoder().encode(item)
        let decoded = try JSONDecoder().decode(Item.self, from: data)
        XCTAssertEqual(decoded, item)
    }

    func testNoteRoundTripsThroughJSON() throws {
        let item = Item(kind: .note, title: "Idea", due: nil, createdAt: now)
        let data = try JSONEncoder().encode(item)
        XCTAssertEqual(try JSONDecoder().decode(Item.self, from: data), item)
    }

    func testSnoozeMovesTheAlertNotTheDue() {
        let due = makeDate(2026, 12, 15, 10, 0)
        let snooze = makeDate(2026, 12, 15, 10, 30)
        let item = Item(kind: .meeting, title: "Standup", due: due, leadMinutes: 10,
                        createdAt: now, snoozedUntil: snooze)
        XCTAssertEqual(item.due, due)
        XCTAssertEqual(item.alertAt, snooze)
    }

    func testDecodesOldFileWithoutSnoozedUntil() throws {
        let json = """
        {"id":"E621E1F8-C36C-495A-93FC-0C247A3E6E5F","kind":"reminder","title":"Pay rent",
         "due":787000000,"leadMinutes":0,"createdAt":786000000}
        """
        let item = try JSONDecoder().decode(Item.self, from: Data(json.utf8))
        XCTAssertEqual(item.title, "Pay rent")
        XCTAssertNil(item.snoozedUntil)
        XCTAssertNil(item.repeatRule)
        XCTAssertEqual(item.alertAt, Date(timeIntervalSinceReferenceDate: 787000000))
    }

    func testSnoozedItemRoundTripsThroughJSON() throws {
        let item = Item(kind: .reminder, title: "Call", due: makeDate(2026, 12, 15, 10, 0),
                        createdAt: now, snoozedUntil: makeDate(2026, 12, 15, 10, 30))
        let data = try JSONEncoder().encode(item)
        XCTAssertEqual(try JSONDecoder().decode(Item.self, from: data), item)
    }

    // "Cancel that" is an undo of the last change, whatever kind it was.

    func testUndoingASaveRemovesTheItem() {
        let a = Item(kind: .reminder, title: "a", due: makeDate(2026, 12, 16, 9, 0), createdAt: now)
        let b = Item(kind: .reminder, title: "b", due: makeDate(2026, 12, 16, 10, 0), createdAt: now)
        XCTAssertEqual(ItemChange.saved(b).reverted(in: [a, b]), [a])
    }

    func testUndoingAnUpdateRestoresThePreviousVersion() {
        let before = Item(kind: .reminder, title: "client call", due: makeDate(2026, 12, 18, 16, 0), createdAt: now)
        var after = before
        after.due = makeDate(2026, 12, 18, 17, 0)
        let other = Item(kind: .note, title: "x", due: nil, createdAt: now)
        XCTAssertEqual(ItemChange.updated(previous: before).reverted(in: [other, after]), [other, before])
    }

    func testUndoingARemovePutsTheItemBack() {
        let gone = Item(kind: .reminder, title: "medicine", due: makeDate(2026, 12, 16, 9, 0), createdAt: now)
        let other = Item(kind: .note, title: "x", due: nil, createdAt: now)
        XCTAssertEqual(ItemChange.removed(gone).reverted(in: [other]), [other, gone])
        // Never twice.
        XCTAssertEqual(ItemChange.removed(gone).reverted(in: [other, gone]), [other, gone])
    }

    func testIdsAreUniqueByDefault() {
        let a = Item(kind: .note, title: "a", due: nil, createdAt: now)
        let b = Item(kind: .note, title: "a", due: nil, createdAt: now)
        XCTAssertNotEqual(a.id, b.id)
    }
}
