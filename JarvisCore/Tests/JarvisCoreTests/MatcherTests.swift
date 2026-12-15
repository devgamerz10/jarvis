import XCTest
@testable import JarvisCore

private let calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Asia/Kolkata")!
    return c
}()

private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    var parts = DateComponents()
    parts.year = 2026
    parts.month = 12
    parts.day = day
    parts.hour = hour
    parts.minute = minute
    return calendar.date(from: parts)!
}

private func item(_ title: String, due: Date? = nil) -> Item {
    Item(kind: .reminder, title: title, due: due, createdAt: date(15, 10, 20))
}

final class MatcherTests: XCTestCase {
    func testMostSharedWordsWins() {
        let call = item("Call the client")
        let lunch = item("Client lunch")
        let result = Matcher.match("client call", in: [call, lunch])
        XCTAssertEqual(result, [call])
    }

    func testTiesReturnAllTied() {
        let a = item("Client call")
        let b = item("Client lunch")
        let result = Matcher.match("client", in: [a, b])
        XCTAssertEqual(result, [a, b])
    }

    func testIgnoredWordsDoNotMatch() {
        let a = item("Call the dentist")
        XCTAssertTrue(Matcher.match("the reminder to my meeting", in: [a]).isEmpty)
    }

    func testCaseIsIgnored() {
        let a = item("PAY RENT")
        XCTAssertEqual(Matcher.match("pay rent", in: [a]), [a])
    }

    func testNoSharedWordReturnsNothing() {
        XCTAssertTrue(Matcher.match("dentist", in: [item("Client call")]).isEmpty)
        XCTAssertTrue(Matcher.match("", in: [item("Client call")]).isEmpty)
    }
}
