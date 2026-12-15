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

private let now = date(15, 10, 20)   // Tuesday 15 December 2026

private func plan(
    _ heard: Heard,
    items: [Item] = [],
    lastSavedID: UUID? = nil,
    isFollowUp: Bool = false
) -> Outcome {
    Planner.plan(heard, items: items, lastSavedID: lastSavedID,
                 isFollowUp: isFollowUp, now: now, calendar: calendar)
}

private func existing(_ title: String, due: Date) -> Item {
    Item(kind: .reminder, title: title, due: due, createdAt: now)
}

final class PlannerTests: XCTestCase {
    func testReminderWithDayAndTimeSaves() {
        let heard = Heard(text: "remind me to call the client at 4 pm on Friday",
                          kind: .reminder, title: "call the client", detected: date(18, 16))
        guard case .save(let item) = plan(heard) else { return XCTFail("expected save") }
        XCTAssertEqual(item.kind, .reminder)
        XCTAssertEqual(item.title, "call the client")
        XCTAssertEqual(item.due, date(18, 16))
        XCTAssertEqual(item.leadMinutes, 0)
        XCTAssertNil(item.repeatRule)
        XCTAssertNil(item.doneAt)
    }

    func testEmptyTitleFallsBackToTranscript() {
        let heard = Heard(text: "call mum at 4 pm", kind: .reminder, title: "  ", detected: date(15, 16))
        guard case .save(let item) = plan(heard) else { return XCTFail("expected save") }
        XCTAssertEqual(item.title, "call mum at 4 pm")
    }

    func testMissingAmPmAsksThenSavesThenRefuses() {
        let first = Heard(text: "remind me to call at 4", kind: .reminder,
                          title: "call", detected: date(15, 16))
        XCTAssertEqual(plan(first), .askBack(question: "4 am or 4 pm?"))

        let merged = Planner.merged(original: first.text, answer: "4 pm")
        let second = Heard(text: merged, kind: .reminder, title: "call", detected: date(15, 16))
        guard case .save(let item) = plan(second, isFollowUp: true) else { return XCTFail("expected save") }
        XCTAssertEqual(item.due, date(15, 16))

        let later = Heard(text: Planner.merged(original: first.text, answer: "later"),
                          kind: .reminder, title: "call", detected: nil)
        XCTAssertEqual(plan(later, isFollowUp: true),
                       .refuse(sentence: "I still don't have a time, so I saved nothing."))
    }

    func testMinutesInAmPmQuestion() {
        let heard = Heard(text: "remind me to call at 4:30", kind: .reminder,
                          title: "call", detected: date(15, 16, 30))
        XCTAssertEqual(plan(heard), .askBack(question: "4:30 am or 4:30 pm?"))
    }

    func testMissingTimeQuestions() {
        let friday = Heard(text: "remind me to call the client on Friday", kind: .reminder,
                           title: "call the client", detected: date(18, 9))
        XCTAssertEqual(plan(friday), .askBack(question: "What time on Friday?"))

        let tomorrow = Heard(text: "remind me to call tomorrow", kind: .reminder,
                             title: "call", detected: date(16, 9))
        XCTAssertEqual(plan(tomorrow), .askBack(question: "What time tomorrow?"))

        let nothing = Heard(text: "remind me to call the client", kind: .reminder,
                            title: "call the client", detected: nil)
        XCTAssertEqual(plan(nothing), .askBack(question: "When should I remind you?"))
    }

    // Review Focus 2: a time that has already passed is never saved.
    func testPastTimeAsksBackAndNeverSaves() {
        let yesterday = Heard(text: "remind me yesterday at 5 pm", kind: .reminder,
                              title: "x", detected: date(14, 17))
        XCTAssertEqual(plan(yesterday),
                       .askBack(question: "That time has passed. When should it be?"))

        let todayAt9 = Heard(text: "remind me to call today at 9 am", kind: .reminder,
                             title: "call", detected: date(15, 9))
        XCTAssertEqual(plan(todayAt9),
                       .askBack(question: "That time has passed. When should it be?"))
        XCTAssertEqual(plan(todayAt9, isFollowUp: true),
                       .refuse(sentence: Phrases.stillNoTime))
    }

    func testUnnamedPastTimeMovesToTomorrow() {
        let heard = Heard(text: "remind me to call at 9 am", kind: .reminder,
                          title: "call", detected: date(15, 9))
        guard case .save(let item) = plan(heard) else { return XCTFail("expected save") }
        XCTAssertEqual(item.due, date(16, 9))
    }

    func testMeetingLeadMinutes() {
        let standard = Heard(text: "meeting with the client at 4 pm on Friday", kind: .meeting,
                             title: "client call", detected: date(18, 16))
        guard case .save(let a) = plan(standard) else { return XCTFail("expected save") }
        XCTAssertEqual(a.kind, .meeting)
        XCTAssertEqual(a.leadMinutes, 10)

        let custom = Heard(text: "meeting at 4 pm on Friday alert me 30 minutes before", kind: .meeting,
                           title: "client call", leadMinutes: 30, detected: date(18, 16))
        guard case .save(let b) = plan(custom) else { return XCTFail("expected save") }
        XCTAssertEqual(b.leadMinutes, 30)
    }

