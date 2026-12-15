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

final class ClientsTests: XCTestCase {
    // Tue 15 Dec 2026 10:20 in Kolkata.
    private let now = makeDate(2026, 12, 15, 10, 20)

    private lazy var rao = Client(name: "Rao family", createdAt: now)
    private lazy var mehta = Client(name: "Mehta and sons", phone: "+91 98200 11111", createdAt: now)
    private lazy var anika = Client(name: "Anika Shah", company: "Lumen Foods", email: "anika@lumen.example", createdAt: now)
    private lazy var all = [rao, mehta, anika]

    // MARK: Add

    func testParseAdd() {
        XCTAssertEqual(ClientCommand.parse("add client Rao"), .add(name: "Rao"))
        XCTAssertEqual(ClientCommand.parse("Add Client Rao."), .add(name: "Rao"))
        XCTAssertEqual(ClientCommand.parse("add a client Lumen Foods"), .add(name: "Lumen Foods"))
        XCTAssertEqual(ClientCommand.parse("add a new client Anika Shah"), .add(name: "Anika Shah"))
        XCTAssertEqual(ClientCommand.parse("new client Mehta and sons"), .add(name: "Mehta and sons"))
        XCTAssertEqual(ClientCommand.parse("create client Northlight Textiles"), .add(name: "Northlight Textiles"))
        XCTAssertEqual(ClientCommand.parse("add Rao as a client"), .add(name: "Rao"))
        XCTAssertEqual(ClientCommand.parse("add Anika Shah as a new client"), .add(name: "Anika Shah"))
        XCTAssertEqual(ClientCommand.parse("Jarvis, add client called Rao"), .add(name: "Rao"))
        XCTAssertEqual(ClientCommand.parse("please add client the Rao family"), .add(name: "Rao family"))
        XCTAssertEqual(ClientCommand.parse("add client Rao, phone 98200 11111"), .add(name: "Rao"))
    }

    func testParseAddRefusesOtherSentences() {
        XCTAssertNil(ClientCommand.parse("add client"))
        XCTAssertNil(ClientCommand.parse("new client meeting at 4 pm"))
        XCTAssertNil(ClientCommand.parse("add client meeting with Rao tomorrow"))
        XCTAssertNil(ClientCommand.parse("add milk to the shopping list"))
        XCTAssertNil(ClientCommand.parse("add a meeting with Rao at 4 pm"))
        XCTAssertNil(ClientCommand.parse("add client one two three four five six"))
    }

    // MARK: Note

    func testParseNoteFor() {
        XCTAssertEqual(
            ClientCommand.parse("note for Rao: wants monthly review"),
            .note(name: "Rao", text: "wants monthly review"))
        XCTAssertEqual(
            ClientCommand.parse("Note for the Rao family, prefers calls after 6 pm."),
            .note(name: "Rao family", text: "prefers calls after 6 pm"))
        XCTAssertEqual(
            ClientCommand.parse("note for Rao that he wants a review in March"),
            .note(name: "Rao", text: "he wants a review in March"))
        XCTAssertEqual(
            ClientCommand.parse("note for Rao that he wants a review, maybe in March"),
            .note(name: "Rao", text: "he wants a review, maybe in March"))
        XCTAssertEqual(
            ClientCommand.parse("add a note for Anika Shah - send the proposal"),
            .note(name: "Anika Shah", text: "send the proposal"))
        XCTAssertEqual(
            ClientCommand.parse("note for client Mehta: no contact for a month"),
            .note(name: "Mehta", text: "no contact for a month"))
    }

    func testParseClientNote() {
        XCTAssertEqual(
            ClientCommand.parse("client note Rao wants monthly review"),
            .note(name: "Rao", text: "wants monthly review"))
        XCTAssertEqual(
            ClientCommand.parse("client note for Rao family: wants monthly review"),
            .note(name: "Rao family", text: "wants monthly review"))
        XCTAssertEqual(
            ClientCommand.parse("Client note Rao wants that review moved"),
            .note(name: "Rao", text: "wants that review moved"))
        XCTAssertEqual(
            ClientCommand.parse("add client note for Mehta: call after Diwali"),
            .note(name: "Mehta", text: "call after Diwali"))
    }

    func testParseNoteRefusesOtherSentences() {
        // Phase 1 notes and reminders stay with the general flow.
        XCTAssertNil(ClientCommand.parse("note that the Rao family wants a review in March"))
        XCTAssertNil(ClientCommand.parse("note for Rao wants monthly review"))
        XCTAssertNil(ClientCommand.parse("note for tomorrow: buy milk"))
        XCTAssertNil(ClientCommand.parse("note for the meeting, bring the files"))
        XCTAssertNil(ClientCommand.parse("note for me: call the bank"))
        XCTAssertNil(ClientCommand.parse("note for Rao:"))
        XCTAssertNil(ClientCommand.parse("client note Rao"))
        XCTAssertNil(ClientCommand.parse("remind me to call Rao at 4 pm"))
        XCTAssertNil(ClientCommand.parse("take a note"))
    }

