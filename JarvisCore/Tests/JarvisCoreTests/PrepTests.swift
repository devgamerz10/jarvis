import XCTest
@testable import JarvisCore

private let kolkata: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
    return calendar
}()

private func makeDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
    var parts = DateComponents()
    parts.year = year
    parts.month = month
    parts.day = day
    parts.hour = hour
    parts.minute = minute
    return kolkata.date(from: parts)!
}

final class PrepTests: XCTestCase {
    // Tue 15 Dec 2026 10:20 in Kolkata.
    private let now = makeDate(2026, 12, 15, 10, 20)

    private lazy var rao = Client(name: "Rao family", company: "Lumen Foods", createdAt: makeDate(2026, 11, 2, 9, 0))
    private lazy var mehta = Client(name: "Mehta and sons", createdAt: makeDate(2026, 12, 3, 9, 0))
    private lazy var clients = [rao, mehta]

    private lazy var notes = [
        ClientNote(clientID: rao.id, text: "prefers calls after 6 pm", createdAt: makeDate(2026, 12, 1, 12, 0)),
        ClientNote(clientID: rao.id, text: "Wants a revised quote.", createdAt: makeDate(2026, 12, 12, 18, 30)),
    ]

    private lazy var recaps = [
        Recap(
            title: "Morning meeting",
            startedAt: makeDate(2026, 12, 2, 10, 0), endedAt: makeDate(2026, 12, 2, 10, 30),
            transcript: "So Mr Rao, shall we begin.",
            summary: ["Old point"], actions: ["Old action"]),
        Recap(
            title: "Rao family review",
            startedAt: makeDate(2026, 12, 10, 16, 0), endedAt: makeDate(2026, 12, 10, 16, 40),
            transcript: "",
            summary: ["Agreed a monthly review.", "Budget is fixed"],
            actions: ["Share the price list", "Send the revised quote"],
            doneActions: [0]),
        Recap(
            title: "Pricing with the supplier",
            startedAt: makeDate(2026, 12, 14, 11, 0), endedAt: makeDate(2026, 12, 14, 11, 20),
            transcript: "Nothing about anyone we know. The Raopura depot came up.",
            summary: ["Newer point"], actions: ["Newer action"]),
    ]

    private func meeting(_ title: String, _ due: Date, kind: ItemKind = .meeting) -> Item {
        Item(kind: kind, title: title, due: due, leadMinutes: kind == .meeting ? 10 : 0, createdAt: now)
    }

    private func build(_ item: Item, items: [Item] = [], notes: [ClientNote]? = nil, recaps: [Recap]? = nil) -> MeetingPrep? {
        Prep.build(
            for: item, clients: clients, notes: notes ?? self.notes, recaps: recaps ?? self.recaps,
            items: items + [item], now: now, calendar: kolkata)
    }

    // MARK: Building

    func testMeetingWithNotesRecapAndReminder() throws {
        let review = meeting("Rao review", makeDate(2026, 12, 15, 16, 0))
        var sent = meeting("email Rao the brochure", makeDate(2026, 12, 14, 9, 0), kind: .reminder)
        sent.doneAt = makeDate(2026, 12, 14, 9, 5)
        let items = [
            meeting("pay the rent", makeDate(2026, 12, 16, 9, 0), kind: .reminder),
            meeting("send Rao the samples", makeDate(2026, 12, 18, 11, 0), kind: .reminder),
            sent,
        ]
        let prep = try XCTUnwrap(build(review, items: items))

        XCTAssertEqual(prep.itemID, review.id)
        XCTAssertEqual(prep.client, rao)
        XCTAssertEqual(prep.meetingAt, makeDate(2026, 12, 15, 16, 0))
        XCTAssertEqual(prep.fireAt, makeDate(2026, 12, 15, 15, 45))
        XCTAssertEqual(prep.headline, "Rao family, 4:00 PM")
        // Five things are known; the agreed point gives way to what is still owed.
        XCTAssertEqual(prep.lines.map { $0.text }, [
            "Rao family, Lumen Foods",
            "Last note, 12 Dec: Wants a revised quote",
            "Open action, 10 Dec: Send the revised quote",
            "Open reminder, due 18 Dec: send Rao the samples",
        ])
        XCTAssertEqual(prep.lines.map { $0.kind }, [.who, .note, .promised, .reminder])
        XCTAssertEqual(prep.body.components(separatedBy: "\n").count, 4)
        XCTAssertEqual(prep.spoken, "Rao family, Lumen Foods, at 4 pm. Still open from last time: Send the revised quote.")
    }

