import XCTest
@testable import JarvisCore

final class LiveStateTests: XCTestCase {
    func testSilenceIsAFlatLowRowOnEveryBeat() {
        for beat in 0..<4 {
            XCTAssertEqual(LiveState.bars(level: 0, beat: beat), Array(repeating: 0.16, count: 5))
        }
    }

    func testBarsStayInRangeAndChangeWithTheBeat() {
        let first = LiveState.bars(level: 5, beat: 0)
        let second = LiveState.bars(level: 5, beat: 1)
        XCTAssertEqual(first.count, LiveState.barCount)
        XCTAssertNotEqual(first, second)
        for bar in first + second + LiveState.bars(level: 1, beat: -1) {
            XCTAssertTrue((0.16...1.0001).contains(bar))
        }
    }

    func testLevelRunsFromAQuietRoomToCloseSpeech() {
        XCTAssertEqual(LiveState.level(rms: 0), 0)
        XCTAssertEqual(LiveState.level(rms: 0.001), 0)
        XCTAssertEqual(LiveState.level(rms: 1), 1)
        let speech = LiveState.level(rms: 0.03)
        XCTAssertTrue(speech > 0.4 && speech < 0.7)
    }

    func testLongSpeechKeepsItsLatestWordsAndRepliesKeepTheirStart() {
        let long = "first " + String(repeating: "word ", count: 60) + "last"
        XCTAssertTrue(LiveState.latest(long).hasSuffix("last"))
        XCTAssertTrue(LiveState.opening(long).hasPrefix("first"))
        XCTAssertEqual(LiveState.latest(long).count, LiveState.longestText)
        XCTAssertEqual(LiveState.opening(long).count, LiveState.longestText)
        XCTAssertEqual(LiveState.latest("  short "), "short")
    }

    func testTheLargestGujaratiStateFitsTheSystemLimit() throws {
        let text = LiveState.latest(String(repeating: "યાદ કરાવજે ", count: 60))
        let state = LiveState(stage: .listening, label: "Listening", text: text, time: "12:00 PM")
        XCTAssertLessThan(try JSONEncoder().encode(state).count, 4096)
    }
}