    // MARK: Brief

    func testParseBrief() {
        XCTAssertEqual(ClientCommand.parse("brief me on Rao"), .brief(name: "Rao"))
        XCTAssertEqual(ClientCommand.parse("Brief me about the Rao family."), .brief(name: "Rao family"))
        XCTAssertEqual(ClientCommand.parse("what do I know about Rao?"), .brief(name: "Rao"))
        XCTAssertEqual(ClientCommand.parse("What do we know about Lumen Foods"), .brief(name: "Lumen Foods"))
        XCTAssertEqual(ClientCommand.parse("give me a brief on Anika Shah"), .brief(name: "Anika Shah"))
        XCTAssertEqual(ClientCommand.parse("client brief Mehta"), .brief(name: "Mehta"))
        XCTAssertEqual(ClientCommand.parse("brief me on my client Rao"), .brief(name: "Rao"))
        XCTAssertEqual(ClientCommand.parse("hey Jarvis, brief me on Rao"), .brief(name: "Rao"))
    }

    func testParseBriefRefusesOtherSentences() {
        XCTAssertNil(ClientCommand.parse("brief me"))
        XCTAssertNil(ClientCommand.parse("brief me on"))
        XCTAssertNil(ClientCommand.parse("brief me on today"))
        XCTAssertNil(ClientCommand.parse("brief me on my day"))
        XCTAssertNil(ClientCommand.parse("brief me on tomorrow's meetings"))
        XCTAssertNil(ClientCommand.parse("what do I know about Friday"))
        XCTAssertNil(ClientCommand.parse("what do I have today"))
        XCTAssertNil(ClientCommand.parse("give me the morning brief"))
    }

    func testParseNothing() {
        XCTAssertNil(ClientCommand.parse(""))
        XCTAssertNil(ClientCommand.parse("   "))
        XCTAssertNil(ClientCommand.parse("call Rao at 4"))
        XCTAssertNil(ClientCommand.parse("meeting with Rao on Friday at 11"))
    }

    // MARK: Matching

    func testBestMatch() {
        XCTAssertEqual(ClientMatch.best("Rao", in: all)?.id, rao.id)
        XCTAssertEqual(ClientMatch.best("the rao family", in: all)?.id, rao.id)
        XCTAssertEqual(ClientMatch.best("RAO", in: all)?.id, rao.id)
        XCTAssertEqual(ClientMatch.best("Mehta", in: all)?.id, mehta.id)
        XCTAssertEqual(ClientMatch.best("Mr Mehta", in: all)?.id, mehta.id)
        XCTAssertEqual(ClientMatch.best("Anika", in: all)?.id, anika.id)
        XCTAssertEqual(ClientMatch.best("Shah", in: all)?.id, anika.id)
        XCTAssertEqual(ClientMatch.best("Lumen Foods", in: all)?.id, anika.id)
        XCTAssertEqual(ClientMatch.best("Lumen", in: all)?.id, anika.id)
    }

    func testBestMatchToleratesOneSlip() {
        XCTAssertEqual(ClientMatch.best("Mehra", in: all)?.id, mehta.id)
        XCTAssertEqual(ClientMatch.best("Anikah", in: all)?.id, anika.id)
        // Short words must match exactly.
        XCTAssertNil(ClientMatch.best("Rau", in: all))
    }

    func testBestMatchTakesAFullerSpokenName() {
        let saved = Client(name: "Anika", createdAt: now)
        XCTAssertEqual(ClientMatch.best("Anika Shah", in: [saved])?.id, saved.id)
    }

    func testBestMatchPrefersTheExactName() {
        let raoSharma = Client(name: "Rao Sharma", createdAt: now)
        XCTAssertEqual(ClientMatch.best("Rao", in: [raoSharma, rao])?.id, rao.id)
        XCTAssertEqual(ClientMatch.best("Rao Sharma", in: [rao, raoSharma])?.id, raoSharma.id)
    }

    func testBestMatchNone() {
        XCTAssertNil(ClientMatch.best("Kapoor", in: all))
        XCTAssertNil(ClientMatch.best("the family", in: all))
        XCTAssertNil(ClientMatch.best("", in: all))
        XCTAssertNil(ClientMatch.best("Rao", in: []))
    }