    func testRepeatRuleIsSaved() {
        let heard = Heard(text: "remind me every Monday at 10 am team sync", kind: .reminder,
                          title: "team sync", detected: date(21, 10))
        guard case .save(let item) = plan(heard) else { return XCTFail("expected save") }
        XCTAssertEqual(item.repeatRule, .weekly(weekday: 2))
    }

    func testUnsupportedRepeatRefuses() {
        let heard = Heard(text: "remind me every Monday and Wednesday at 10 am", kind: .reminder,
                          title: "x", detected: date(21, 10))
        XCTAssertEqual(plan(heard), .refuse(sentence: Phrases.unsupportedRepeat))
    }

    func testNoteSavesWithoutDue() {
        let heard = Heard(text: "note that the gate code is 4412", kind: .note,
                          title: "gate code is 4412", detected: nil)
        guard case .save(let item) = plan(heard) else { return XCTFail("expected save") }
        XCTAssertEqual(item.kind, .note)
        XCTAssertNil(item.due)
    }

    func testQuestionAnswersWithNoItemsYet() {
        let heard = Heard(text: "what do I have tomorrow", kind: .question, title: "")
        XCTAssertEqual(plan(heard), .answer(items: []))
    }

    // Review Focus 3: nothing was said.
    func testEmptyTranscriptIsNotCaughtWhateverTheKind() {
        let kinds: [HeardKind] = [.reminder, .meeting, .note, .question, .change,
                                  .delete, .markDone, .cancelLast, .unknown]
        for text in ["", "   ", "\n"] {
            for kind in kinds {
                let heard = Heard(text: text, kind: kind, title: "x", detected: date(18, 16))
                XCTAssertEqual(plan(heard), .refuse(sentence: Phrases.notCaught))
            }
        }
    }

    func testUnknownKindIsNotCaught() {
        let heard = Heard(text: "blah blah", kind: .unknown, title: "")
        XCTAssertEqual(plan(heard), .refuse(sentence: Phrases.notCaught))
    }

    // "Cancel that" is an undo of the store's last change (save, update or delete), so the
    // planner no longer picks an item to remove; the store reverts its last change.
    func testCancelThatIsAnUndoOfTheLastChange() {
        let item = existing("client call", due: date(18, 16))
        let other = existing("pay rent", due: date(19, 9))
        let heard = Heard(text: "cancel that", kind: .cancelLast, title: "")
        XCTAssertEqual(plan(heard, items: [other, item], lastSavedID: item.id), .cancelLast)
        XCTAssertEqual(plan(heard, items: [other, item], lastSavedID: nil), .cancelLast)
        XCTAssertEqual(Phrases.confirmation(for: .cancelLast, now: now, calendar: calendar), "Cancelled.")
    }

    // A change that names no day keeps the item's own day.
    func testChangeWithTimeOnlyKeepsTheItemsDay() {
        let call = existing("client call", due: date(18, 16))   // Friday
        let heard = Heard(text: "move the client call to 5 pm", kind: .change,
                          title: "client call", detected: date(15, 17))   // the detector reads today
        guard case .update(let item) = plan(heard, items: [call]) else { return XCTFail("expected update") }
        XCTAssertEqual(item.due, date(18, 17))
    }

    // A change that names a day but no time keeps the item's own time.
    func testChangeWithDayOnlyKeepsTheItemsTime() {
        let call = existing("client call", due: date(15, 16))
        let heard = Heard(text: "move the client call to Friday", kind: .change,
                          title: "client call", detected: date(18, 12))
        guard case .update(let item) = plan(heard, items: [call]) else { return XCTFail("expected update") }
        XCTAssertEqual(item.due, date(18, 16))
    }

    func testChangeOfAnOverdueItemToAPastHourUsesTheNextDay() {
        let call = existing("client call", due: date(14, 16))   // yesterday
        let heard = Heard(text: "move the client call to 9 am", kind: .change,
                          title: "client call", detected: date(15, 9))
        guard case .update(let item) = plan(heard, items: [call]) else { return XCTFail("expected update") }
        XCTAssertEqual(item.due, date(16, 9))
    }

    func testChangeClearsASnooze() {
        var call = existing("client call", due: date(15, 16))
        call.snoozedUntil = date(15, 10, 30)
        let heard = Heard(text: "move the client call to 5 pm", kind: .change,
                          title: "client call", detected: date(15, 17))
        guard case .update(let item) = plan(heard, items: [call]) else { return XCTFail("expected update") }
        XCTAssertNil(item.snoozedUntil)
    }

    // A new repeating item starts on a day its rule allows.
    func testEveryWeekdaySaidOnSaturdayStartsOnMonday() {
        let saturday = date(19, 10)
        let heard = Heard(text: "remind me every weekday at 9 pm to log my hours", kind: .reminder,
                          title: "log my hours", detected: date(19, 21))
        let outcome = Planner.plan(heard, items: [], lastSavedID: nil, isFollowUp: false,
                                   now: saturday, calendar: calendar)
        guard case .save(let item) = outcome else { return XCTFail("expected save") }
        XCTAssertEqual(item.repeatRule, .weekdays)
        XCTAssertEqual(item.due, date(21, 21))
    }

