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

final class RecapTests: XCTestCase {
    private let kolkata = makeCalendar()
    private var now: Date { makeDate(2026, 12, 15, 10, 20, calendar: kolkata) }

    // MARK: Start

    func testParseStartPlain() {
        XCTAssertEqual(RecapCommand.parse("start meeting"), .start(title: nil))
        XCTAssertEqual(RecapCommand.parse("Start Meeting."), .start(title: nil))
        XCTAssertEqual(RecapCommand.parse("start the meeting"), .start(title: nil))
        XCTAssertEqual(RecapCommand.parse("start meeting recap"), .start(title: nil))
        XCTAssertEqual(RecapCommand.parse("start a meeting recap"), .start(title: nil))
        XCTAssertEqual(RecapCommand.parse("start recording the meeting"), .start(title: nil))
        XCTAssertEqual(RecapCommand.parse("record the meeting"), .start(title: nil))
        XCTAssertEqual(RecapCommand.parse("transcribe this meeting"), .start(title: nil))
        XCTAssertEqual(RecapCommand.parse("Jarvis, start meeting now"), .start(title: nil))
        XCTAssertEqual(RecapCommand.parse("please begin meeting recap"), .start(title: nil))
        XCTAssertEqual(RecapCommand.parse("start recap"), .start(title: nil))
    }

    func testParseStartWithTitle() {
        XCTAssertEqual(RecapCommand.parse("start meeting recap for Rao review"), .start(title: "Rao review"))
        XCTAssertEqual(RecapCommand.parse("START MEETING RECAP FOR Rao review"), .start(title: "Rao review"))
        XCTAssertEqual(RecapCommand.parse("start meeting for budget planning."), .start(title: "Budget planning"))
        XCTAssertEqual(RecapCommand.parse("start meeting about the Q3 numbers"), .start(title: "The Q3 numbers"))
        XCTAssertEqual(RecapCommand.parse("start a meeting recap called Mehta onboarding"), .start(title: "Mehta onboarding"))
        XCTAssertEqual(RecapCommand.parse("record the meeting for Rao family"), .start(title: "Rao family"))
        XCTAssertEqual(RecapCommand.parse("start meeting with Rao"), .start(title: "Meeting with Rao"))
    }

    // MARK: Stop

    func testParseStop() {
        XCTAssertEqual(RecapCommand.parse("stop meeting"), .stop)
        XCTAssertEqual(RecapCommand.parse("end meeting"), .stop)
        XCTAssertEqual(RecapCommand.parse("End the meeting."), .stop)
        XCTAssertEqual(RecapCommand.parse("stop the meeting please"), .stop)
        XCTAssertEqual(RecapCommand.parse("stop meeting recap"), .stop)
        XCTAssertEqual(RecapCommand.parse("finish meeting"), .stop)
        XCTAssertEqual(RecapCommand.parse("stop recording"), .stop)
        XCTAssertEqual(RecapCommand.parse("stop recording the meeting"), .stop)
        XCTAssertEqual(RecapCommand.parse("Jarvis stop meeting"), .stop)
    }

    // MARK: Near misses

    func testParseNearMisses() {
        XCTAssertNil(RecapCommand.parse("remind me to call Rao at 4 pm"))
        XCTAssertNil(RecapCommand.parse("remind me to start meeting with Rao"))
        XCTAssertNil(RecapCommand.parse("add a meeting with Rao at 4 pm"))
        XCTAssertNil(RecapCommand.parse("start meeting at 4 pm"))
        XCTAssertNil(RecapCommand.parse("start meeting with Rao at 4"))
        XCTAssertNil(RecapCommand.parse("start meeting with Rao tomorrow"))
        XCTAssertNil(RecapCommand.parse("start meeting in 10 minutes"))
        XCTAssertNil(RecapCommand.parse("start meeting for"))
        XCTAssertNil(RecapCommand.parse("start meeting Rao"))
        XCTAssertNil(RecapCommand.parse("start recording"))
        XCTAssertNil(RecapCommand.parse("start the car"))
        XCTAssertNil(RecapCommand.parse("meeting with Rao"))
        XCTAssertNil(RecapCommand.parse("stop meeting reminders"))
        XCTAssertNil(RecapCommand.parse("end meeting at 5"))
        XCTAssertNil(RecapCommand.parse("end recording"))
        XCTAssertNil(RecapCommand.parse("stop"))
        XCTAssertNil(RecapCommand.parse("note that the meeting went well"))
        XCTAssertNil(RecapCommand.parse("spent 450 on lunch"))
        XCTAssertNil(RecapCommand.parse("idea: record meetings"))
        XCTAssertNil(RecapCommand.parse(""))
        XCTAssertNil(RecapCommand.parse("jarvis"))
    }

