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

private func english(_ text: String) -> String {
    Gujarati.toEnglishCommand(text, now: now, calendar: calendar) ?? ""
}

private func said(_ outcome: Outcome, askedDay: Date? = nil) -> String? {
    Gujarati.confirmation(for: outcome, now: now, calendar: calendar, askedDay: askedDay)
}

private func reminder(_ title: String, _ due: Date?, repeats: RepeatRule? = nil, doneAt: Date? = nil) -> Item {
    Item(kind: .reminder, title: title, due: due, repeatRule: repeats, doneAt: doneAt, createdAt: now)
}

private func meeting(_ title: String, _ due: Date?, lead: Int = 10, repeats: RepeatRule? = nil) -> Item {
    Item(kind: .meeting, title: title, due: due, leadMinutes: lead, repeatRule: repeats, createdAt: now)
}

/// The English that comes out of a Gujarati sentence is read by the parsers the app
/// already has; these tests put the two together.
final class GujaratiParserTests: XCTestCase {
    private func entry(_ spoken: String) -> MoneyDraft? {
        guard case .entry(let draft)? = MoneyCommand.parse(english(spoken)) else { return nil }
        return draft
    }

    func testMoneySpentIsReadByTheMoneyParser() {
        let spent: [(String, Int)] = [
            ("પાંચસો રૂપિયા ચા નાસ્તામાં ખર્ચ્યા", 500),
            ("પેટ્રોલના બે હજાર", 2_000),
            ("દોઢ લાખ રૂપિયા રાવને આપ્યા", 150_000),
            ("ફાઇવ હન્ડ્રેડ રૂપિયા લંચમાં ખર્ચ્યા", 500),
            ("પંચોતેર હજાર રાવને ચૂકવ્યા", 75_000),
            ("ફિફ્ટીન હન્ડ્રેડ રૂપિયા ડીઝલમાં નાખ્યા", 1_500),
            ("₹800 પાર્કિંગ", 800),
            ("લાઇટ બિલના સાડા ચાર હજાર ભર્યા", 4_500),
            ("દુકાનનું ભાડું વીસ હજાર આપ્યું", 20_000),
        ]
        for (spoken, rupees) in spent {
            let draft = entry(spoken)
            XCTAssertEqual(draft?.paise, rupees * 100, spoken)
            XCTAssertEqual(draft?.isIncome, false, spoken)
            XCTAssertEqual(draft?.dayOffset, 0, spoken)
        }
    }

    func testMoneyReceivedIsReadByTheMoneyParser() {
        let received: [(String, Int)] = [
            ("રાવ પાસેથી દસ હજાર આવ્યા", 10_000),
            ("રાવનું પેમેન્ટ આવ્યું પચાસ હજાર", 50_000),
            ("સવા લાખ મહેતા તરફથી મળ્યા", 125_000),
            ("બે લાખ રૂપિયા જમા થયા", 200_000),
        ]
        for (spoken, rupees) in received {
            let draft = entry(spoken)
            XCTAssertEqual(draft?.paise, rupees * 100, spoken)
            XCTAssertEqual(draft?.isIncome, true, spoken)
        }
    }

    func testYesterdayAndBusinessReachTheMoneyParser() {
        let fare = entry("કાલે અઢી હજાર રિક્ષા ભાડામાં આપ્યા")
        XCTAssertEqual(fare?.paise, 250_000)
        XCTAssertEqual(fare?.dayOffset, -1)

        let courier = entry("સાડા ત્રણ હજાર ધંધાના કુરિયરમાં ખર્ચ્યા")
        XCTAssertEqual(courier?.paise, 350_000)
        XCTAssertEqual(courier?.isBusiness, true)

        XCTAssertEqual(MoneyCommand.parse(english("આ મહિને કેટલો ખર્ચ થયો")), .monthTotal)
    }