    func testLastMeetingLineWhenThereIsRoom() throws {
        let prep = try XCTUnwrap(build(meeting("Rao review", makeDate(2026, 12, 15, 16, 0))))
        XCTAssertEqual(prep.lines.map { $0.text }, [
            "Rao family, Lumen Foods",
            "Last note, 12 Dec: Wants a revised quote",
            "Last meeting, 10 Dec: Agreed a monthly review",
            "Open action, 10 Dec: Send the revised quote",
        ])
    }

    func testDoneRecapActionsAreLeftOut() throws {
        var recap = recaps[1]
        recap.doneActions = [0, 1]
        let prep = try XCTUnwrap(build(meeting("Rao review", makeDate(2026, 12, 15, 16, 0)), recaps: [recap]))
        XCTAssertEqual(prep.lines.map { $0.kind }, [.who, .note, .decided])
        XCTAssertFalse(prep.body.contains("price list"))
        XCTAssertEqual(prep.spoken, "Rao family, Lumen Foods, at 4 pm. Last note: Wants a revised quote.")
    }

    func testSeveralOpenActionsAndRemindersAreCounted() throws {
        var recap = recaps[1]
        recap.doneActions = []
        let review = meeting("Rao review", makeDate(2026, 12, 15, 16, 0))
        let items = [
            meeting("send Rao the samples", makeDate(2026, 12, 18, 11, 0), kind: .reminder),
            meeting("Rao family invoice", makeDate(2026, 12, 14, 9, 0), kind: .reminder),
        ]
        let prep = try XCTUnwrap(build(review, items: items, recaps: [recap]))
        XCTAssertEqual(prep.lines[2].text, "Open actions (2), 10 Dec: Share the price list")
        XCTAssertEqual(prep.lines[3].text, "Open reminders (2), due yesterday: Rao family invoice")
    }

    func testNothingOnRecord() throws {
        let visit = meeting("Mehta and sons visit", makeDate(2026, 12, 15, 11, 0))
        let prep = try XCTUnwrap(build(visit))
        XCTAssertEqual(prep.lines.map { $0.text }, [
            "Mehta and sons, added 3 Dec",
            "Nothing on record yet. Ask what matters most to them.",
        ])
        XCTAssertEqual(prep.lines.map { $0.kind }, [.who, .nothing])
        XCTAssertEqual(prep.headline, "Mehta and sons, 11:00 AM")
        XCTAssertEqual(prep.spoken, "Mehta and sons at 11 am. Nothing on record yet. Ask what matters most to them.")
    }

    func testOlderYearAndYesterdayWording() throws {
        let review = meeting("Rao review", makeDate(2026, 12, 15, 16, 0))
        let old = [ClientNote(clientID: rao.id, text: "likes short calls", createdAt: makeDate(2025, 12, 20, 9, 0))]
        XCTAssertEqual(try XCTUnwrap(build(review, notes: old, recaps: [])).lines[1].text, "Last note, 20 Dec 2025: likes short calls")
        let fresh = [ClientNote(clientID: rao.id, text: "likes short calls", createdAt: makeDate(2026, 12, 14, 23, 50))]
        XCTAssertEqual(try XCTUnwrap(build(review, notes: fresh, recaps: [])).lines[1].text, "Last note, yesterday: likes short calls")
    }

    func testLongLinesAreCutAtAWord() throws {
        let long = String(repeating: "wants the quote revised again ", count: 6)
        let wordy = [ClientNote(clientID: rao.id, text: long, createdAt: makeDate(2026, 12, 12, 9, 0))]
        let prep = try XCTUnwrap(build(meeting("Rao review", makeDate(2026, 12, 15, 16, 0)), notes: wordy, recaps: []))
        let line = prep.lines[1].text
        XCTAssertLessThanOrEqual(line.count, 90)
        XCTAssertTrue(line.hasPrefix("Last note, 12 Dec: wants the quote revised again"))
        XCTAssertTrue(line.hasSuffix("\u{2026}"))
        XCTAssertFalse(line.hasSuffix(" \u{2026}"))
    }

