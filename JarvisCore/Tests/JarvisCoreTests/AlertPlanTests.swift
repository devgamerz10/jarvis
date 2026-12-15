import XCTest
@testable import JarvisCore

final class AlertPlanTests: XCTestCase {
    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return cal
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        var parts = DateComponents()
        parts.year = year
        parts.month = month
        parts.day = day
        parts.hour = hour
        parts.minute = minute
        return calendar.date(from: parts)!
    }

    // Tuesday 15 December 2026, 10:20
    private var now: Date { date(2026, 12, 15, 10, 20) }

    private func item(
        _ kind: ItemKind = .reminder,
        title: String = "Pay rent",
        due: Date?,
        lead: Int = 0,
        rule: RepeatRule? = nil,
        doneAt: Date? = nil
    ) -> Item {
        Item(kind: kind, title: title, due: due, leadMinutes: lead,
             repeatRule: rule, doneAt: doneAt, createdAt: date(2026, 12, 1, 9, 0))
    }

    private func minutes(_ alerts: [PlannedAlert]) -> [Date] {
        alerts.map { $0.fireAt }
    }

    func testMeetingWithLeadGivesFourAlerts() {
        let meeting = item(.meeting, title: "rao family review", due: date(2026, 12, 15, 11, 0), lead: 10)
        let result = AlertPlan.pending(for: [meeting], now: now, calendar: calendar)
        XCTAssertEqual(minutes(result.alerts), [
            date(2026, 12, 15, 10, 50),
            date(2026, 12, 15, 10, 55),
            date(2026, 12, 15, 11, 0),
            date(2026, 12, 15, 11, 5)
        ])
        XCTAssertEqual(result.alerts.map { $0.attempt }, [0, 1, 2, 3])
        XCTAssertEqual(result.alerts[0].id, "\(meeting.id.uuidString)-0")
        XCTAssertEqual(result.alerts[3].id, "\(meeting.id.uuidString)-3")
        XCTAssertEqual(result.alerts[0].itemID, meeting.id)
        XCTAssertEqual(result.alerts[0].text, Phrases.alert(for: meeting))
        XCTAssertEqual(result.dropped, 0)
    }

    func testDoneItemGivesNothing() {
        let done = item(due: date(2026, 12, 15, 11, 0), doneAt: date(2026, 12, 15, 9, 0))
        let result = AlertPlan.pending(for: [done], now: now, calendar: calendar)
        XCTAssertTrue(result.alerts.isEmpty)
        XCTAssertEqual(result.dropped, 0)
    }

    func testNoteWithoutDueGivesNothing() {
        let note = item(.note, title: "idea", due: nil)
        let result = AlertPlan.pending(for: [note], now: now, calendar: calendar)
        XCTAssertTrue(result.alerts.isEmpty)
    }

    func testDailyReminderGivesTonightsFour() {
        let daily = item(due: date(2026, 12, 14, 21, 0), rule: .daily)
        let result = AlertPlan.pending(for: [daily], now: now, calendar: calendar)
        XCTAssertEqual(minutes(result.alerts), [
            date(2026, 12, 15, 21, 0),
            date(2026, 12, 15, 21, 5),
            date(2026, 12, 15, 21, 10),
            date(2026, 12, 15, 21, 15)
        ])
    }

    func testDailyReminderDueTonightIsUsedAsIs() {
        let daily = item(due: date(2026, 12, 15, 21, 0), rule: .daily)
        let result = AlertPlan.pending(for: [daily], now: now, calendar: calendar)
        XCTAssertEqual(result.alerts.count, 4)
        XCTAssertEqual(result.alerts[0].fireAt, date(2026, 12, 15, 21, 0))
    }

    func testStaleWeeklyReminderMovesToNextOccurrence() {
        // Tuesday 8 December 10:00 is past; the next Tuesday is 22 December.
        let weekly = item(due: date(2026, 12, 8, 10, 0), rule: .weekly(weekday: 3))
        let result = AlertPlan.pending(for: [weekly], now: now, calendar: calendar)
        XCTAssertEqual(result.alerts.first?.fireAt, date(2026, 12, 22, 10, 0))
        XCTAssertEqual(result.alerts.count, 4)
    }

    func testRepeatingMeetingKeepsLeadForNextOccurrence() {
        let meeting = item(.meeting, title: "standup", due: date(2026, 12, 14, 9, 30), lead: 10, rule: .daily)
        let result = AlertPlan.pending(for: [meeting], now: now, calendar: calendar)
        XCTAssertEqual(result.alerts.first?.fireAt, date(2026, 12, 16, 9, 20))
    }

    func testRecentlyFiredAlertStillGetsRemainingRepeats() {
        // alertAt was 2 minutes ago (10:18): repeats at 10:23, 10:28, 10:33 remain.
        let recent = item(due: date(2026, 12, 15, 10, 18))
        let result = AlertPlan.pending(for: [recent], now: now, calendar: calendar)
        XCTAssertEqual(minutes(result.alerts), [
            date(2026, 12, 15, 10, 23),
            date(2026, 12, 15, 10, 28),
            date(2026, 12, 15, 10, 33)
        ])
        XCTAssertEqual(result.alerts.map { $0.attempt }, [1, 2, 3])
        XCTAssertEqual(result.dropped, 0)
    }

    func testRecentlyFiredRepeatingItemIsNotMovedToNextOccurrence() {
        let recent = item(due: date(2026, 12, 15, 10, 18), rule: .daily)
        let result = AlertPlan.pending(for: [recent], now: now, calendar: calendar)
        XCTAssertEqual(result.alerts.map { $0.attempt }, [1, 2, 3])
        XCTAssertEqual(result.alerts.first?.fireAt, date(2026, 12, 15, 10, 23))
    }

    func testAlertExactlyNowCountsAsPast() {
        let atNow = item(due: now)
        let result = AlertPlan.pending(for: [atNow], now: now, calendar: calendar)
        XCTAssertEqual(result.alerts.map { $0.attempt }, [1, 2, 3])
        XCTAssertEqual(result.alerts.first?.fireAt, date(2026, 12, 15, 10, 25))
    }

    func testOneOffWithAllAttemptsPastGivesNothing() {
        let old = item(due: date(2026, 12, 15, 10, 5))   // last repeat at 10:20 == now
        let older = item(due: date(2026, 12, 14, 9, 0))
        let result = AlertPlan.pending(for: [old, older], now: now, calendar: calendar)
        XCTAssertTrue(result.alerts.isEmpty)
        XCTAssertEqual(result.dropped, 0)
    }

    func testTwentyItemsKeepSixtyFourWithEveryAttemptZero() {
        // 20 items, 20 minutes apart, so their alerts do not overlap in time.
        var items: [Item] = []
        for index in 0..<20 {
            let due = date(2026, 12, 15, 11, 0).addingTimeInterval(Double(index) * 20 * 60)
            items.append(item(title: "task \(index)", due: due))
        }
        let result = AlertPlan.pending(for: items, now: now, calendar: calendar)
        XCTAssertEqual(result.alerts.count, 64)
        XCTAssertEqual(result.dropped, 4)

        let keptItemIDs = Set(result.alerts.map { $0.itemID })
        XCTAssertEqual(keptItemIDs.count, 16)
        for id in keptItemIDs {
            XCTAssertTrue(result.alerts.contains { $0.itemID == id && $0.attempt == 0 })
        }
        // Sorted by fire time.
        XCTAssertEqual(minutes(result.alerts), minutes(result.alerts).sorted())
    }

    func testLimitCutsLateItemWholeNotItsRepeats() {
        let early = item(title: "early", due: date(2026, 12, 15, 11, 0))
        let late = item(title: "late", due: date(2026, 12, 15, 11, 7))
        let result = AlertPlan.pending(for: [late, early], now: now, calendar: calendar, limit: 2)
        XCTAssertEqual(result.alerts.map { $0.itemID }, [early.id, early.id])
        XCTAssertEqual(result.alerts.map { $0.attempt }, [0, 1])
        XCTAssertEqual(result.dropped, 1)
    }

    func testRepeatsOfAlreadyFiredAlertStayWhenFutureItemIsCut() {
        let fired = item(title: "fired", due: date(2026, 12, 15, 10, 18))
        let future = item(title: "future", due: date(2026, 12, 15, 11, 0))
        let result = AlertPlan.pending(for: [future, fired], now: now, calendar: calendar, limit: 3)
        XCTAssertEqual(result.alerts.count, 3)
        XCTAssertTrue(result.alerts.allSatisfy { $0.itemID == fired.id })
        XCTAssertEqual(result.alerts.map { $0.attempt }, [1, 2, 3])
        XCTAssertEqual(result.dropped, 1)
    }

    func testZeroLimitDropsEveryFutureItem() {
        let one = item(due: date(2026, 12, 15, 11, 0))
        let result = AlertPlan.pending(for: [one], now: now, calendar: calendar, limit: 0)
        XCTAssertTrue(result.alerts.isEmpty)
        XCTAssertEqual(result.dropped, 1)
    }

    func testConstants() {
        XCTAssertEqual(AlertPlan.repeatMinutes, 5)
        XCTAssertEqual(AlertPlan.repeats, 3)
    }
}
