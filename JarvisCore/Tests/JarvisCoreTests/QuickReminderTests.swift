import XCTest
@testable import JarvisCore

final class QuickReminderTests: XCTestCase {
    func testPlainReminders() {
        XCTAssertEqual(QuickReminder.title(in: "Remind me to call Prashant bhai at 12:15 PM."), "call Prashant bhai")
        XCTAssertEqual(QuickReminder.title(in: "remind me to send the proposal tomorrow at 4 p.m."), "send the proposal")
        XCTAssertEqual(QuickReminder.title(in: "remind me at 5 pm to call Rao"), "call Rao")
        XCTAssertEqual(QuickReminder.title(in: "Remind me tomorrow morning to buy 2 shirts"), "buy 2 shirts")
        XCTAssertEqual(QuickReminder.title(in: "please remind me to pay the bill on Friday"), "pay the bill")
        XCTAssertEqual(QuickReminder.title(in: "remind me to check the oven in 20 minutes"), "check the oven")
        // No time at all: Jarvis asks for it, as before.
        XCTAssertEqual(QuickReminder.title(in: "remind me to call Rao"), "call Rao")
    }

    func testUnclearSentencesGoToTheModel() {
        for text in [
            "add a meeting with Rao at 5 pm",
            "remind me to attend the meeting at 5 pm",
            "remind me to take medicine every day at 9 am",
            "remind me to buy tickets for 5 pm",
            "remind me to finish today's report",
            "remind me to call Rao at 5 pm and buy milk",
            "remind me to call Rao 10 minutes before lunch",
            "remind me about the invoice at 5 pm",
            "remind me to",
            "what is on today",
        ] {
            XCTAssertNil(QuickReminder.title(in: text), text)
        }
    }
}