    func testRecordingIsReadByTheRecapParser() {
        XCTAssertEqual(RecapCommand.parse(english("મીટિંગ શરૂ કર")), .start(title: nil))
        XCTAssertEqual(RecapCommand.parse(english("રેકોર્ડિંગ ચાલુ કર")), .start(title: nil))
        XCTAssertEqual(RecapCommand.parse(english("રાવ સાથે મીટિંગ શરૂ કર")), .start(title: "Meeting with Rao"))
        XCTAssertEqual(RecapCommand.parse(english("મીટિંગ બંધ કર")), .stop)
        XCTAssertEqual(RecapCommand.parse(english("મીટિંગ પૂરી થઈ ગઈ")), .stop)
        // A meeting to put in the diary is not a recording.
        XCTAssertNil(RecapCommand.parse(english("કાલે ચાર વાગ્યે મહેતા સાથે મીટિંગ છે")))
    }

    func testCallsAndMessagesAreReadByTheReachParser() {
        XCTAssertEqual(ReachCommand.parse(english("રાવને ફોન કર")), .reach(way: .call, name: "rao"))
        XCTAssertEqual(ReachCommand.parse(english("મહેતાને વોટ્સએપ કર")), .reach(way: .whatsapp, name: "mehta"))
        XCTAssertEqual(ReachCommand.parse(english("ધર્મેશ પટેલને ફોન લગાવ")),
                       .reach(way: .call, name: "dharmesh patel"))
        XCTAssertEqual(ReachCommand.parse(english("રમેશ ભાઈને મેસેજ કર")), .reach(way: .message, name: "rameshbhai"))
        XCTAssertEqual(ReachCommand.parse(english("રાવને વોટ્સએપ પર મેસેજ કર")), .reach(way: .whatsapp, name: "rao"))
        XCTAssertEqual(ReachCommand.parse(english("ફોન લગાવ મહેતા સાહેબને")), .reach(way: .call, name: "mehta"))
        // With a time it is a reminder, and the reach parser leaves it alone.
        XCTAssertNil(ReachCommand.parse(english("પાંચ વાગ્યે રાવને ફોન કર")))
    }

    func testClientNotesAndBriefsAreReadByTheClientParser() {
        XCTAssertEqual(ClientCommand.parse(english("રાવ માટે નોંધ દર મહિને રિવ્યુ જોઈએ છે")),
                       .note(name: "Rao", text: "દર મહિને રિવ્યુ જોઈએ છે"))
        XCTAssertEqual(ClientCommand.parse(english("ધર્મેશ પટેલ માટે નોટ કર નવા સેમ્પલ જોઈએ છે")),
                       .note(name: "Dharmesh Patel", text: "નવા સેમ્પલ જોઈએ છે"))
        XCTAssertEqual(ClientCommand.parse(english("રાવ વિશે શું ખબર છે")), .brief(name: "Rao"))
        XCTAssertEqual(ClientCommand.parse(english("મહેતા વિશે કહે")), .brief(name: "Mehta"))
        XCTAssertEqual(ClientCommand.parse(english("ધર્મેશની માહિતી આપ")), .brief(name: "Dharmesh"))
    }

    func testQuestionsGoWhereTheEnglishOnesGo() {
        XCTAssertTrue(Knowledge.isQuestion(english("રાવ વિશે શું ખબર છે")))
        XCTAssertTrue(Knowledge.isQuestion(english("રાવનો નંબર શું છે")))
        XCTAssertTrue(Knowledge.isQuestion(english("આ મહિને કેટલો ખર્ચ થયો")))
        // The day and what is next are answered from the reminders, not from knowledge.
        XCTAssertFalse(Knowledge.isQuestion(english("હવે પછી શું છે")))
        XCTAssertFalse(Knowledge.isQuestion(english("શુક્રવારે મારે શું છે")))
        XCTAssertFalse(Knowledge.isQuestion(english("નેક્સ્ટ મીટિંગ ક્યારે છે")))
    }

    func testAnIdeaIsReadByTheIdeaParser() {
        XCTAssertEqual(IdeaCommand.parse(english("આઇડિયા દિવાળી પર નવી સ્કીમ")), "દિવાળી પર નવી સ્કીમ")
    }