    // MARK: Who counts

    func testNobodyKnownGivesNil() {
        XCTAssertNil(build(meeting("Supplier review", makeDate(2026, 12, 15, 16, 0))))
        XCTAssertNil(build(meeting("Team standup", makeDate(2026, 12, 15, 16, 0))))
    }

    func testWholeWordMatchingOnly() {
        XCTAssertNil(build(meeting("Raopura trip", makeDate(2026, 12, 15, 16, 0))))
        XCTAssertNil(build(meeting("Ram review", makeDate(2026, 12, 15, 16, 0))))
        XCTAssertNil(build(meeting("Family dinner", makeDate(2026, 12, 15, 20, 0))))
        XCTAssertNil(build(meeting("Meeting with the sons", makeDate(2026, 12, 15, 16, 0))))
        XCTAssertEqual(build(meeting("Rao's office", makeDate(2026, 12, 15, 16, 0)))?.client, rao)
        XCTAssertEqual(build(meeting("review with mr. RAO", makeDate(2026, 12, 15, 16, 0)))?.client, rao)
    }

    func testOnlyMeetingsAndMeetingLikeReminders() {
        let due = makeDate(2026, 12, 15, 16, 0)
        XCTAssertNotNil(build(meeting("call Rao", due, kind: .reminder)))
        XCTAssertNotNil(build(meeting("Visit the Rao family", due, kind: .reminder)))
        XCTAssertNil(build(meeting("send Rao the samples", due, kind: .reminder)))
        XCTAssertNil(build(meeting("recall Rao order", due, kind: .reminder)))
        XCTAssertNil(build(Item(kind: .note, title: "meet Rao", due: nil, createdAt: now)))
        var done = meeting("Rao review", due)
        done.doneAt = now
        XCTAssertNil(build(done))
    }

    func testCompanyFirstNameAndSlips() {
        let anika = Client(name: "Anika Shah", company: "Northlight Textiles", createdAt: now)
        let agarwal = Client(name: "Agarwal Traders", createdAt: now)
        let all = [rao, mehta, anika, agarwal]
        XCTAssertEqual(Prep.named(in: "Lumen Foods tasting", among: all), rao)
        XCTAssertNil(Prep.named(in: "Foods tasting", among: all))
        XCTAssertEqual(Prep.named(in: "Meet Anika", among: all), anika)
        XCTAssertNil(Prep.named(in: "Meet Shah", among: all))
        // A long word may be a slip of the ear; a short one may not.
        XCTAssertEqual(Prep.named(in: "Agrawal Traders review", among: all), agarwal)
        XCTAssertNil(Prep.named(in: "Meet Mehra", among: all))
        // The whole name wins over a first name; two equal claims name nobody.
        let anikaRao = Client(name: "Anika Rao", createdAt: now)
        XCTAssertEqual(Prep.named(in: "Rao review", among: all + [anikaRao]), rao)
        XCTAssertNil(Prep.named(in: "Meet Anika", among: all + [anikaRao]))
        XCTAssertEqual(Prep.named(in: "Meet Anika Rao", among: all + [anikaRao]), anikaRao)
        XCTAssertNil(Prep.named(in: "Rao review", among: [rao, Client(name: "Rao", createdAt: now)]))
    }

