import XCTest
@testable import JarvisCore

final class RecapVoicesTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return calendar
    }

    /// A voice that points mostly one way, with a little of a shared direction in it.
    private func voice(_ way: Int, _ wobble: Float = 0) -> [Float] {
        var voice = [Float](repeating: 0, count: 8)
        voice[way] = 1
        voice[7] = wobble
        return SpeakerGrouping.unit(voice)
    }

    /// Two-second windows, each its own stretch of speech.
    private func windows(_ ways: [Int]) -> [VoiceWindow] {
        ways.enumerated().map { index, way in
            VoiceWindow(
                piece: index, start: Double(index) * 2, end: Double(index) * 2 + 2, loudness: 0.1,
                voice: voice(way, Float(index % 3) * 0.2))
        }
    }

    func testOwnerIsZeroAndOthersCountInOrder() {
        let answers = SpeakerGrouping.answers(windows([2, 0, 1, 2, 0, 1, 2, 1]), me: voice(0))
        XCTAssertEqual(answers.map(\.speaker), [1, 0, 2, 1, 0, 2, 1, 2])
    }

    func testWithoutATaughtVoiceNobodyIsTheOwner() {
        let answers = SpeakerGrouping.answers(windows([0, 1, 0, 1, 0, 1]), me: nil)
        XCTAssertEqual(answers.map(\.speaker), [1, 2, 1, 2, 1, 2])
    }

    func testAVoiceHeardForAMomentIsNotAPerson() {
        let answers = SpeakerGrouping.answers(windows([0, 1, 1, 1, 2]), me: voice(0))
        XCTAssertEqual(Set(answers.map(\.speaker)), [0, 1])
    }

    func testALongMeetingIsGroupedFromASample() {
        let ways = (0..<300).map { ($0 * $0 + $0 / 4) % 7 % 3 }
        let whole = SpeakerGrouping.answers(windows(ways), me: voice(0))
        let sampled = SpeakerGrouping.answers(windows(ways), me: voice(0), most: 60)
        XCTAssertEqual(Set(whole.map(\.speaker)), [0, 1, 2])
        for (way, answer) in zip(ways, sampled) { XCTAssertEqual(answer.speaker == 0, way == 0) }
        XCTAssertEqual(Set(zip(ways, sampled).map { "\($0) \($1.speaker)" }).count, 3)
    }

    func testSpeechFinderSkipsQuietAndWindowsCoverThePiece() {
        var samples = [Float](repeating: 0.0005, count: 16_000 * 8)
        for index in 32_000..<96_000 { samples[index] = index % 2 == 0 ? 0.1 : -0.1 }
        var finder = SpeechFinder()
        let pieces = finder.pieces(in: samples)
        XCTAssertEqual(pieces.count, 1)
        guard let piece = pieces.first else { return }
        XCTAssertEqual(Double(piece.lowerBound), 32_000, accuracy: 800)
        XCTAssertEqual(Double(piece.upperBound), 96_000, accuracy: 800)
        let parts = SpeechFinder.windows(in: piece)
        XCTAssertGreaterThan(parts.count, 3)
        XCTAssertEqual(parts.first?.owns.lowerBound, piece.lowerBound)
        XCTAssertEqual(parts.last?.owns.upperBound, piece.upperBound)
        for (a, b) in zip(parts, parts.dropFirst()) { XCTAssertEqual(a.owns.upperBound, b.owns.lowerBound) }
    }

    func testWordsTakeTheirTimesFromTheModel() {
        let words = HeardWord.words(
            text: "ભાવ શું", tokens: [" ભા", "વ", " શું"], times: [1.5, 1.7, 2.5], offset: 9, start: 10, length: 4)
        XCTAssertEqual(words.map(\.text), ["ભાવ", "શું"])
        XCTAssertEqual(words[0].at, 10.6, accuracy: 0.001)
        XCTAssertEqual(words[1].at, 11.5, accuracy: 0.001)
    }

    func testWordsAreSpreadWhenTimesDoNotFit() {
        let words = HeardWord.words(text: "one two", tokens: [], times: [], offset: 9, start: 10, length: 4)
        XCTAssertEqual(words, [HeardWord(text: "one", at: 11), HeardWord(text: "two", at: 13)])
    }

    private func meeting() -> Recap {
        let voices = RecapVoices.make(
            windows: windows([0, 1, 0, 1, 1]),
            words: [
                HeardWord(text: "a", at: 0.5), HeardWord(text: "b", at: 1), HeardWord(text: "c", at: 2.5),
                HeardWord(text: "d", at: 4.5), HeardWord(text: "e", at: 7.8), HeardWord(text: "f", at: 8.2),
            ],
            me: voice(0))
        return Recap(
            title: "Meeting", startedAt: Date(timeIntervalSince1970: 0), endedAt: Date(timeIntervalSince1970: 10),
            transcript: "a b c d e f", speakers: voices?.speakers ?? [], lines: voices?.lines ?? [],
            sound: voices?.sound ?? [])
    }

    private func labels(_ recap: Recap) -> [String] {
        recap.lines.map { recap.speaker($0.speaker).label }
    }

    func testLinesFollowTheVoices() {
        let recap = meeting()
        XCTAssertEqual(recap.lines.map(\.text), ["a b", "c", "d", "e f"])
        XCTAssertEqual(labels(recap), ["You", "Person 1", "You", "Person 1"])
        XCTAssertTrue(recap.lines.allSatisfy(\.sure))
        XCTAssertEqual(recap.people.map(\.seconds), [4, 6])
        XCTAssertEqual(recap.sound.count, RecapVoices.bars)
        XCTAssertEqual(recap.sound.first?.speaker, 0)
        XCTAssertEqual(recap.sound.last?.speaker, 1)
    }

    func testAVoiceBetweenTwoPeopleIsMarkedUnsure() {
        var heard = windows([0, 1, 0, 1, 0, 1])
        var between = voice(0)
        between[1] = 0.95
        heard.append(VoiceWindow(piece: 9, start: 12, end: 14, loudness: 0.1, voice: SpeakerGrouping.unit(between)))
        let voices = RecapVoices.make(
            windows: heard, words: [HeardWord(text: "a", at: 1), HeardWord(text: "b", at: 13)], me: voice(0))
        XCTAssertEqual(voices?.lines.map(\.sure), [true, false])
    }

    func testNamingAVoiceNamesAllItsLines() {
        let recap = meeting().naming(speaker: 1, as: .named(" Rao "))
        XCTAssertEqual(labels(recap), ["You", "Rao", "You", "Rao"])
        XCTAssertEqual(recap.naming(speaker: 1, as: .named("  ")), recap)
    }

    func testNamingOneLineLeavesTheRest() {
        let recap = meeting().naming(speaker: 1, as: .named("Rao")).naming(line: 3, as: .named("Mehta"))
        XCTAssertEqual(labels(recap), ["You", "Rao", "You", "Mehta"])
        let back = recap.naming(line: 3, as: .named("rao"))
        XCTAssertEqual(back.lines[3].speaker, 1)
        XCTAssertEqual(back.people.first { $0.speaker.name == "Rao" }?.seconds ?? 0, 6, accuracy: 0.001)
    }

    func testTwoVoicesWithOneNameAreOnePerson() {
        var recap = meeting()
        recap.speakers.append(RecapSpeaker(id: 2, seconds: 5))
        recap = recap.naming(speaker: 1, as: .named("Rao")).naming(speaker: 2, as: .named("rao"))
        XCTAssertEqual(recap.people.count, 2)
        XCTAssertEqual(recap.people.last?.seconds, 11)
    }

    func testOldMeetingsStillOpenAndNewOnesSurviveSaving() throws {
        let old = #"{"id":"6F9619FF-8B86-D011-B42D-00CF4FC964FF","title":"T","startedAt":0,"endedAt":60}"#
        XCTAssertFalse(try JSONDecoder().decode(Recap.self, from: Data(old.utf8)).hasVoices)
        var recap = meeting()
        recap.promises = [RecapPromise(line: 1, text: "Pay", when: "on Monday")]
        XCTAssertEqual(try JSONDecoder().decode(Recap.self, from: JSONEncoder().encode(recap)), recap)
    }

    func testPromisesTakeWhoAndWhenFromTheLine() {
        // A Tuesday.
        let ended = calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 12))!
        let recap = Recap(
            title: "T", startedAt: ended.addingTimeInterval(-600), endedAt: ended, transcript: "",
            speakers: [RecapSpeaker(id: 0, isMe: true), RecapSpeaker(id: 1)],
            lines: [
                RecapLine(id: 0, speaker: 0, start: 0, end: 2, text: "શુક્રવારે સેમ્પલ મોકલી દઈશ"),
                RecapLine(id: 1, speaker: 1, start: 3, end: 5, text: "પંદર હજાર આપી દઈશ"),
            ])
        let found = Promises.read(
            ["0: Send samples.\n- 1: Pay 15,000\n9: Nothing\nNone"], recap: recap, calendar: calendar)
        XCTAssertEqual(found.map(\.text), ["Send samples", "Pay 15,000"])
        XCTAssertEqual(found.map(\.when), ["on Friday", nil])
        XCTAssertEqual(found.map { recap.speaker(of: $0)?.label }, ["You", "Person 1"])
        let due = found[0].due(meetingEnded: ended, now: ended, calendar: calendar)
        XCTAssertEqual(calendar.component(.day, from: due), 25)
        XCTAssertEqual(calendar.component(.hour, from: due), 10)
        XCTAssertEqual(Promises.prompts(for: recap).count, 1)
        XCTAssertEqual(Promises.prompts(for: recap, maxCharacters: 10).count, 2)
    }
}
