import XCTest
@testable import JarvisCore

private func makeCalendar(_ zone: String) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone)!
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

final class IdeasTests: XCTestCase {
    private let kolkata = makeCalendar("Asia/Kolkata")

    private var now: Date { makeDate(2026, 12, 15, 10, 20, calendar: kolkata) }

    // MARK: Parser

    func testParseColonAndPlain() {
        XCTAssertEqual(IdeaCommand.parse("idea: build a rate card page"), "build a rate card page")
        XCTAssertEqual(IdeaCommand.parse("idea build a rate card page"), "build a rate card page")
        XCTAssertEqual(IdeaCommand.parse("Idea, build a rate card page"), "build a rate card page")
        XCTAssertEqual(IdeaCommand.parse("  IDEA :  Build It  "), "Build It")
    }

    func testParseNewAndAdd() {
        XCTAssertEqual(IdeaCommand.parse("new idea a weekly review email"), "a weekly review email")
        XCTAssertEqual(IdeaCommand.parse("New idea: a weekly review email"), "a weekly review email")
        XCTAssertEqual(IdeaCommand.parse("add an idea dark mode for the site"), "dark mode for the site")
    }

    func testParseForClaude() {
        XCTAssertEqual(IdeaCommand.parse("idea for Claude add a client export"), "add a client export")
        XCTAssertEqual(IdeaCommand.parse("idea for Claude: add a client export"), "add a client export")
        XCTAssertEqual(IdeaCommand.parse("idea for Claude Code, run tests on save"), "run tests on save")
        XCTAssertEqual(IdeaCommand.parse("Idea for Claude Code run tests on save"), "run tests on save")
    }

    func testParseKeepsCase() {
        XCTAssertEqual(IdeaCommand.parse("idea: Email Rao about SIP"), "Email Rao about SIP")
    }

    func testParseNil() {
        XCTAssertNil(IdeaCommand.parse("I have no idea what time it is"))
        XCTAssertNil(IdeaCommand.parse("no idea"))
        XCTAssertNil(IdeaCommand.parse("idea"))
        XCTAssertNil(IdeaCommand.parse("idea:"))
        XCTAssertNil(IdeaCommand.parse("new idea   "))
        XCTAssertNil(IdeaCommand.parse("idea for Claude"))
        XCTAssertNil(IdeaCommand.parse("ideas for the weekend"))
        XCTAssertNil(IdeaCommand.parse("ideal weight loss plan"))
        XCTAssertNil(IdeaCommand.parse("remind me to call Rao at 4 pm"))
        XCTAssertNil(IdeaCommand.parse("note that I had an idea"))
        XCTAssertNil(IdeaCommand.parse("add a note about the idea"))
        XCTAssertNil(IdeaCommand.parse("spent 450 on lunch"))
        XCTAssertNil(IdeaCommand.parse(""))
    }

    // MARK: Export

    func testFileName() {
        XCTAssertEqual(IdeaExport.fileName(now: now, calendar: kolkata), "jarvis-ideas-2026-12-15.md")
        let early = makeDate(2027, 3, 4, 8, 0, calendar: kolkata)
        XCTAssertEqual(IdeaExport.fileName(now: early, calendar: kolkata), "jarvis-ideas-2027-03-04.md")
    }

    func testMarkdownOpenOldestFirstThenDone() {
        let a = Idea(text: "second open", createdAt: makeDate(2026, 12, 14, 9, 0, calendar: kolkata))
        let b = Idea(text: "first open", createdAt: makeDate(2026, 12, 2, 9, 0, calendar: kolkata))
        let c = Idea(text: "finished", createdAt: makeDate(2026, 11, 30, 9, 0, calendar: kolkata), done: true)
        let text = IdeaExport.markdown([a, c, b], now: now, calendar: kolkata)
        let expected = """
        # Ideas from Jarvis

        Exported 15 December 2026

        - [ ] first open (2 Dec)
        - [ ] second open (14 Dec)

        ## Done

        - [x] finished (30 Nov)

        """
        XCTAssertEqual(text, expected)
    }

    func testMarkdownLeavesOutEmptySections() {
        let open = Idea(text: "only open", createdAt: makeDate(2026, 12, 15, 9, 0, calendar: kolkata))
        let openOnly = IdeaExport.markdown([open], now: now, calendar: kolkata)
        XCTAssertTrue(openOnly.contains("- [ ] only open (15 Dec)"))
        XCTAssertFalse(openOnly.contains("## Done"))

        let done = Idea(text: "only done", createdAt: makeDate(2026, 12, 15, 9, 0, calendar: kolkata), done: true)
        let doneOnly = IdeaExport.markdown([done], now: now, calendar: kolkata)
        XCTAssertTrue(doneOnly.contains("## Done"))
        XCTAssertTrue(doneOnly.contains("- [x] only done (15 Dec)"))
        XCTAssertFalse(doneOnly.contains("- [ ]"))

        let none = IdeaExport.markdown([], now: now, calendar: kolkata)
        XCTAssertTrue(none.hasPrefix("# Ideas from Jarvis"))
        XCTAssertFalse(none.contains("## Done"))
    }

    func testMarkdownFlattensLineBreaks() {
        let idea = Idea(text: "one\ntwo", createdAt: makeDate(2026, 12, 15, 9, 0, calendar: kolkata))
        XCTAssertTrue(IdeaExport.markdown([idea], now: now, calendar: kolkata).contains("- [ ] one two (15 Dec)"))
    }

    // MARK: Phrases

    func testPhrases() {
        XCTAssertEqual(IdeaPhrases.saved(openCount: 1), "Idea saved.")
        XCTAssertEqual(IdeaPhrases.saved(openCount: 2), "Idea saved. 2 waiting.")
        XCTAssertEqual(IdeaPhrases.saved(openCount: 3), "Idea saved. 3 waiting.")
    }

    func testIdeaCodableRoundTrip() throws {
        let idea = Idea(text: "x", createdAt: now)
        let data = try JSONEncoder().encode(idea)
        XCTAssertEqual(try JSONDecoder().decode(Idea.self, from: data), idea)
    }
}