    func testRecapMentions() {
        // A one-word name in a transcript proves nothing; a whole two-word name does.
        XCTAssertFalse(Prep.mentions(rao, in: recaps[0], clients: clients))
        let kiran = Client(name: "Kiran Shah", createdAt: now)
        let spoken = Recap(
            title: "Factory visit", startedAt: now, endedAt: now,
            transcript: "Then KIRAN said the order is late. Mr Shah agreed.", summary: ["A point"])
        XCTAssertTrue(Prep.mentions(kiran, in: spoken, clients: clients + [kiran]))
        let near = Recap(title: "Visit", startedAt: now, endedAt: now, transcript: "Kirana shop, Shahpur.")
        XCTAssertFalse(Prep.mentions(kiran, in: near, clients: clients + [kiran]))
        XCTAssertTrue(Prep.mentions(rao, in: recaps[1], clients: clients))    // title
        XCTAssertFalse(Prep.mentions(rao, in: recaps[2], clients: clients))   // "Raopura" only
        XCTAssertFalse(Prep.mentions(mehta, in: recaps[1], clients: clients))
        let future = Recap(
            title: "Rao family review",
            startedAt: makeDate(2026, 12, 16, 9, 0), endedAt: makeDate(2026, 12, 16, 9, 30),
            transcript: "", summary: ["From the future"])
        let prep = build(meeting("Rao review", makeDate(2026, 12, 15, 16, 0)), recaps: recaps + [future])
        XCTAssertEqual(prep?.lines[2].text, "Last meeting, 10 Dec: Agreed a monthly review")
    }

    // MARK: Upcoming and current

    private func upcoming(_ items: [Item], limit: Int = 6) -> [MeetingPrep] {
        Prep.upcoming(items, clients: clients, notes: notes, recaps: recaps, now: now, calendar: kolkata, limit: limit)
    }

    func testUpcomingLimitAndOrder() {
        let calls = (0..<8).map { meeting("Rao call", makeDate(2026, 12, 16, 9 + (7 - $0), 0)) }
        let preps = upcoming(calls)
        XCTAssertEqual(preps.count, 6)
        XCTAssertEqual(preps.map { $0.meetingAt }, (0..<6).map { makeDate(2026, 12, 16, 9 + $0, 0) })
        XCTAssertEqual(preps.first?.fireAt, makeDate(2026, 12, 16, 8, 45))
        XCTAssertEqual(upcoming(calls, limit: 2).count, 2)
    }

    func testUpcomingWindow() {
        let inside = meeting("Rao review", makeDate(2026, 12, 22, 10, 0))
        let outside = meeting("Rao review", makeDate(2026, 12, 22, 10, 30))
        let tooSoon = meeting("Rao call", makeDate(2026, 12, 15, 10, 30))
        let stranger = meeting("Supplier review", makeDate(2026, 12, 16, 10, 0))
        var done = meeting("Rao lunch", makeDate(2026, 12, 16, 13, 0))
        done.doneAt = now
        XCTAssertEqual(upcoming([outside, inside, tooSoon, stranger, done]).map { $0.itemID }, [inside.id])
        XCTAssertEqual(Prep.upcoming([inside], clients: [], notes: [], recaps: [], now: now, calendar: kolkata), [])
    }

    func testUpcomingUsesTheNextOccurrenceOfARepeatingMeeting() {
        var weekly = meeting("Rao review", makeDate(2026, 12, 8, 16, 0))
        weekly.repeatRule = .weekly(weekday: 3)
        XCTAssertEqual(upcoming([weekly]).map { $0.meetingAt }, [makeDate(2026, 12, 15, 16, 0)])
    }

    func testCurrent() {
        func current(_ items: [Item]) -> MeetingPrep? {
            Prep.current(items, clients: clients, notes: notes, recaps: recaps, now: now, calendar: kolkata)
        }
        let soon = meeting("Rao review", makeDate(2026, 12, 15, 11, 0))
        let later = meeting("Mehta and sons visit", makeDate(2026, 12, 15, 11, 30))
        let started = meeting("Mehta and sons visit", makeDate(2026, 12, 15, 10, 15))
        let over = meeting("Mehta and sons visit", makeDate(2026, 12, 15, 10, 5))
        XCTAssertEqual(current([later, soon])?.itemID, soon.id)
        XCTAssertNil(current([later]))
        XCTAssertEqual(current([soon, started])?.itemID, started.id)
        XCTAssertEqual(current([soon, over])?.itemID, soon.id)
        XCTAssertNil(current([over]))
        XCTAssertNil(current([meeting("Supplier review", makeDate(2026, 12, 15, 11, 0))]))
    }
}