    func testCountedTimesAreReadByRelativeTime() {
        XCTAssertEqual(RelativeTime.minutes(in: english("અડધા કલાકમાં રાવને ફોન કરવાનું યાદ કરાવ")), 30)
        XCTAssertEqual(RelativeTime.minutes(in: english("બે કલાક પછી પેમેન્ટ ચેક કરવાનું યાદ અપાવજે")), 120)
        XCTAssertEqual(RelativeTime.minutes(in: english("એક કલાક પછી બેંક જવાનું યાદ કરાવ")), 60)
        XCTAssertEqual(RelativeTime.minutes(in: english("સવા કલાકમાં ફોલો અપ કરવાનું યાદ કરાવજે")), 75)
    }

    func testAReminderIsNoRouteCommand() {
        let sentence = english("રાવને દસ હજાર આપવાનું યાદ કરાવજે કાલે")
        XCTAssertEqual(sentence, "remind me to give 10000 to Rao tomorrow")
        XCTAssertNil(MoneyCommand.parse(sentence))
        XCTAssertNil(ReachCommand.parse(sentence))
        XCTAssertNil(ClientCommand.parse(sentence))
        XCTAssertNil(RecapCommand.parse(sentence))
    }

    func testThePlannerSavesAndAnswersInGujarati() {
        let spoken = "મને કાલે સવારે દસ વાગ્યે રાવને ફોન કરવાનું યાદ કરાવજે"
        guard let command = Gujarati.parse(spoken, now: now, calendar: calendar), let kind = command.kind else {
            return XCTFail("expected a command for the planner")
        }
        let heard = Heard(text: command.english, kind: kind, title: command.title, detected: date(16, 10))
        let outcome = Planner.plan(heard, items: [], lastSavedID: nil, isFollowUp: false,
                                   now: now, calendar: calendar)
        guard case .save(let item) = outcome else { return XCTFail("expected save") }
        XCTAssertEqual(item.title, "call Rao")
        XCTAssertEqual(item.due, date(16, 10))
        XCTAssertEqual(said(outcome), "કાલે સવારે દસ વાગ્યે યાદ કરાવીશ, call Rao.")
    }

    func testABareEightIsAskedAboutInGujarati() {
        let spoken = "કાલે આઠ વાગ્યે રાવને ફોન કરવાનું યાદ કરાવજે"
        guard let command = Gujarati.parse(spoken, now: now, calendar: calendar), let kind = command.kind else {
            return XCTFail("expected a command for the planner")
        }
        let heard = Heard(text: command.english, kind: kind, title: command.title, detected: date(16, 8))
        let outcome = Planner.plan(heard, items: [], lastSavedID: nil, isFollowUp: false,
                                   now: now, calendar: calendar)
        XCTAssertEqual(outcome, .askBack(question: "8 am or 8 pm?"))
        XCTAssertEqual(said(outcome), "આઠ વાગ્યે, સવારે કે રાત્રે?")
        XCTAssertEqual(Gujarati.toEnglishTime("રાત્રે", now: now, calendar: calendar), "pm")
    }
}

final class GujaratiPhrasesTests: XCTestCase {

    // MARK: - Times and days

    func testSpokenTime() {
        let times: [(Int, Int, String)] = [
            (10, 0, "સવારે દસ વાગ્યે"),
            (16, 30, "સાંજે સાડા ચાર વાગ્યે"),
            (13, 30, "બપોરે દોઢ વાગ્યે"),
            (14, 30, "બપોરે અઢી વાગ્યે"),
            (17, 15, "સાંજે સવા પાંચ વાગ્યે"),
            (17, 45, "સાંજે પોણા છ વાગ્યે"),
            (12, 45, "બપોરે પોણા એક વાગ્યે"),
            (16, 10, "સાંજે ચાર ને દસ મિનિટે"),
            (6, 5, "સવારે છ ને પાંચ મિનિટે"),
            (12, 0, "બપોરે બાર વાગ્યે"),
            (21, 0, "રાત્રે નવ વાગ્યે"),
            (0, 0, "રાત્રે બાર વાગ્યે"),
        ]
        for (hour, minute, expected) in times {
            XCTAssertEqual(Gujarati.spokenTime(hour: hour, minute: minute), expected)
        }
        XCTAssertEqual(Gujarati.spokenTime(date(18, 16, 30), calendar: calendar), "સાંજે સાડા ચાર વાગ્યે")
    }