    func testDailyReportIsNotARepeat() {
        let heard = Heard(text: "remind me to send the daily report at 5 pm", kind: .reminder,
                          title: "send the daily report", detected: date(15, 17))
        guard case .save(let item) = plan(heard) else { return XCTFail("expected save") }
        XCTAssertNil(item.repeatRule)
    }

    // Ask-back replies that carry a time win over the original's time.
    func testPassedTimeThenElevenAmSavesTodayAtEleven() {
        let first = Heard(text: "remind me to call today at 9 am", kind: .reminder,
                          title: "call", detected: date(15, 9))
        XCTAssertEqual(plan(first), .askBack(question: "That time has passed. When should it be?"))

        let merged = TimeCheck.mergeReply(original: first.text, reply: "11 am")
        XCTAssertEqual(merged, "remind me to call today at 11 am")
        let second = Heard(text: merged, kind: .reminder, title: "call", detected: date(15, 11))
        guard case .save(let item) = plan(second, isFollowUp: true) else { return XCTFail("expected save") }
        XCTAssertEqual(item.due, date(15, 11))
    }

    func testFourOnFridayThenPmSavesFridayFourPm() {
        let first = Heard(text: "remind me to call at 4 on Friday", kind: .reminder,
                          title: "call", detected: date(18, 4))
        XCTAssertEqual(plan(first), .askBack(question: "4 am or 4 pm?"))

        let merged = TimeCheck.mergeReply(original: first.text, reply: "PM")
        XCTAssertEqual(merged, "remind me to call at 4 pm on Friday")
        let second = Heard(text: merged, kind: .reminder, title: "call", detected: date(18, 16))
        guard case .save(let item) = plan(second, isFollowUp: true) else { return XCTFail("expected save") }
        XCTAssertEqual(item.due, date(18, 16))
    }

    func testChangeWithOneMatchMovesToNewTime() {
        let call = existing("call the client", due: date(15, 16))
        let lunch = existing("client lunch", due: date(21, 13))
        let heard = Heard(text: "move the client call to 5 pm", kind: .change,
                          title: "client call", detected: date(15, 17))
        guard case .update(let item) = plan(heard, items: [call, lunch]) else {
            return XCTFail("expected update")
        }
        XCTAssertEqual(item.id, call.id)
        XCTAssertEqual(item.due, date(15, 17))
    }

    func testChangeWithTwoMatchesChooses() {
        let a = existing("client call", due: date(15, 16))
        let b = existing("client call follow-up", due: date(17, 11))
        let heard = Heard(text: "move the client call to 5 pm", kind: .change,
                          title: "client call", detected: date(15, 17))
        // "client call" shares two words with a and two with b, so both tie.
        XCTAssertEqual(plan(heard, items: [a, b]), .choose([a, b]))
    }

    func testChangeWithNoMatchRefuses() {
        let heard = Heard(text: "move the dentist to 5 pm", kind: .change,
                          title: "dentist", detected: date(15, 17))
        XCTAssertEqual(plan(heard, items: [existing("client call", due: date(15, 16))]),
                       .refuse(sentence: Phrases.notFound))
    }

    func testChangeWithoutAmPmAsksBack() {
        let call = existing("client call", due: date(15, 16))
        let heard = Heard(text: "move the client call to at 5", kind: .change,
                          title: "client call", detected: date(15, 17))
        XCTAssertEqual(plan(heard, items: [call]), .askBack(question: "5 am or 5 pm?"))
    }

    func testChangeIgnoresDoneItems() {
        var done = existing("client call", due: date(15, 16))
        done.doneAt = date(14, 9)
        let heard = Heard(text: "move the client call to 5 pm", kind: .change,
                          title: "client call", detected: date(15, 17))
        XCTAssertEqual(plan(heard, items: [done]), .refuse(sentence: Phrases.notFound))
    }

    func testDelete() {
        let call = existing("client call", due: date(18, 16))
        let rent = existing("pay rent", due: date(19, 9))
        let heard = Heard(text: "delete the client call", kind: .delete, title: "client call")
        XCTAssertEqual(plan(heard, items: [call, rent]), .remove(call))
    }

    func testMarkDoneSetsDoneAt() {
        let call = existing("client call", due: date(15, 9))
        let heard = Heard(text: "mark the client call done", kind: .markDone, title: "client call")
        guard case .update(let item) = plan(heard, items: [call]) else { return XCTFail("expected update") }
        XCTAssertEqual(item.id, call.id)
        XCTAssertEqual(item.doneAt, now)
    }

    func testMergedJoinsOriginalAndAnswer() {
        XCTAssertEqual(Planner.merged(original: "remind me at 4", answer: " 4 pm "),
                       "remind me at 4 4 pm")
        XCTAssertEqual(Planner.merged(original: "", answer: "4 pm"), "4 pm")
    }
}