    // MARK: Chunker

    func testChunkerEmpty() {
        XCTAssertEqual(Chunker.chunks(of: "", maxCharacters: 100), [])
        XCTAssertEqual(Chunker.chunks(of: "   \n ", maxCharacters: 100), [])
    }

    func testChunkerShortTextIsOneChunk() {
        XCTAssertEqual(
            Chunker.chunks(of: "We met.  Rao agreed.\nDone!", maxCharacters: 100),
            ["We met. Rao agreed. Done!"])
    }

    func testChunkerSplitsOnSentenceEnds() {
        let text = "One two three. Four five six. Seven eight nine."
        // 14 + 1 + 14 = 29 fits; adding the 17-character third sentence does not.
        let chunks = Chunker.chunks(of: text, maxCharacters: 30)
        XCTAssertEqual(chunks, ["One two three. Four five six.", "Seven eight nine."])
        for chunk in chunks {
            XCTAssertLessThanOrEqual(chunk.count, 30)
            XCTAssertTrue(chunk.hasSuffix("."))
        }
    }

    func testChunkerExactFit() {
        let chunks = Chunker.chunks(of: "Abc. Def.", maxCharacters: 9)
        XCTAssertEqual(chunks, ["Abc. Def."])
        XCTAssertEqual(Chunker.chunks(of: "Abc. Def.", maxCharacters: 8), ["Abc.", "Def."])
    }

    func testChunkerQuestionAndExclamation() {
        XCTAssertEqual(
            Chunker.chunks(of: "Is it done? Yes it is! Good.", maxCharacters: 12),
            ["Is it done?", "Yes it is!", "Good."])
    }

    func testChunkerLongSentenceSplitsAtWords() {
        let text = "Short one. alpha beta gamma delta epsilon zeta eta theta. End."
        let chunks = Chunker.chunks(of: text, maxCharacters: 16)
        XCTAssertEqual(chunks, ["Short one.", "alpha beta gamma", "delta epsilon", "zeta eta theta.", "End."])
        let words = Set(text.split(separator: " ").map(String.init))
        for chunk in chunks {
            XCTAssertLessThanOrEqual(chunk.count, 16)
            for word in chunk.split(separator: " ") {
                XCTAssertTrue(words.contains(String(word)), "split mid-word: \(word)")
            }
        }
    }

    func testChunkerKeepsOverlongWordWhole() {
        let chunks = Chunker.chunks(of: "Supercalifragilistic word.", maxCharacters: 10)
        XCTAssertEqual(chunks, ["Supercalifragilistic", "word."])
    }

    func testChunkerNoTextLost() {
        var sentences: [String] = []
        for n in 1...400 { sentences.append("Sentence number \(n) is about the plan.") }
        let text = sentences.joined(separator: " ")
        let chunks = Chunker.chunks(of: text, maxCharacters: 6000)
        XCTAssertGreaterThan(chunks.count, 1)
        XCTAssertEqual(chunks.joined(separator: " "), text)
        for chunk in chunks {
            XCTAssertLessThanOrEqual(chunk.count, 6000)
            XCTAssertTrue(chunk.hasSuffix("plan."))
        }
    }

    func testSentencesWithClosingQuote() {
        XCTAssertEqual(Chunker.sentences(of: "He said \"done.\" Then left"), ["He said \"done.\"", "Then left"])
    }

    // MARK: Merge

    func testCleanRemovesMarks() {
        XCTAssertEqual(
            RecapMerge.clean(["- Budget agreed", "• Rao to call", "  ", "1. First point", "2) Second", "* Star"]),
            ["Budget agreed", "Rao to call", "First point", "Second", "Star"])
        XCTAssertEqual(RecapMerge.clean(["3.5 percent growth"]), ["3.5 percent growth"])
    }

    func testDedupe() {
        XCTAssertEqual(
            RecapMerge.dedupe(["Rao to send the deck.", "rao to send the deck", "- Rao to send  the deck!", "Mehta to call"]),
            ["Rao to send the deck.", "Mehta to call"])
        XCTAssertEqual(RecapMerge.dedupe([]), [])
    }

    // MARK: Format

    func testClock() {
        XCTAssertEqual(RecapFormat.clock(0), "0:00")
        XCTAssertEqual(RecapFormat.clock(7), "0:07")
        XCTAssertEqual(RecapFormat.clock(725), "12:05")
        XCTAssertEqual(RecapFormat.clock(3723), "1:02:03")
        XCTAssertEqual(RecapFormat.clock(-5), "0:00")
    }

