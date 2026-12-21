import XCTest
@testable import JarvisCore

final class SpokenCorrectionTests: XCTestCase {
    func testTheLaterTimeOrDayWins() {
        let cases = [
            ("remind me tomorrow 4 pm for medicine sorry 5 pm", "remind me tomorrow 5 pm for medicine"),
            ("Remind me tomorrow at 4 PM for medicine. Sorry, 5 PM.", "Remind me tomorrow at 5 PM for medicine"),
            ("remind me tomorrow 4 pm sorry 5 pm for medicine", "remind me tomorrow 5 pm for medicine"),
            ("remind me tomorrow 4 pm for medicine sorry 5", "remind me tomorrow 5 pm for medicine"),
            ("meeting with Rao Monday at 4:30 pm no wait make it 5:15 pm", "meeting with Rao Monday at 5:15 pm"),
            ("meeting with Rao on Monday at 4 pm sorry Tuesday", "meeting with Rao on Tuesday at 4 pm"),
            ("remind me tomorrow 4 pm sorry 5 pm sorry 6 pm", "remind me tomorrow 6 pm"),
            ("meeting on Monday at 4 pm i mean Friday at 5 pm", "meeting on Friday at 5 pm"),
        ]
        for (said, meant) in cases { XCTAssertEqual(SpokenCorrection.settled(said), meant, said) }
    }

    func testOtherSentencesStayAsSaid() {
        let same = [
            "remind me to say sorry to Rao at 5 pm",
            "remind me at 4 pm to say sorry to 5 people",
            "remind me tomorrow at 4 pm to actually call Rao",
            "remind me tomorrow at 4 pm for medicine",
        ]
        for text in same { XCTAssertEqual(SpokenCorrection.settled(text), text) }
    }

    func testGujarati() {
        let meant = Gujarati.parse("મને કાલે સાંજે પાંચ વાગ્યે દવા લેવાનું યાદ કરાવજે")
        XCTAssertNotNil(meant)
        XCTAssertEqual(Gujarati.parse("મને કાલે સાંજે ચાર વાગ્યે દવા લેવાનું યાદ કરાવજે સોરી પાંચ વાગ્યે"), meant)
        XCTAssertEqual(Gujarati.parse("મને કાલે સાંજે ચાર વાગ્યે સોરી પાંચ વાગ્યે દવા લેવાનું યાદ કરાવજે"), meant)
        XCTAssertEqual(Gujarati.parse("મને આજે સાંજે પાંચ વાગ્યે ના ના કાલે દવા લેવાનું યાદ કરાવજે"), meant)
    }
}
