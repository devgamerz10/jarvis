import XCTest
@testable import JarvisCore

final class ConfirmationTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }
    private let now = Date(timeIntervalSince1970: 1_000_000)

    private func ask(_ sentence: String, gujarati: Bool = false) -> Confirmation? {
        guard case .entry(let draft)? = MoneyCommand.parse(sentence) else { return nil }
        return .money(draft.entry(now: now, calendar: calendar), now: now, calendar: calendar, gujarati: gujarati)
    }

    func testMoneyReceived() {
        let card = ask("received 50000 from Rao")
        XCTAssertEqual(card?.headline, "₹50,000")
        XCTAssertEqual(card?.line, "received from Rao")
        XCTAssertEqual(card?.extra, "")
        XCTAssertEqual(card?.question, "₹50,000 received from Rao. Right?")
    }

    func testMoneySpentSaysWhoseAndWhichDay() {
        let today = MoneyEntry(
            paise: 45_000, isIncome: false, isBusiness: false, category: .food, note: "lunch", date: now)
        XCTAssertEqual(
            Confirmation.money(today, now: now, calendar: calendar, gujarati: false).question,
            "₹450 spent on lunch. Right?")
        let yesterday = MoneyEntry(
            paise: 45_000, isIncome: false, isBusiness: true, category: .food, note: "",
            date: now.addingTimeInterval(-86_400))
        let card = Confirmation.money(yesterday, now: now, calendar: calendar, gujarati: false)
        XCTAssertEqual(card.extra, "Business, Yesterday")
        XCTAssertEqual(card.question, "₹450 spent on food, business, yesterday. Right?")
    }

    func testGujaratiQuestions() {
        XCTAssertEqual(
            ask("received 50000 from Rao", gujarati: true)?.question, "Rao પાસેથી પચાસ હજાર રૂપિયા આવ્યા. બરાબર છે?")
        XCTAssertEqual(Confirmation.call("Rao", phone: "1", gujarati: true).question, "Rao ને ફોન કરું?")
        XCTAssertNotNil(Gujarati.fixed(Confirmation.notSaved))
    }

    func testYesAndNo() {
        for text in ["Yes.", "yeah that's right", "Haan", "હા", "હા, બરાબર છે", "Okay", "યસ"] {
            XCTAssertEqual(YesNo.read(text), true, text)
        }
        for text in ["No", "not right", "ના", "ના બરાબર નથી", "Don\u{2019}t", "cancel it", "yes no", "no it was 15000"] {
            XCTAssertEqual(YesNo.read(text), false, text)
        }
        for text in ["", "hmm", "yes 15000", "right after lunch remind me to call"] {
            XCTAssertNil(YesNo.read(text), text)
        }
    }
}