    func testSpokenDay() {
        XCTAssertEqual(Gujarati.spokenDay(date(15, 18), now: now, calendar: calendar), "આજે")
        XCTAssertEqual(Gujarati.spokenDay(date(16, 0), now: now, calendar: calendar), "કાલે")
        XCTAssertEqual(Gujarati.spokenDay(date(14, 23), now: now, calendar: calendar), "ગઈકાલે")
        XCTAssertEqual(Gujarati.spokenDay(date(17, 9), now: now, calendar: calendar), "ગુરુવારે")
        XCTAssertEqual(Gujarati.spokenDay(date(18, 9), now: now, calendar: calendar), "શુક્રવારે")
        XCTAssertEqual(Gujarati.spokenDay(date(21, 9), now: now, calendar: calendar), "સોમવારે")
        XCTAssertEqual(Gujarati.spokenDay(date(22, 9), now: now, calendar: calendar), "બાવીસ ડિસેમ્બરે")
        XCTAssertEqual(Gujarati.spokenDay(date(25, 9), now: now, calendar: calendar), "પચ્ચીસ ડિસેમ્બરે")
        XCTAssertEqual(Gujarati.spokenWhen(date(18, 16, 30), now: now, calendar: calendar),
                       "શુક્રવારે સાંજે સાડા ચાર વાગ્યે")
    }

    // MARK: - Outcomes

    func testReminderSaved() {
        XCTAssertEqual(said(.save(reminder("call Rao", date(16, 10)))),
                       "કાલે સવારે દસ વાગ્યે યાદ કરાવીશ, call Rao.")
        XCTAssertEqual(said(.save(reminder("send quote to Dharmesh", date(18, 16, 30)))),
                       "શુક્રવારે સાંજે સાડા ચાર વાગ્યે યાદ કરાવીશ, send quote to Dharmesh.")
        XCTAssertEqual(said(.save(reminder("pay electricity bill", date(15, 21)))),
                       "આજે રાત્રે નવ વાગ્યે યાદ કરાવીશ, pay electricity bill.")
        XCTAssertEqual(said(.save(reminder("pay GST return", date(25, 9)))),
                       "પચ્ચીસ ડિસેમ્બરે સવારે નવ વાગ્યે યાદ કરાવીશ, pay GST return.")
        XCTAssertEqual(said(.save(reminder("દુકાનનું શટર રીપેર કરાવવાનું", date(16, 10)))),
                       "કાલે સવારે દસ વાગ્યે યાદ કરાવીશ, દુકાનનું શટર રીપેર કરાવવાનું.")
        XCTAssertEqual(said(.save(reminder("call Rao", nil))), "યાદ રાખીશ, call Rao.")
    }

    func testRepeatingReminderSaved() {
        XCTAssertEqual(said(.save(reminder("get medicine", date(16, 9), repeats: .daily))),
                       "દરરોજ સવારે નવ વાગ્યે યાદ કરાવીશ, get medicine.")
        XCTAssertEqual(said(.save(reminder("check accounts", date(16, 20), repeats: .weekdays))),
                       "સોમથી શુક્ર દરરોજ રાત્રે આઠ વાગ્યે યાદ કરાવીશ, check accounts.")
        XCTAssertEqual(said(.save(reminder("pay rent", date(25, 10), repeats: .monthly(day: 25)))),
                       "દર મહિનાની પચ્ચીસ તારીખે સવારે દસ વાગ્યે યાદ કરાવીશ, pay rent.")
        XCTAssertEqual(said(.save(meeting("staff meeting", date(21, 10), lead: 0, repeats: .weekly(weekday: 2)))),
                       "મીટિંગ નોંધી લીધી, દર સોમવારે સવારે દસ વાગ્યે, staff meeting.")
    }

