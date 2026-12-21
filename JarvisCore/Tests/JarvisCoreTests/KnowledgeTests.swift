import XCTest
@testable import JarvisCore

private func makeCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
    return calendar
}

private func makeDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, calendar: Calendar) -> Date {
    var parts = DateComponents()
    parts.year = year
    parts.month = month
    parts.day = day
    parts.hour = hour
    parts.minute = minute
    return calendar.date(from: parts)!
}

final class KnowledgeTests: XCTestCase {
    private let kolkata = makeCalendar()
    /// Tuesday 15 December 2026, 10:20 am.
    private var now: Date { makeDate(2026, 12, 15, 10, 20, calendar: kolkata) }

    private func day(_ month: Int, _ day: Int, _ hour: Int = 10) -> Date {
        makeDate(2026, month, day, hour, 0, calendar: kolkata)
    }

    // MARK: - Stored data

    private lazy var rao = Client(
        name: "Rao family", company: "Lumen Foods", phone: "98250 12345",
        address: "14 Ring Road, Surat", createdAt: day(11, 1, 0))
    private lazy var mehta = Client(name: "Mehta", createdAt: day(11, 5, 0))

    private lazy var raoPricing = ClientNote(
        clientID: rao.id, text: "Wants pricing at 450 per unit for the Surat order", createdAt: day(12, 12))
    private lazy var raoCalls = ClientNote(clientID: rao.id, text: "Prefers calls after 6 pm", createdAt: day(12, 10))
    private lazy var mehtaNote = ClientNote(
        clientID: mehta.id, text: "Pricing is fine, wants a monthly review", createdAt: day(12, 11))

    private lazy var dharmesh = Knowledge.Card(
        id: UUID(),
        fields: CardFields(
            name: "Dharmesh Patel", company: "Amisha Consultancy", title: "Director",
            phones: ["+91 99090 11223"], emails: ["dharmesh@amisha.in"]),
        scannedAt: day(12, 6))

    private lazy var mehtaCall = Recap(
        title: "Mehta call", startedAt: day(12, 10, 15), endedAt: day(12, 10, 16), transcript: "",
        summary: ["Mehta approved the invoice format"],
        actions: ["Call Mehta about the invoice"])
    private lazy var raoReview = Recap(
        title: "Rao review", startedAt: day(12, 14, 11), endedAt: day(12, 14, 12),
        transcript: "We talked about the pricing. Rao said the pricing works from January. "
            + "Then the delivery days were discussed.",
        summary: ["Rao agreed to the new pricing from January", "Delivery moves to Tuesdays"],
        actions: ["Send Rao the revised rate card", "Book the warehouse visit"],
        doneActions: [1])

    private lazy var cartons = Item(kind: .note, title: "Surat order needs 200 cartons", due: nil, createdAt: day(12, 9))
    private lazy var bank = Item(kind: .reminder, title: "Call the bank", due: day(12, 16, 16), createdAt: day(12, 14))
    private lazy var rateCard = Idea(text: "Build a rate card page", createdAt: day(12, 8))

    private func spent(_ paise: Int, _ category: MoneyCategory, _ note: String, _ date: Date) -> MoneyEntry {
        MoneyEntry(paise: paise, isIncome: false, isBusiness: false, category: category, note: note, date: date)
    }

    private lazy var cab = spent(120_000, .travel, "cab to airport", day(12, 2, 13))
    private lazy var flight = spent(300_000, .travel, "flight to Surat", day(12, 10, 9))
    private lazy var entries: [MoneyEntry] = [
        cab,
        flight,
        spent(45_050, .food, "lunch", day(12, 12, 13)),
        spent(99_900, .shopping, "office gift", day(12, 13, 18)),   // a Sunday
        spent(20_000, .food, "breakfast", day(12, 15, 9)),
        spent(80_000, .travel, "train", day(11, 20)),
        MoneyEntry(
            paise: 12_500_000, isIncome: true, isBusiness: true, category: .consulting,
            note: "retainer", date: day(12, 5)),
        MoneyEntry(
            paise: 4_000_000, isIncome: true, isBusiness: false, category: .salary,
            note: "", date: day(11, 25)),
    ]

