import XCTest
@testable import JarvisCore

final class WordFixesTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_000)

    private func fix(_ heard: String, _ meant: String) -> WordFix {
        WordFix(heard: heard, meant: meant, addedAt: now)
    }

    func testWholeWordsOnlyAndPunctuationStays() {
        let fixes = [fix("rau", "Rao")]
        XCTAssertEqual(WordFixes.apply(fixes, to: "Call Rau, then  RAU's office."), "Call Rao, then  Rao's office.")
        XCTAssertEqual(WordFixes.apply(fixes, to: "The raucous trauma"), "The raucous trauma")
        XCTAssertEqual(WordFixes.apply([], to: "rau"), "rau")
    }

    func testGujaratiEndingsAreKept() {
        let fixes = [fix("દેસિગ્નર", "ડિઝાઇનર")]
        XCTAssertEqual(WordFixes.apply(fixes, to: "દેસિગ્નરને કાલે ફોન"), "ડિઝાઇનરને કાલે ફોન")
        XCTAssertEqual(WordFixes.apply(fixes, to: "દેસિગ્નર, આવ્યા."), "ડિઝાઇનર, આવ્યા.")
        XCTAssertEqual(WordFixes.apply(fixes, to: "દેસિગ્નરનું કામ"), "ડિઝાઇનરનું કામ")
    }

    func testNumbersDaysAndCommandWordsAreNeverRemembered() {
        for word in ["50000", "પચાસ", "હજાર", "fifty", "Tomorrow", "કાલે", "remind", "ના", "5:30"] {
            XCTAssertFalse(WordFixes.canRemember(word), word)
            XCTAssertEqual(WordFixes.learned(word, meant: "Rao", at: now, into: []), [], word)
        }
        XCTAssertTrue(WordFixes.canRemember("દેસિગ્નર"))
        XCTAssertTrue(WordFixes.canRemember("Mehtaa"))
    }

    func testCorrectingACorrectionChangesTheOldOne() {
        var fixes = WordFixes.learned("rau", meant: "Raw", at: now, into: [])
        fixes = WordFixes.learned("Raw", meant: "Rao", at: now, into: fixes)
        XCTAssertEqual(WordFixes.apply(fixes, to: "rau and raw"), "Rao and Rao")
        fixes = WordFixes.learned("rau", meant: "Rahul", at: now, into: fixes)
        XCTAssertEqual(fixes.filter { $0.heard == "rau" }.map(\.meant), ["Rahul"])
    }

    func testSuggestsNamesThatLookAlike() {
        let names = ["Dharmesh Patel", "Kiran Shah"]
        XCTAssertEqual(WordFixes.suggestions(for: "Dharmes", names: names), ["Dharmesh"])
        XCTAssertEqual(WordFixes.suggestions(for: "lunch", names: names), [])
    }

    func testARecapIsFixedEverywhere() {
        let recap = Recap(
            title: "Rau visit", startedAt: now, endedAt: now, transcript: "Rau came. Rau left.",
            summary: ["Rau agreed"], actions: ["Call Rau"]).fixing("Rau", to: "Rao")
        XCTAssertEqual(recap.title, "Rao visit")
        XCTAssertEqual(recap.transcript, "Rao came. Rao left.")
        XCTAssertEqual(recap.summary, ["Rao agreed"])
        XCTAssertEqual(recap.actions, ["Call Rao"])
    }
}