    func testMeetingSaved() {
        XCTAssertEqual(said(.save(meeting("meeting with Mehta", date(16, 16)))),
                       "મીટિંગ નોંધી લીધી, કાલે સાંજે ચાર વાગ્યે, meeting with Mehta. દસ મિનિટ પહેલાં જણાવીશ.")
        XCTAssertEqual(said(.save(meeting("lunch meeting", date(16, 13, 30), lead: 0))),
                       "મીટિંગ નોંધી લીધી, કાલે બપોરે દોઢ વાગ્યે, lunch meeting.")
        XCTAssertEqual(said(.save(meeting("meeting with Shah", nil))), "મીટિંગ નોંધી લીધી, meeting with Shah.")
    }

    func testNoteSaved() {
        let note = Item(kind: .note, title: "કાલે માલ આવશે", due: nil, createdAt: now)
        XCTAssertEqual(said(.save(note)), "નોંધી લીધું.")
        XCTAssertEqual(said(.save(note)), Gujarati.noted)
    }

    func testUpdatedAndRemoved() {
        XCTAssertEqual(said(.update(reminder("call Rao", date(16, 10), doneAt: now))),
                       "call Rao પૂરું થયું, નોંધી લીધું.")
        XCTAssertEqual(said(.update(reminder("call Rao", date(18, 16, 30)))),
                       "call Rao હવે શુક્રવારે સાંજે સાડા ચાર વાગ્યે રાખ્યું છે.")
        XCTAssertEqual(said(.update(reminder("call Rao", nil))), "call Rao બદલી નાખ્યું.")
        XCTAssertEqual(said(.remove(meeting("meeting with Mehta", date(16, 16)))), "meeting with Mehta કાઢી નાખ્યું.")
    }

    func testAskBack() {
        XCTAssertEqual(said(.askBack(question: "8 am or 8 pm?")), "આઠ વાગ્યે, સવારે કે રાત્રે?")
        XCTAssertEqual(said(.askBack(question: "4:30 am or 4:30 pm?")), "સાડા ચાર વાગ્યે, સવારે કે સાંજે?")
        XCTAssertEqual(said(.askBack(question: "2 am or 2 pm?")), "બે વાગ્યે, વહેલી સવારે કે બપોરે?")
        XCTAssertEqual(said(.askBack(question: "12 am or 12 pm?")), "બાર વાગ્યે, બપોરે કે મધરાતે?")
        XCTAssertEqual(said(.askBack(question: "What time tomorrow?")), "કાલે કેટલા વાગ્યે?")
        XCTAssertEqual(said(.askBack(question: "What time today?")), "આજે કેટલા વાગ્યે?")
        XCTAssertEqual(said(.askBack(question: "What time on Friday?")), "શુક્રવારે કેટલા વાગ્યે?")
        XCTAssertEqual(said(.askBack(question: "When should I remind you?")), "ક્યારે યાદ કરાવું?")
        XCTAssertEqual(said(.askBack(question: "That time has passed. When should it be?")),
                       "એ સમય તો જતો રહ્યો. ક્યારે રાખું?")
        XCTAssertNil(said(.askBack(question: "Which place do you mean?")))
    }

    func testRefuseAndCancel() {
        XCTAssertEqual(said(.refuse(sentence: Phrases.notFound)), "એવું કંઈ મળ્યું નહીં.")
        XCTAssertEqual(said(.refuse(sentence: Phrases.nothingToCancel)), "રદ કરવા જેવું કંઈ નથી.")
        XCTAssertEqual(said(.refuse(sentence: Phrases.stillNoTime)), "સમય હજી મળ્યો નથી, એટલે કંઈ સેવ કર્યું નથી.")
        XCTAssertEqual(said(.refuse(sentence: Phrases.unsupportedRepeat)), Gujarati.unsupportedRepeat)
        XCTAssertNil(said(.refuse(sentence: "A sentence nobody wrote Gujarati for.")))
        XCTAssertEqual(said(.cancelLast), "રદ કર્યું.")
    }