    func testIsClose() {
        XCTAssertTrue(ClientMatch.isClose("Rao", to: rao))
        XCTAssertTrue(ClientMatch.isClose("the Rao family", to: rao))
        XCTAssertTrue(ClientMatch.isClose("Mehra and sons", to: mehta))
        XCTAssertFalse(ClientMatch.isClose("Rao Sharma", to: rao))
        XCTAssertFalse(ClientMatch.isClose("Lumen Foods", to: anika))
        XCTAssertFalse(ClientMatch.isClose("", to: rao))
        XCTAssertEqual(ClientMatch.close("rao", in: all)?.id, rao.id)
        XCTAssertNil(ClientMatch.close("Kapoor", in: all))
    }

    func testEditDistance() {
        XCTAssertEqual(ClientMatch.editDistance("mehta", "mehra"), 1)
        XCTAssertEqual(ClientMatch.editDistance("", "rao"), 3)
        XCTAssertEqual(ClientMatch.editDistance("kitten", "sitting"), 3)
    }

    // MARK: Phrases

    func testSimplePhrases() {
        XCTAssertEqual(ClientPhrases.added(rao), "Added Rao family as a client.")
        XCTAssertEqual(ClientPhrases.alreadyClient(rao), "Rao family is already a client.")
        XCTAssertEqual(ClientPhrases.noteSaved(rao), "Noted for Rao family.")
        XCTAssertEqual(
            ClientPhrases.noteSavedNewClient(rao),
            "Rao family wasn't a client, so I added them and saved the note.")
        XCTAssertEqual(ClientPhrases.notFound("Kapoor"), "I don't have a client called Kapoor.")
        XCTAssertEqual(ClientPhrases.noName, "Which client? Say the name.")
    }

    func testBriefWithNothingNoted() {
        XCTAssertEqual(ClientPhrases.brief(rao, notes: [], upcoming: []), "Rao family. No notes yet.")
    }

    func testBriefWithCompanyAndOneNote() {
        let note = ClientNote(clientID: anika.id, text: "Send the proposal.", createdAt: now)
        XCTAssertEqual(
            ClientPhrases.brief(anika, notes: [note], upcoming: []),
            "Anika Shah, Lumen Foods. One note: Send the proposal.")
    }

    func testBriefReadsNewestFirstAndCounts() {
        let notes = [
            ClientNote(clientID: rao.id, text: "prefers calls after 6 pm", createdAt: makeDate(2026, 11, 3, 9, 0)),
            ClientNote(clientID: rao.id, text: "wants monthly review", createdAt: makeDate(2026, 12, 2, 9, 0)),
            ClientNote(clientID: rao.id, text: "daughter starts college in 2028", createdAt: makeDate(2026, 11, 18, 9, 0)),
            ClientNote(clientID: rao.id, text: "met at the bank", createdAt: makeDate(2026, 10, 1, 9, 0)),
            ClientNote(clientID: mehta.id, text: "not about Rao", createdAt: now),
        ]
        XCTAssertEqual(
            ClientPhrases.brief(rao, notes: notes, upcoming: []),
            "Rao family. 4 notes, newest first: wants monthly review; daughter starts college in 2028; prefers calls after 6 pm. And 1 more.")
    }

    func testBriefTwoNotesAndUpcoming() {
        let notes = [
            ClientNote(clientID: rao.id, text: "wants monthly review", createdAt: makeDate(2026, 12, 2, 9, 0)),
            ClientNote(clientID: rao.id, text: "prefers calls after 6 pm", createdAt: makeDate(2026, 11, 3, 9, 0)),
        ]
        XCTAssertEqual(
            ClientPhrases.brief(rao, notes: notes, upcoming: ["Rao review"]),
            "Rao family. 2 notes, newest first: wants monthly review; prefers calls after 6 pm. Coming up: Rao review.")
        XCTAssertEqual(
            ClientPhrases.brief(rao, notes: [], upcoming: ["Rao review", "call Rao"]),
            "Rao family. No notes yet. Coming up: Rao review and call Rao.")
        XCTAssertEqual(
            ClientPhrases.brief(rao, notes: [], upcoming: ["a", "b", "c", "d"]),
            "Rao family. No notes yet. Coming up: a, b and c.")
    }

    func testBriefSkipsCompanySameAsName() {
        let company = Client(name: "Lumen Foods", company: "lumen foods", createdAt: now)
        XCTAssertEqual(ClientPhrases.brief(company, notes: [], upcoming: [" "]), "Lumen Foods. No notes yet.")
    }

    // MARK: Storage

    func testClientAndNoteRoundTripThroughJSON() throws {
        let note = ClientNote(clientID: anika.id, text: "send the proposal", createdAt: now)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        XCTAssertEqual(try decoder.decode(Client.self, from: encoder.encode(anika)), anika)
        XCTAssertEqual(try decoder.decode(ClientNote.self, from: encoder.encode(note)), note)
        XCTAssertNil(try decoder.decode(Client.self, from: encoder.encode(rao)).company)
    }
}
