import XCTest
@testable import JarvisCore

final class RelativeTimeTests: XCTestCase {
    func testWordNumbers() {
        XCTAssertEqual(RelativeTime.minutes(in: "Remind me to call the client in two minutes."), 2)
        XCTAssertEqual(RelativeTime.minutes(in: "remind me in twenty five minutes"), 25)
        XCTAssertEqual(RelativeTime.minutes(in: "remind me in twenty-five minutes"), 25)
        XCTAssertEqual(RelativeTime.minutes(in: "in ten mins check the oven"), 10)
        XCTAssertEqual(RelativeTime.minutes(in: "in three hours"), 180)
    }

    func testDigitsAndPhrases() {
        XCTAssertEqual(RelativeTime.minutes(in: "in 2 minutes"), 2)
        XCTAssertEqual(RelativeTime.minutes(in: "in 45 min"), 45)
        XCTAssertEqual(RelativeTime.minutes(in: "in an hour"), 60)
        XCTAssertEqual(RelativeTime.minutes(in: "in half an hour"), 30)
        XCTAssertEqual(RelativeTime.minutes(in: "in an hour and a half"), 90)
        XCTAssertEqual(RelativeTime.minutes(in: "in two and a half hours"), 150)
        XCTAssertEqual(RelativeTime.minutes(in: "in a couple of hours"), 120)
        XCTAssertEqual(RelativeTime.minutes(in: "in 1.5 hours"), 90)
    }

    func testNotCountedTimes() {
        XCTAssertNil(RelativeTime.minutes(in: "call the client at 4 pm"))
        XCTAssertNil(RelativeTime.minutes(in: "meeting in the afternoon"))
        XCTAssertNil(RelativeTime.minutes(in: "in two days"))
    }

    func testTimeCheckSeesWordForms() {
        XCTAssertTrue(TimeCheck.namesTime("remind me to call the client in two minutes"))
        XCTAssertTrue(TimeCheck.isRelative("in fifteen minutes"))
    }
}