    private lazy var library = Knowledge.Library(
        clients: [rao, mehta],
        notes: [raoPricing, raoCalls, mehtaNote],
        cards: [dharmesh],
        recaps: [mehtaCall, raoReview],
        items: [cartons, bank],
        ideas: [rateCard],
        entries: entries)

    private func search(_ question: String) -> [Fact] {
        Knowledge.search(question, in: Knowledge.facts(from: library), now: now).map(\.fact)
    }

    private func rule(_ question: String) -> String? {
        Knowledge.ruleAnswer(question, in: library, now: now, calendar: kolkata)?.sentence
    }

    // MARK: - Facts

    func testEveryStoredThingBecomesFacts() {
        let facts = Knowledge.facts(from: library)
        XCTAssertEqual(facts.count, 24)
        XCTAssertEqual(Set(facts.map(\.id)).count, facts.count)

        let client = facts.first { $0.kind == .client && $0.sourceID == rao.id }
        XCTAssertEqual(client?.text, "Rao family. Company: Lumen Foods. Phone: 98250 12345. Address: 14 Ring Road, Surat.")
        let card = facts.first { $0.kind == .card }
        XCTAssertEqual(
            card?.text,
            "Dharmesh Patel. Role: Director. Company: Amisha Consultancy. Phone: +91 99090 11223. Email: dharmesh@amisha.in.")
        let note = facts.first { $0.id == "client-note-\(raoPricing.id.uuidString)" }
        XCTAssertEqual(note?.title, "Note on Rao family")
        XCTAssertEqual(note?.sourceID, rao.id)

        let actions = facts.filter { $0.kind == .recapAction }
        XCTAssertEqual(actions.map(\.isDone), [false, false, true])
        let money = facts.first { $0.sourceID == flight.id }
        XCTAssertEqual(money?.text, "Spent ₹3,000 on flight to Surat. Category: Travel.")
    }