    func testDuration() {
        XCTAssertEqual(RecapFormat.duration(30), "Under a minute")
        XCTAssertEqual(RecapFormat.duration(42 * 60 + 10), "42 min")
        XCTAssertEqual(RecapFormat.duration(3600), "1 h")
        XCTAssertEqual(RecapFormat.duration(3900), "1 h 5 min")
    }

    func testFallbackTitle() {
        XCTAssertEqual(RecapTitle.fallback(startedAt: now, calendar: kolkata), "Morning meeting")
        XCTAssertEqual(
            RecapTitle.fallback(startedAt: makeDate(2026, 12, 15, 14, 0, calendar: kolkata), calendar: kolkata),
            "Afternoon meeting")
        XCTAssertEqual(
            RecapTitle.fallback(startedAt: makeDate(2026, 12, 15, 19, 30, calendar: kolkata), calendar: kolkata),
            "Evening meeting")
    }

    // MARK: Recap

    func testDurationAndCodableRoundTrip() throws {
        let recap = Recap(
            title: "Rao review",
            startedAt: now,
            endedAt: now.addingTimeInterval(42 * 60),
            transcript: "We met.",
            summary: ["Budget agreed"],
            actions: ["Rao to send the deck"],
            doneActions: [0],
            note: nil)
        XCTAssertEqual(recap.durationSeconds, 42 * 60)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let back = try decoder.decode(Recap.self, from: encoder.encode(recap))
        XCTAssertEqual(back, recap)
    }

    func testDecodeWithoutOptionalFields() throws {
        let json = """
            {"id":"6F1C2C3A-0000-4000-8000-000000000001","title":"T",
             "startedAt":"2026-12-15T04:50:00Z","endedAt":"2026-12-15T05:00:00Z"}
            """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let recap = try decoder.decode(Recap.self, from: Data(json.utf8))
        XCTAssertEqual(recap.transcript, "")
        XCTAssertEqual(recap.summary, [])
        XCTAssertEqual(recap.doneActions, [])
        XCTAssertNil(recap.note)
        XCTAssertEqual(recap.durationSeconds, 600)
    }

    func testExportText() {
        let recap = Recap(
            title: "Rao review",
            startedAt: now,
            endedAt: now.addingTimeInterval(42 * 60),
            transcript: "We met. Rao agreed.",
            summary: ["Budget agreed", "Next review in March"],
            actions: ["Rao to send the deck", "Call Mehta"],
            doneActions: [1])
        XCTAssertEqual(
            RecapExport.text(recap, dateLine: "Tue 15 Dec 10:20"),
            """
            Rao review
            Tue 15 Dec 10:20, 42 min

            Summary
            - Budget agreed
            - Next review in March

            Actions
            - [ ] Rao to send the deck
            - [x] Call Mehta

            Transcript
            We met. Rao agreed.
            """)
    }

    func testExportTranscriptOnly() {
        let recap = Recap(title: "Evening meeting", startedAt: now, endedAt: now.addingTimeInterval(20), transcript: "Hello.")
        XCTAssertEqual(
            RecapExport.text(recap, dateLine: "Today 10:20"),
            "Evening meeting\nToday 10:20, under a minute\n\nTranscript\nHello.")
    }

    // MARK: Phrases

    func testPhrases() {
        XCTAssertEqual(RecapPhrases.started, "Recording the meeting. Say stop meeting when you are done.")
        XCTAssertEqual(RecapPhrases.alreadyRecording, "Already recording.")
        XCTAssertEqual(RecapPhrases.notRecording, "No meeting is being recorded.")
        XCTAssertEqual(RecapPhrases.notSummarised, "Meeting saved. The transcript is kept, but I could not summarise it.")
        XCTAssertEqual(RecapPhrases.nothingHeard, "I heard nothing, so no meeting was saved.")
        XCTAssertEqual(RecapPhrases.noMicrophone, "I could not open the microphone.")
        XCTAssertEqual(RecapPhrases.stillSaving, "Still saving the last meeting.")
        XCTAssertEqual(
            RecapPhrases.summaryUnavailable,
            "The summary could not be made on this phone. The transcript is saved.")
        XCTAssertEqual(RecapPhrases.consent, "Tell everyone present that the meeting is being transcribed.")
    }

    func testSavedPhrase() {
        XCTAssertEqual(RecapPhrases.saved(points: 3, actions: 2), "Meeting saved. 3 points and 2 actions.")
        XCTAssertEqual(RecapPhrases.saved(points: 1, actions: 1), "Meeting saved. 1 point and 1 action.")
        XCTAssertEqual(RecapPhrases.saved(points: 4, actions: 0), "Meeting saved. 4 points and no actions.")
        XCTAssertEqual(RecapPhrases.saved(points: 6, actions: 11), "Meeting saved. 6 points and 11 actions.")
    }
}