    func testChoose() {
        let items = [reminder("call Rao", date(16, 10)), reminder("call Mehta", date(18, 16))]
        XCTAssertEqual(said(.choose(items)),
                       "બે મળ્યાં: કાલે સવારે દસ વાગ્યે call Rao અને શુક્રવારે સાંજે ચાર વાગ્યે call Mehta. કયું?")
    }

    func testAnswers() {
        XCTAssertEqual(said(.answer(items: [])), "કંઈ મળ્યું નહીં.")
        XCTAssertEqual(said(.answer(items: []), askedDay: date(16, 0)), "કાલે કંઈ નથી.")
        XCTAssertEqual(said(.answer(items: []), askedDay: date(15, 0)), "આજે કંઈ નથી.")
        XCTAssertEqual(said(.answer(items: [meeting("meeting with Mehta", date(15, 16))])),
                       "આજે સાંજે ચાર વાગ્યે meeting with Mehta.")
        let three = [
            meeting("meeting with Mehta", date(15, 16)),
            reminder("call Rao", date(16, 10)),
            reminder("send invoice", date(18, 9)),
        ]
        XCTAssertEqual(
            said(.answer(items: three)),
            "આજે સાંજે ચાર વાગ્યે meeting with Mehta, કાલે સવારે દસ વાગ્યે call Rao અને શુક્રવારે સવારે નવ વાગ્યે send invoice.")
        let six = Array(repeating: reminder("call Rao", date(16, 10)), count: 6)
        XCTAssertEqual(Gujarati.answer(six, now: now, calendar: calendar).hasSuffix(" અને બીજાં એક."), true)
    }

    // MARK: - Fixed sentences

    func testFixedSentences() {
        XCTAssertEqual(Gujarati.fixed(Phrases.notCaught), "બરાબર સંભળાયું નહીં, ફરીથી કહેશો?")
        XCTAssertEqual(Gujarati.fixed(Phrases.cancelled), "રદ કર્યું.")
        XCTAssertEqual(Gujarati.fixed(Phrases.nothingToCancel), "રદ કરવા જેવું કંઈ નથી.")
        XCTAssertEqual(Gujarati.fixed(Phrases.noted), "નોંધી લીધું.")
        XCTAssertEqual(Gujarati.fixed(RecapPhrases.started),
                       "મીટિંગ રેકોર્ડ કરું છું. પૂરી થાય એટલે કહેજો, મીટિંગ બંધ કર.")
        XCTAssertEqual(Gujarati.fixed(RecapPhrases.alreadyRecording), "રેકોર્ડિંગ ચાલુ જ છે.")
        XCTAssertEqual(Gujarati.fixed(RecapPhrases.notRecording), "અત્યારે કોઈ મીટિંગ રેકોર્ડ થતી નથી.")
        XCTAssertEqual(Gujarati.fixed(RecapPhrases.nothingHeard), Gujarati.recordingHeardNothing)
        XCTAssertEqual(Gujarati.fixed(ClientPhrases.noName), "કયા ક્લાયન્ટ? નામ કહો.")
        XCTAssertNil(Gujarati.fixed("Some other sentence."))
        XCTAssertTrue(Gujarati.isGujarati(Gujarati.notUnderstood))
    }

    // MARK: - Money, recording, people

    func testSpokenRupees() {
        XCTAssertEqual(Gujarati.spokenRupees(100), "એક રૂપિયો")
        XCTAssertEqual(Gujarati.spokenRupees(50_000), "પાંચસો રૂપિયા")
        XCTAssertEqual(Gujarati.spokenRupees(250_000), "બે હજાર પાંચસો રૂપિયા")
        XCTAssertEqual(Gujarati.spokenRupees(45_050), "ચારસો પચાસ રૂપિયા પચાસ પૈસા")
        XCTAssertEqual(Gujarati.spokenRupees(15_000_000), "એક લાખ પચાસ હજાર રૂપિયા")
        XCTAssertEqual(Gujarati.spokenRupees(-50_000), "માઇનસ પાંચસો રૂપિયા")
    }

