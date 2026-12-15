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

    // Changed: a repeating item now also plans its later occurrences, so only the
    // first four alerts are tonight's.
    func testDailyReminderGivesTonightsFour() {
        let daily = item(due: date(2026, 12, 14, 21, 0), rule: .daily)
        let result = AlertPlan.pending(for: [daily], now: now, calendar: calendar)
        XCTAssertEqual(Array(minutes(result.alerts).prefix(4)), [
            date(2026, 12, 15, 21, 0),
            date(2026, 12, 15, 21, 5),
            date(2026, 12, 15, 21, 10),
            date(2026, 12, 15, 21, 15)
        ])
    }

    // Changed: four alerts tonight, then one for each of the next 7 nights.
    func testDailyReminderDueTonightIsUsedAsIs() {
        let daily = item(due: date(2026, 12, 15, 21, 0), rule: .daily)
        let result = AlertPlan.pending(for: [daily], now: now, calendar: calendar)
        XCTAssertEqual(result.alerts.count, 4 + AlertPlan.occurrencesAhead)
        XCTAssertEqual(result.alerts[0].fireAt, date(2026, 12, 15, 21, 0))
    }

    // Changed: the count includes the later occurrences.
    func testStaleWeeklyReminderMovesToNextOccurrence() {
        // Tuesday 8 December 10:00 is past; the next Tuesday is 22 December.
        let weekly = item(due: date(2026, 12, 8, 10, 0), rule: .weekly(weekday: 3))
        let result = AlertPlan.pending(for: [weekly], now: now, calendar: calendar)
        XCTAssertEqual(result.alerts.first?.fireAt, date(2026, 12, 22, 10, 0))
        XCTAssertEqual(result.alerts.filter { $0.occurrence == 0 }.count, 4)
        XCTAssertEqual(result.alerts.count, 4 + AlertPlan.occurrencesAhead)
    }

    func testRepeatingItemPlansSevenLaterOccurrencesWithoutRepeats() {
        let daily = item(due: date(2026, 12, 15, 21, 0), rule: .daily)
        let result = AlertPlan.pending(for: [daily], now: now, calendar: calendar)
        let later = result.alerts.filter { $0.occurrence > 0 }
        XCTAssertEqual(minutes(later), (16...22).map { date(2026, 12, $0, 21, 0) })
        XCTAssertTrue(later.allSatisfy { $0.attempt == 0 })
        XCTAssertEqual(Set(result.alerts.map { $0.id }).count, result.alerts.count)
        XCTAssertEqual(minutes(result.alerts), minutes(result.alerts).sorted())
    }

    func testWeekdayReminderSkipsTheWeekendInLaterOccurrences() {
        let meeting = item(.meeting, title: "standup", due: date(2026, 12, 16, 9, 30), lead: 10, rule: .weekdays)
        let result = AlertPlan.pending(for: [meeting], now: now, calendar: calendar)
        let later = minutes(result.alerts.filter { $0.occurrence > 0 })
        XCTAssertEqual(later, [17, 18, 21, 22, 23, 24, 25].map { date(2026, 12, $0, 9, 20) })
    }

    func testLaterOccurrencesStayWithinTheLimitNearestFirst() {
        var items: [Item] = []
        for index in 0..<10 {
            let due = date(2026, 12, 15, 21, 0).addingTimeInterval(Double(index) * 60)
            items.append(item(title: "daily \(index)", due: due, rule: .daily))
        }
        let result = AlertPlan.pending(for: items, now: now, calendar: calendar)
        XCTAssertEqual(result.alerts.count, 64)
        XCTAssertEqual(result.dropped, 0)
        XCTAssertEqual(minutes(result.alerts), minutes(result.alerts).sorted())
        // Tonight's 40 come first, then the nearest later occurrences.
        XCTAssertEqual(result.alerts.filter { $0.occurrence == 0 }.count, 40)
        XCTAssertTrue(result.alerts.filter { $0.occurrence > 0 }.allSatisfy { $0.fireAt < date(2026, 12, 19, 0, 0) })
    }

    func testDoneRepeatingItemPlansNoRepeatsOfTheDoneOccurrence() {
        // Its alert fired at 10:18; repeats at 10:23, 10:28, 10:33 were pending.
        var daily = item(due: date(2026, 12, 15, 10, 18), rule: .daily)
        daily.doneAt = now
        let rolled = Recurrence.rollForward(daily, now: now, calendar: calendar)
        let result = AlertPlan.pending(for: [rolled], now: now, calendar: calendar)
        XCTAssertFalse(result.alerts.contains { $0.fireAt < date(2026, 12, 16, 0, 0) })
        XCTAssertEqual(result.alerts.first?.fireAt, date(2026, 12, 16, 10, 18))
        XCTAssertEqual(result.alerts.first?.attempt, 0)
    }

    func testSnoozedAlertFiresAtTheSnoozeTimeAndKeepsDue() {
        var call = item(due: date(2026, 12, 15, 10, 0))
        call.snoozedUntil = date(2026, 12, 15, 10, 30)
        let result = AlertPlan.pending(for: [call], now: now, calendar: calendar)
        XCTAssertEqual(minutes(result.alerts), [
            date(2026, 12, 15, 10, 30),
            date(2026, 12, 15, 10, 35),
            date(2026, 12, 15, 10, 40),
            date(2026, 12, 15, 10, 45)
        ])
        XCTAssertEqual(call.due, date(2026, 12, 15, 10, 0))
    }

    func testSnoozeAppliesToTheCurrentOccurrenceOnly() {
        var daily = item(due: date(2026, 12, 15, 10, 0), rule: .daily)
        daily.snoozedUntil = date(2026, 12, 15, 10, 30)
        let result = AlertPlan.pending(for: [daily], now: now, calendar: calendar)
        XCTAssertEqual(result.alerts.first?.fireAt, date(2026, 12, 15, 10, 30))
        let later = result.alerts.filter { $0.occurrence > 0 }
        XCTAssertEqual(later.first?.fireAt, date(2026, 12, 16, 10, 0))
    }

    func testDroppedItemIDsNameTheItemsCut() {
        let early = item(title: "early", due: date(2026, 12, 15, 11, 0))
        let late = item(title: "late", due: date(2026, 12, 15, 11, 7))
        let result = AlertPlan.plan(for: [late, early], now: now, calendar: calendar, limit: 2)
        XCTAssertEqual(result.droppedItemIDs, [late.id])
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

    // Changed: the later occurrences follow the remaining repeats.
    func testRecentlyFiredRepeatingItemIsNotMovedToNextOccurrence() {
        let recent = item(due: date(2026, 12, 15, 10, 18), rule: .daily)
        let result = AlertPlan.pending(for: [recent], now: now, calendar: calendar)
        XCTAssertEqual(result.alerts.filter { $0.occurrence == 0 }.map { $0.attempt }, [1, 2, 3])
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
