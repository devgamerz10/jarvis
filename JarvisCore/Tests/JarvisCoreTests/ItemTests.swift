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

    func testIdsAreUniqueByDefault() {
        let a = Item(kind: .note, title: "a", due: nil, createdAt: now)
        let b = Item(kind: .note, title: "a", due: nil, createdAt: now)
        XCTAssertNotEqual(a.id, b.id)
    }
}