    func testMoneyNoted() {
        let tea = MoneyEntry(paise: 50_000, isIncome: false, isBusiness: false,
                             category: .food, note: "tea snacks", date: now)
        XCTAssertEqual(Gujarati.moneyNoted(tea), "અંગત ખર્ચ નોંધી લીધો, પાંચસો રૂપિયા, ખાવા-પીવામાં.")

        let courier = MoneyEntry(paise: 350_000, isIncome: false, isBusiness: true,
                                 category: .other, note: "courier", date: now)
        XCTAssertEqual(Gujarati.moneyNoted(courier), "ધંધાનો ખર્ચ નોંધી લીધો, ત્રણ હજાર પાંચસો રૂપિયા, courier.")

        let fromRao = MoneyEntry(paise: 1_000_000, isIncome: true, isBusiness: true,
                                 category: .other, note: "Rao", date: now)
        XCTAssertEqual(Gujarati.moneyNoted(fromRao), "Rao પાસેથી દસ હજાર રૂપિયા આવ્યા, નોંધી લીધું.")

        let credited = MoneyEntry(paise: 20_000_000, isIncome: true, isBusiness: false,
                                  category: .other, note: "", date: now)
        XCTAssertEqual(Gujarati.moneyNoted(credited), "બે લાખ રૂપિયા આવ્યા, નોંધી લીધું.")
    }

    func testMonthTotal() {
        XCTAssertEqual(Gujarati.monthTotal(spentPaise: 0, receivedPaise: 0), "આ મહિને હજી કંઈ ખર્ચ કે આવક નથી.")
        XCTAssertEqual(Gujarati.monthTotal(spentPaise: 1_250_000, receivedPaise: 0),
                       "આ મહિને બાર હજાર પાંચસો રૂપિયા ખર્ચ થયો.")
        XCTAssertEqual(Gujarati.monthTotal(spentPaise: 1_250_000, receivedPaise: 5_000_000),
                       "આ મહિને બાર હજાર પાંચસો રૂપિયા ખર્ચ થયો અને પચાસ હજાર રૂપિયા આવ્યા.")
    }

    func testRecording() {
        XCTAssertEqual(Gujarati.recordingSaved(points: 3, actions: 2), "મીટિંગ સેવ થઈ ગઈ. ત્રણ મુદ્દા અને બે કામ.")
        XCTAssertEqual(Gujarati.recordingSaved(points: 1, actions: 0), "મીટિંગ સેવ થઈ ગઈ. એક મુદ્દો અને કોઈ કામ નહીં.")
        XCTAssertEqual(Gujarati.recordingSaved(points: 4, actions: 1), "મીટિંગ સેવ થઈ ગઈ. ચાર મુદ્દા અને એક કામ.")
        XCTAssertEqual(Gujarati.recordingStarted, "મીટિંગ રેકોર્ડ કરું છું. પૂરી થાય એટલે કહેજો, મીટિંગ બંધ કર.")
    }

    func testPeople() {
        XCTAssertEqual(Gujarati.reaching(.call, name: "Rao"), "Rao ને ફોન લગાવું છું.")
        XCTAssertEqual(Gujarati.reaching(.message, name: "Rao"), "Rao માટે મેસેજ ખોલું છું.")
        XCTAssertEqual(Gujarati.reaching(.whatsapp, name: "Mehta"), "Mehta માટે વોટ્સએપ ખોલું છું.")
        XCTAssertEqual(Gujarati.unknownPerson("Rao"),
                       "Rao નામનું કોઈ મારી પાસે નથી. પહેલાં એમને ક્લાયન્ટ તરીકે ઉમેરો અથવા એમનું કાર્ડ સ્કેન કરો.")
        XCTAssertEqual(Gujarati.noNumber("Rao"), "Rao નો ફોન નંબર મારી પાસે નથી.")
        XCTAssertEqual(Gujarati.clientNoteSaved("Rao"), "Rao માટે નોંધી લીધું.")
        XCTAssertEqual(Gujarati.clientNotFound("Rao"), "Rao નામનો કોઈ ક્લાયન્ટ નથી.")
        XCTAssertEqual(Gujarati.clientAdded("Rao"), "Rao ને ક્લાયન્ટ તરીકે ઉમેર્યા.")
    }
}