    func testTranscriptIsCutIntoPassagesThatCanBeFound() {
        let filler = "We went through the usual list of orders and the payments that are still open with everyone. "
        let transcript = filler + filler + "The warehouse in Bhiwandi needs a new forklift. " + filler + filler
        let recap = Recap(title: "Ops call", startedAt: day(12, 13), endedAt: day(12, 13, 11), transcript: transcript)
        let facts = Knowledge.facts(from: Knowledge.Library(recaps: [recap]))
        XCTAssertGreaterThan(facts.count, 1)
        XCTAssertTrue(facts.allSatisfy { $0.kind == .recapPassage && $0.text.count <= Knowledge.passageCharacters })

        let found = Knowledge.search("Did we talk about the forklift?", in: facts, now: now)
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found.first?.fact.title, "Ops call")
        XCTAssertTrue(found.first?.fact.text.contains("forklift") ?? false)
    }

    // MARK: - Search

    func testNamedPersonIsFoundAcrossNotesAndRecaps() {
        let found = search("What did Rao say about pricing?")
        XCTAssertEqual(found.map(\.kind), [.clientNote, .recapPoint, .recapPassage, .clientNote])
        XCTAssertEqual(found.first?.text, "Wants pricing at 450 per unit for the Surat order")
        XCTAssertEqual(found[1].text, "Rao agreed to the new pricing from January")
        // Mehta's note is about pricing too, but the question named Rao.
        XCTAssertFalse(found.contains { $0.sourceID == mehta.id })
    }

    func testMisheardNameStillFindsTheClient() {
        let found = search("What did Mehra say?")
        XCTAssertEqual(found.first?.text, "Pricing is fine, wants a monthly review")
        XCTAssertFalse(found.contains { $0.sourceID == rao.id || $0.sourceID == raoReview.id })
    }

    func testCompanyNameFindsTheCard() {
        let found = search("Tell me about Amisha Consultancy")
        XCTAssertEqual(found.map(\.kind), [.card])
        XCTAssertEqual(found.first?.sourceID, dharmesh.id)
    }

    func testTopicWithoutNameNeedsItsWords() {
        let found = search("Did I note anything about the Surat order?")
        XCTAssertEqual(found.map(\.kind), [.clientNote, .note])
        XCTAssertEqual(found.last?.text, "Surat order needs 200 cartons")
    }

    func testLastMeetingMeansNewestRecap() {
        let found = search("What did we decide in the last meeting?")
        XCTAssertTrue(found.allSatisfy { $0.sourceID == raoReview.id })
        XCTAssertEqual(found.map(\.text), [
            "Rao agreed to the new pricing from January",
            "Delivery moves to Tuesdays",
            "Send Rao the revised rate card",
            "Book the warehouse visit",
        ])
    }

    func testOpenFollowUpsAreUntickedActionsNewestFirst() {
        let found = search("What are my open follow-ups?")
        XCTAssertEqual(found.map(\.text), ["Send Rao the revised rate card", "Call Mehta about the invoice"])
        XCTAssertTrue(found.allSatisfy { $0.kind == .recapAction && !$0.isDone })
    }

    func testNothingIsReturnedOnAWeakMatch() {
        XCTAssertTrue(search("What did Gupta say about pricing?").isEmpty)
        XCTAssertTrue(search("Did I note anything about the Nagpur tender?").isEmpty)
        XCTAssertTrue(search("What do I know?").isEmpty)
        XCTAssertTrue(Knowledge.search("What did Rao say?", in: [], now: now).isEmpty)
    }

    func testScoresFallInOrderAndRespectTheLimit() {
        let facts = Knowledge.facts(from: library)
        let found = Knowledge.search("What did Rao say about pricing?", in: facts, now: now, limit: 2)
        XCTAssertEqual(found.count, 2)
        XCTAssertGreaterThan(found[0].score, found[1].score)
    }

    // MARK: - Money by rule

    func testMoneyTotalsByMonthAndCategory() {
        XCTAssertEqual(rule("How much did I spend on travel this month?"), "This month you spent ₹4,200 on travel.")
        XCTAssertEqual(rule("How much did I spend this month?"), "This month you spent ₹5,849.50.")
        XCTAssertEqual(rule("How much did I spend on lunch this month?"), "This month you spent ₹450.50 on lunch.")
        XCTAssertEqual(rule("How much did I spend on travel last month?"), "Last month you spent ₹800 on travel.")
        XCTAssertEqual(rule("How much did I spend on fuel this month?"), "Nothing spent on fuel this month.")
        XCTAssertEqual(rule("What did I receive this month?"), "This month you received ₹1,25,000.")
        XCTAssertEqual(rule("How much did I receive last month?"), "Last month you received ₹40,000.")
        // With no period said, the month so far.
        XCTAssertEqual(rule("How much have I spent on food?"), "This month you spent ₹650.50 on food.")
    }

    func testMoneyTotalsByDayAndWeek() {
        XCTAssertEqual(rule("How much did I spend today?"), "Today you spent ₹200.")
        XCTAssertEqual(rule("How much did I spend yesterday?"), "Nothing spent yesterday.")
        // Monday 14 to Sunday 20: Sunday the 13th belongs to the week before.
        XCTAssertEqual(rule("How much did I spend this week?"), "This week you spent ₹200.")
        XCTAssertEqual(rule("How much did I spend last week?"), "Last week you spent ₹4,449.50.")
    }

    func testMoneySourcesAreTheEntriesLargestFirst() {
        let answer = Knowledge.ruleAnswer(
            "How much did I spend on travel this month?", in: library, now: now, calendar: kolkata)
        XCTAssertEqual(answer?.sources.map(\.sourceID), [flight.id, cab.id])
        XCTAssertEqual(answer?.sources.first?.kind, .money)
    }

    func testMoneyQuestionWithOtherWordsIsLeftToTheSearch() {
        XCTAssertNil(rule("What did I spend on Rao this month?"))
        XCTAssertNil(rule("How much did I spend this year?"))
        XCTAssertNil(rule("spent 450 on lunch"))
        XCTAssertNil(rule("What did Rao say about pricing?"))
    }

    // MARK: - Contacts and counts by rule

    func testContactLookup() {
        XCTAssertEqual(rule("What is Dharmesh's number?"), "Dharmesh Patel's number is +91 99090 11223.")
        XCTAssertEqual(rule("What's Amisha Consultancy's email?"), "Dharmesh Patel's email is dharmesh@amisha.in.")
        XCTAssertEqual(rule("Where is Rao's office?"), "Rao family's address is 14 Ring Road, Surat.")
        XCTAssertEqual(rule("What is Rao's phone number?"), "Rao family's number is 98250 12345.")
        XCTAssertEqual(rule("What is Rao's email?"), "I don't have an email for Rao family.")
        XCTAssertEqual(rule("What is Mehta's number?"), "I don't have a number for Mehta.")
    }

    func testContactLookupNamesItsSource() {
        let card = Knowledge.ruleAnswer("What is Dharmesh's number?", in: library, now: now, calendar: kolkata)
        XCTAssertEqual(card?.sources.map(\.kind), [.card])
        XCTAssertEqual(card?.sources.first?.sourceID, dharmesh.id)
        let client = Knowledge.ruleAnswer("Where is Rao's office?", in: library, now: now, calendar: kolkata)
        XCTAssertEqual(client?.sources.map(\.sourceID), [rao.id])
    }

    func testContactLookupNeedsASavedPersonAndNothingElse() {
        XCTAssertNil(rule("What is Gupta's number?"))
        XCTAssertNil(rule("What did Rao say about the office?"))
        XCTAssertNil(rule("Where is my next meeting?"))
    }

    func testCounts() {
        XCTAssertEqual(rule("How many clients do I have?"), "You have 2 clients.")
        XCTAssertEqual(rule("How many scanned cards do I have?"), "You have one scanned card.")
        XCTAssertEqual(rule("How many ideas do I have?"), "You have one open idea.")
        XCTAssertEqual(rule("How many open follow-ups do I have?"), "You have 2 open follow-ups.")
        XCTAssertEqual(rule("How many meetings have I recorded?"), "You have 2 recorded meetings.")
        let empty = Knowledge.ruleAnswer(
            "How many clients do I have?", in: Knowledge.Library(), now: now, calendar: kolkata)
        XCTAssertEqual(empty?.sentence, "You have no clients yet.")
        XCTAssertNil(rule("How many meetings do I have today?"))
    }

    // MARK: - Question or command

    func testCommandsAreNotQuestions() {
        let commands = [
            "remind me to call Rao at 5 pm",
            "Remind me to collect the cheque when I reach the office",
            "add client Rao",
            "new client Lumen Foods",
            "call Rao",
            "WhatsApp Dharmesh",
            "start meeting",
            "stop meeting",
            "save this place as office",
            "note for Rao: wants monthly review",
            "spent 450 on lunch",
            "received 25000 from Mehta",
            "set food budget to 8000",
            "idea: build a rate card page",
            "scan this card",
            "meeting with Mehta tomorrow at 4 pm",
            "cancel that",
            "mark the Rao call done",
            "move the review to Friday",
            "What's next?",
            "What's on tomorrow?",
            "What do I have on Friday?",
            "Do I have anything today?",
            "When is my meeting with Rao?",
            "What's my schedule this week?",
            "What time is it?",
            "Who are you?",
            "",
        ]
        for command in commands {
            XCTAssertFalse(Knowledge.isQuestion(command), command)
        }
    }

    func testQuestionsAboutStoredKnowledge() {
        let questions = [
            "What did Rao say about pricing?",
            "What do I know about Mehta?",
            "Tell me about Amisha Consultancy",
            "What did we decide in the last meeting?",
            "What are my open follow-ups?",
            "How much did I spend on travel this month?",
            "What did I receive this month?",
            "What is Dharmesh's number?",
            "Where is Rao\u{2019}s office?",
            "Did I note anything about the Surat order?",
            "How many clients do I have?",
            "How many meetings have I recorded?",
            "Who is Mehta?",
            "Which clients are in Surat?",
            "When did I last meet Rao?",
            "Hey Jarvis, what did Mehta want?",
        ]
        for question in questions {
            XCTAssertTrue(Knowledge.isQuestion(question), question)
        }
    }

    // MARK: - Wording

    func testDatesAreWrittenOut() {
        XCTAssertEqual(Knowledge.datePhrase(now, now: now, calendar: kolkata), "today")
        XCTAssertEqual(Knowledge.datePhrase(day(12, 14, 23), now: now, calendar: kolkata), "yesterday")
        XCTAssertEqual(Knowledge.datePhrase(day(12, 16, 1), now: now, calendar: kolkata), "tomorrow")
        XCTAssertEqual(Knowledge.datePhrase(day(12, 12), now: now, calendar: kolkata), "12 December")
        let lastYear = makeDate(2025, 12, 20, 9, 0, calendar: kolkata)
        XCTAssertEqual(Knowledge.datePhrase(lastYear, now: now, calendar: kolkata), "20 December 2025")
    }

    func testFactsAreReadOutWithTheirSource() {
        let facts = Knowledge.facts(from: library)
        func fact(_ id: String) -> Fact { facts.first { $0.id.hasSuffix(id) } ?? facts[0] }

        let note = fact(raoPricing.id.uuidString)
        XCTAssertEqual(
            Knowledge.readOut(note, now: now, calendar: kolkata),
            "From your note on Rao family, 12 December: Wants pricing at 450 per unit for the Surat order.")
        XCTAssertEqual(
            Knowledge.line(for: note, now: now, calendar: kolkata),
            "Note on Rao family, 12 December: Wants pricing at 450 per unit for the Surat order.")

        let point = fact("\(raoReview.id.uuidString)-point-1")
        XCTAssertEqual(
            Knowledge.readOut(point, now: now, calendar: kolkata),
            "From Rao review, yesterday: Delivery moves to Tuesdays.")
        let reminder = fact(bank.id.uuidString)
        XCTAssertEqual(
            Knowledge.readOut(reminder, now: now, calendar: kolkata),
            "Your reminder, tomorrow at 4 pm: Call the bank.")
        let client = fact("client-\(mehta.id.uuidString)")
        XCTAssertEqual(Knowledge.readOut(client, now: now, calendar: kolkata), "Mehta.")
        XCTAssertEqual(Knowledge.line(for: client, now: now, calendar: kolkata), "Client: Mehta.")
    }

    func testLongSentencesAreCutToFortyWords() {
        let long = Array(repeating: "word", count: 55).joined(separator: " ")
        let cut = Knowledge.shortened(long)
        XCTAssertEqual(cut.split(separator: " ").count, 40)
        XCTAssertTrue(cut.hasSuffix("word."))
        XCTAssertEqual(Knowledge.shortened("Short  and done."), "Short and done.")
    }

    func testNumbersMustComeFromTheFacts() {
        let source = "Note on Rao family, 12 December: Wants pricing at 450 per unit. Received ₹1,25,000."
        XCTAssertTrue(Knowledge.numbersHold(in: "Rao wants 450 per unit, noted on 12 December.", from: source))
        XCTAssertTrue(Knowledge.numbersHold(in: "You received ₹125000.", from: source))
        XCTAssertTrue(Knowledge.numbersHold(in: "Rao wants a lower price.", from: source))
        XCTAssertFalse(Knowledge.numbersHold(in: "Rao wants 540 per unit.", from: source))
        XCTAssertFalse(Knowledge.numbersHold(in: "Noted on 13 December.", from: source))
    }
}
