import XCTest
@testable import JarvisCore

final class ExhibitionTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return calendar
    }()

    /// December 2026: the 20th is a Sunday, the 21st a Monday.
    private func date(_ day: Int, _ hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    private func entry(_ name: String, day: Int? = nil, scanned: Int = 9, reminder: UUID? = nil) -> ExhibitionEntry {
        ExhibitionEntry(
            cardID: UUID(), note: "", followUp: day.map { date($0) }, scannedAt: date(20, scanned),
            name: name, reminderID: reminder)
    }

    func testDefaultName() {
        XCTAssertEqual(ExhibitionRules.defaultName(now: date(20, 15), calendar: calendar), "Exhibition, 20 Dec")
        XCTAssertEqual(ExhibitionRules.name("  ", now: date(20), calendar: calendar), "Exhibition, 20 Dec")
        XCTAssertEqual(ExhibitionRules.name(" Plastindia ", now: date(20), calendar: calendar), "Plastindia")
    }

    func testChoices() {
        let now = date(20, 15)  // a Sunday
        XCTAssertNil(ExhibitionRules.day(for: .none, now: now, calendar: calendar))
        XCTAssertEqual(ExhibitionRules.day(for: .tomorrow, now: now, calendar: calendar), date(21))
        XCTAssertEqual(ExhibitionRules.day(for: .monday, now: now, calendar: calendar), date(21))
        // On a Monday, "Monday" means the next one.
        XCTAssertEqual(ExhibitionRules.day(for: .monday, now: date(21, 9), calendar: calendar), date(28))
        XCTAssertEqual(ExhibitionRules.day(for: .day(date(24, 17)), now: now, calendar: calendar), date(24))
    }

    func testNearestFollowUpFirstUndatedLast() {
        let list = ExhibitionRules.ordered([
            entry("None", scanned: 9), entry("Late", day: 28), entry("Soon", day: 21), entry("None2", scanned: 8),
        ])
        XCTAssertEqual(list.map { $0.name }, ["Soon", "Late", "None2", "None"])
    }

    func testSameDayKeepsScanOrder() {
        let list = ExhibitionRules.ordered([entry("B", day: 21, scanned: 11), entry("A", day: 21, scanned: 10)])
        XCTAssertEqual(list.map { $0.name }, ["A", "B"])
    }

    func testReminderIsTenAMAndNeverInThePast() {
        XCTAssertEqual(ExhibitionRules.reminderTime(for: date(21), now: date(20, 15), calendar: calendar), date(21, 10))
        XCTAssertNil(ExhibitionRules.reminderTime(for: date(20), now: date(20, 15), calendar: calendar))
        XCTAssertEqual(ExhibitionRules.reminderTime(for: date(20), now: date(20, 8), calendar: calendar), date(20, 10))
    }

    func testPendingSkipsRemindedUndatedAndPast() {
        let entries = [
            entry("Soon", day: 21), entry("Done", day: 22, reminder: UUID()), entry("Past", day: 19), entry("Open"),
        ]
        let pending = ExhibitionRules.pendingReminders(entries, now: date(20, 15), calendar: calendar)
        XCTAssertEqual(pending.count, 1)
        XCTAssertEqual(pending.first?.due, date(21, 10))
        XCTAssertEqual(ExhibitionRules.skippedCount(entries, now: date(20, 15), calendar: calendar), 1)
    }

    func testReminderTitle() {
        let e = ExhibitionEntry(
            cardID: UUID(), note: "wants 500 pieces", scannedAt: date(20), name: "Mehta", company: "Acme")
        XCTAssertEqual(ExhibitionRules.reminderTitle(for: e), "Follow up Mehta, Acme: wants 500 pieces")
        let bare = ExhibitionEntry(cardID: UUID(), scannedAt: date(20))
        XCTAssertEqual(ExhibitionRules.reminderTitle(for: bare), "Follow up Card")
    }

    func testShareText() {
        var show = Exhibition(name: "Plastindia", startedAt: date(20))
        show.entries = [
            ExhibitionEntry(
                cardID: UUID(), note: "call Monday", followUp: date(21), scannedAt: date(20, 9),
                name: "Mehta", company: "Acme", phone: "98250 11111"),
            ExhibitionEntry(cardID: UUID(), scannedAt: date(20, 8), company: "Shah Traders"),
        ]
        XCTAssertEqual(
            ExhibitionRules.shareText(show, calendar: calendar),
            """
            Plastindia
            2 people met

            1. Mehta, Acme
               call Monday
               Follow up: Mon 21 Dec
               Phone: 98250 11111

            2. Shah Traders
            """)
    }

    func testOldFileWithoutNewFieldsStillLoads() throws {
        let json = """
            {"name":"Old","startedAt":0,"entries":[{"cardID":"6F9619FF-8B86-D011-B42D-00C04FC964FF"}]}
            """
        let show = try JSONDecoder().decode(Exhibition.self, from: Data(json.utf8))
        XCTAssertEqual(show.name, "Old")
        XCTAssertNil(show.endedAt)
        XCTAssertEqual(show.entries.count, 1)
        XCTAssertEqual(show.entries.first?.note, "")
        XCTAssertNil(show.entries.first?.reminderID)
    }

    func testRoundTrip() throws {
        let show = Exhibition(name: "X", startedAt: Date(timeIntervalSince1970: 100), entries: [entry("A", day: 21)])
        let data = try JSONEncoder().encode(show)
        XCTAssertEqual(try JSONDecoder().decode(Exhibition.self, from: data), show)
    }
}
