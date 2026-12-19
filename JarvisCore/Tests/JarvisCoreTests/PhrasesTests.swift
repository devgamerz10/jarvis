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

private func reminder(_ title: String, due: Date, rule: RepeatRule? = nil) -> Item {
    Item(kind: .reminder, title: title, due: due, repeatRule: rule, createdAt: now)
}

private func say(_ outcome: Outcome) -> String {
    Phrases.confirmation(for: outcome, now: now, calendar: calendar)
}

final class PhrasesTests: XCTestCase {
    func testSpokenBriefGreetsAndSpeaksInShortSentences() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        let morning = calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 8))!
        let items = [
            Item(kind: .reminder, title: "call the client", due: morning.addingTimeInterval(8 * 3600), createdAt: morning),
            Item(kind: .meeting, title: "Rao review", due: morning.addingTimeInterval(2 * 3600), createdAt: morning),
            Item(kind: .reminder, title: "old thing", due: morning.addingTimeInterval(-3600), createdAt: morning),
        ]
        let brief = Phrases.spokenBrief(items, now: morning, calendar: calendar)
        XCTAssertTrue(brief.hasPrefix("Good morning. Here is your day. You have one meeting. It is Rao review, at "))
        XCTAssertTrue(brief.contains("And one reminder. First, call the client, at "))
        XCTAssertTrue(brief.hasSuffix("One thing is overdue."))
        let evening = calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 19))!
        XCTAssertEqual(Phrases.spokenBrief([], now: evening, calendar: calendar), "Good evening. Your day is clear. Nothing is due.")
    }

    func testLockScreenBriefListsTheDayAndCountsOverdue() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        let morning = calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 8))!
        let items = [
            Item(kind: .reminder, title: "call the client", due: morning.addingTimeInterval(8 * 3600), createdAt: morning),
            Item(kind: .meeting, title: "Rao review", due: morning.addingTimeInterval(2 * 3600), createdAt: morning),
            Item(kind: .reminder, title: "old thing", due: morning.addingTimeInterval(-3600), createdAt: morning),
            Item(kind: .reminder, title: "tomorrow", due: morning.addingTimeInterval(30 * 3600), createdAt: morning),
        ]
        let brief = Phrases.lockScreenBrief(items, now: morning, calendar: calendar) ?? ""
        XCTAssertTrue(brief.contains("Rao review"))
        XCTAssertTrue(brief.contains("Call the client"))
        XCTAssertTrue(brief.hasSuffix("1 overdue."))
        XCTAssertFalse(brief.contains("Tomorrow"))
        XCTAssertLessThan(brief.range(of: "Rao review")!.lowerBound, brief.range(of: "Call the client")!.lowerBound)
        XCTAssertNil(Phrases.lockScreenBrief([], now: morning, calendar: calendar))
    }

    func testSavedReminder() {
        XCTAssertEqual(say(.save(reminder("client call", due: date(18, 16)))),
                       "Reminder set, Friday 4 pm, client call.")
    }

    func testMinutesAreSpokenWhenNotZero() {
        XCTAssertEqual(say(.save(reminder("client call", due: date(18, 16, 30)))),
                       "Reminder set, Friday 4:30 pm, client call.")
        XCTAssertEqual(say(.save(reminder("client call", due: date(18, 16, 5)))),
                       "Reminder set, Friday 4:05 pm, client call.")
    }

    func testTodayTomorrowAndFarDates() {
        XCTAssertEqual(say(.save(reminder("pay rent", due: date(15, 17)))),
                       "Reminder set, today 5 pm, pay rent.")
        XCTAssertEqual(say(.save(reminder("pay rent", due: date(16, 9)))),
                       "Reminder set, tomorrow 9 am, pay rent.")
        XCTAssertEqual(say(.save(reminder("pay rent", due: date(21, 9)))),
                       "Reminder set, Monday 9 am, pay rent.")
        XCTAssertEqual(say(.save(reminder("pay rent", due: date(22, 9)))),
                       "Reminder set, 22 December 9 am, pay rent.")
    }

    // Review Focus 1: the spoken time always carries the day and am/pm in full.
    func testAmPmAndDayAlwaysSpoken() {
        let four = say(.save(reminder("x", due: date(18, 4))))
        XCTAssertTrue(four.contains("Friday"))
        XCTAssertTrue(four.contains("4 am"))

        let noon = say(.save(reminder("x", due: date(18, 12))))
        XCTAssertTrue(noon.contains("Friday"))
        XCTAssertTrue(noon.contains("12 pm"))

        let midnight = say(.save(reminder("x", due: date(18, 0))))
        XCTAssertTrue(midnight.contains("Friday"))
        XCTAssertTrue(midnight.contains("12 am"))

        let todayAm = say(.save(reminder("x", due: date(15, 4))))
        XCTAssertTrue(todayAm.contains("today"))
        XCTAssertTrue(todayAm.contains("4 am"))

        let tomorrowPm = say(.save(reminder("x", due: date(16, 16))))
        XCTAssertTrue(tomorrowPm.contains("tomorrow"))
        XCTAssertTrue(tomorrowPm.contains("4 pm"))
    }

    func testSavedMeeting() {
        let meeting = Item(kind: .meeting, title: "client call", due: date(18, 16),
                           leadMinutes: 10, createdAt: now)
        XCTAssertEqual(say(.save(meeting)),
                       "Meeting set, Friday 4 pm, client call. I will alert you 10 minutes before.")
    }

    func testSavedRepeating() {
        let weekly = reminder("team sync", due: date(21, 10), rule: .weekly(weekday: 2))
        XCTAssertEqual(say(.save(weekly)), "Reminder set, every Monday 10 am, team sync.")
        XCTAssertEqual(say(.save(reminder("pills", due: date(16, 9), rule: .daily))),
                       "Reminder set, every day 9 am, pills.")
        XCTAssertEqual(say(.save(reminder("pills", due: date(16, 9), rule: .weekdays))),
                       "Reminder set, every weekday 9 am, pills.")
        XCTAssertEqual(say(.save(reminder("rent", due: date(16, 9), rule: .monthly(day: 5)))),
                       "Reminder set, every month on the 5th 9 am, rent.")
    }

    func testSavedNote() {
        let note = Item(kind: .note, title: "gate code 4412", due: nil, createdAt: now)
        XCTAssertEqual(say(.save(note)), "Noted.")
    }

    func testUpdateRemoveDone() {
        XCTAssertEqual(say(.update(reminder("client call", due: date(18, 17)))),
                       "Moved client call to Friday 5 pm.")
        XCTAssertEqual(say(.remove(reminder("client call", due: date(18, 17)))),
                       "Deleted client call.")
        var done = reminder("client call", due: date(18, 17))
        done.doneAt = now
        XCTAssertEqual(say(.update(done)), "Marked client call done.")
    }

    func testChoose() {
        let a = reminder("client call", due: date(18, 16))
        let b = reminder("client lunch", due: date(21, 13))
        XCTAssertEqual(say(.choose([a, b])),
                       "I found 2: client call Friday 4 pm, and client lunch Monday 1 pm. Which one?")
    }

    func testPassThroughSentences() {
        XCTAssertEqual(say(.askBack(question: "4 am or 4 pm?")), "4 am or 4 pm?")
        XCTAssertEqual(say(.refuse(sentence: Phrases.notFound)), "I couldn't find that.")
        XCTAssertEqual(Phrases.notCaught, "I didn't catch that.")
        XCTAssertEqual(Phrases.stillNoTime, "I still don't have a time, so I saved nothing.")
        XCTAssertEqual(Phrases.unsupportedRepeat,
                       "I can repeat every day, every weekday, every week or every month.")
    }

    func testCancelSentences() {
        XCTAssertEqual(Phrases.cancelled, "Cancelled.")
        XCTAssertEqual(Phrases.nothingToCancel, "Nothing to cancel.")
        XCTAssertEqual(say(.cancelLast), "Cancelled.")
    }

    func testSavedWithoutAlertSaysSixtyFour() {
        XCTAssertEqual(Phrases.savedWithoutAlert,
                       "I can only hold 64 alerts at once, so this one is saved without an alert.")
    }

    func testAlertWording() {
        let now0 = Item(kind: .meeting, title: "client call", due: date(18, 16),
                        leadMinutes: 0, createdAt: now)
        XCTAssertEqual(Phrases.alert(for: now0), "Client call now")
        let early = Item(kind: .meeting, title: "Rao family review", due: date(18, 16),
                         leadMinutes: 10, createdAt: now)
        XCTAssertEqual(Phrases.alert(for: early), "Rao family review in 10 minutes")
    }
}
