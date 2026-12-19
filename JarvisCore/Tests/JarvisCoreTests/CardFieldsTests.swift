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

final class CardFieldsTests: XCTestCase {
    private let kolkata = makeCalendar("Asia/Kolkata")

    // MARK: Commands

    func testParseCard() {
        XCTAssertEqual(CaptureCommand.parse("scan card"), .card)
        XCTAssertEqual(CaptureCommand.parse("Scan this business card"), .card)
        XCTAssertEqual(CaptureCommand.parse("scan a visiting card"), .card)
        XCTAssertEqual(CaptureCommand.parse("Jarvis, scan the card please."), .card)
    }

    func testParseBill() {
        XCTAssertEqual(CaptureCommand.parse("scan bill"), .bill)
        XCTAssertEqual(CaptureCommand.parse("Scan receipt"), .bill)
        XCTAssertEqual(CaptureCommand.parse("scan this receipt"), .bill)
        XCTAssertEqual(CaptureCommand.parse("SCAN THE BILL"), .bill)
    }

    func testParsePhotoNote() {
        XCTAssertEqual(CaptureCommand.parse("photo note"), .photoNote)
        XCTAssertEqual(CaptureCommand.parse("Photo note."), .photoNote)
        XCTAssertEqual(CaptureCommand.parse("take a photo note"), .photoNote)
        XCTAssertEqual(CaptureCommand.parse("new photo note"), .photoNote)
    }

    func testParseNearMissesReturnNil() {
        XCTAssertNil(CaptureCommand.parse("remind me to call Rao at 4 pm"))
        XCTAssertNil(CaptureCommand.parse("remind me to scan the bill tomorrow"))
        XCTAssertNil(CaptureCommand.parse("scan the bill tomorrow"))
        XCTAssertNil(CaptureCommand.parse("scan credit card"))
        XCTAssertNil(CaptureCommand.parse("note that the photo is on my desk"))
        XCTAssertNil(CaptureCommand.parse("photo note of the whiteboard"))
        XCTAssertNil(CaptureCommand.parse("photo"))
        XCTAssertNil(CaptureCommand.parse("scan"))
        XCTAssertNil(CaptureCommand.parse("spent 450 on lunch"))
        XCTAssertNil(CaptureCommand.parse("add client Rao"))
        XCTAssertNil(CaptureCommand.parse(""))
    }

    // MARK: Card fields

    func testFromLinesSortsAFullCard() {
        let lines = [
            "NORTHLIGHT TEXTILES PVT LTD",
            "Anika Shah",
            "Purchase Head",
            "+91 98200 12345",
            "anika@northlight.in",
            "www.northlight.in",
            "12 Mill Road, Lower Parel, Mumbai 400013",
        ]
        let fields = CardFields.fromLines(
            lines,
            phones: ["+91 98200 12345"],
            emails: ["anika@northlight.in"],
            urls: ["www.northlight.in"])
        XCTAssertEqual(fields, CardFields(
            name: "Anika Shah",
            company: "NORTHLIGHT TEXTILES PVT LTD",
            title: "Purchase Head",
            phones: ["+91 98200 12345"],
            emails: ["anika@northlight.in"],
            website: "www.northlight.in",
            address: "12 Mill Road, Lower Parel, Mumbai 400013"))
    }

    func testAddressJoinsItsLinesAndSkipsPhonesAndTheCompany() {
        let lines = [
            "Shah Estate Agency Pvt Ltd",
            "Kiran Shah",
            "Mob: 98250 12345",
            "0261 2345678 / 2345679",
            "204, Silver Plaza, Opp. Bus Station,",
            "Ring Road, Surat - 395 002",
            "kiran@shah.in",
        ]
        XCTAssertEqual(
            CardFields.address(in: lines, phones: ["98250 12345"], emails: ["kiran@shah.in"], urls: []),
            "204, Silver Plaza, Opp. Bus Station, Ring Road, Surat - 395 002")
    }

    func testTheBackFillsWhatTheFrontLacks() {
        let front = CardFields(name: "Kiran Shah", company: "Shah Exports", phones: ["98250 12345"], emails: ["kiran@shah.in"])
        let back = CardFields(
            name: "Someone Else", title: "Director", phones: ["98250 12345", "0261 234567"],
            emails: ["KIRAN@shah.in"], address: "Ring Road, Surat 395002")
        XCTAssertEqual(front.adding(back: back), CardFields(
            name: "Kiran Shah", company: "Shah Exports", title: "Director",
            phones: ["98250 12345", "0261 234567"], emails: ["kiran@shah.in"],
            address: "Ring Road, Surat 395002"))
    }

    func testTidyingACardPrintedInCapitalsWithASplitLogo() {
        let lines = [
            "DHARMESH SADADIWALA", "+91 9925233666 / +91 8758733666", "amishaconsultancy76@gmail.com",
            "AMISHA", "CONSULTANCY", "Cover Your Life Journey...", "\u{2022} G-15, Raj Victoria, New Pal Road, Surat.",
        ]
        let read = CardFields(
            name: "DHARMESH SADADIWALA", company: "CONSULTANCY", title: "Cover Your Life Journey...",
            phones: ["+91 9925233666"], address: "\u{2022} G-15, Raj Victoria, New Pal Road, Surat.")
        let tidy = read.tidied(lines: lines)
        XCTAssertEqual(tidy.name, "Dharmesh Sadadiwala")
        XCTAssertEqual(tidy.company, "Amisha Consultancy")
        XCTAssertNil(tidy.title)
        XCTAssertEqual(tidy.address, "G-15, Raj Victoria, New Pal Road, Surat.")
    }

    func testTidyingLeavesAnOrdinaryCardAlone() {
        let read = CardFields(name: "Kiran Shah", company: "Shah Exports LLP", title: "Managing Director")
        XCTAssertEqual(read.tidied(lines: ["Kiran Shah", "Managing Director", "Shah Exports LLP"]), read)
        XCTAssertEqual(CardFields.normalCase("SHAH EXPORTS LLP"), "Shah Exports LLP")
    }

    func testNoAddressOnACardWithoutOne() {
        let lines = ["Anika Shah", "Purchase Head", "Northlight Textiles", "+91 98200 12345"]
        XCTAssertNil(CardFields.address(in: lines, phones: ["+91 98200 12345"], emails: [], urls: []))
    }

    func testFromLinesTitleThatNamesACompany() {
        let lines = ["Rao Capital", "Ravi Rao", "Partner, Rao & Associates"]
        let fields = CardFields.fromLines(lines, phones: [], emails: [], urls: [])
        XCTAssertEqual(fields.company, "Rao Capital")
        XCTAssertEqual(fields.title, "Partner, Rao & Associates")
        XCTAssertEqual(fields.name, "Ravi Rao")
        XCTAssertNil(fields.website)
    }

    func testFromLinesNameOnly() {
        let fields = CardFields.fromLines(["  Rahul Mehta ", "Mumbai"], phones: [], emails: [], urls: [])
        XCTAssertEqual(fields, CardFields(name: "Rahul Mehta"))
    }

    func testFromLinesEmpty() {
        let fields = CardFields.fromLines([], phones: [], emails: [], urls: [])
        XCTAssertTrue(fields.isEmpty)
        XCTAssertFalse(CardFields(phones: ["98200 12345"]).isEmpty)
    }

    func testPickAcceptsOnlyARecognisedLine() {
        let lines = ["Anika Shah", "Purchase Head"]
        XCTAssertEqual(CardFields.pick(" anika  shah ", from: lines), "Anika Shah")
        XCTAssertEqual(CardFields.pick("Purchase Head", from: lines), "Purchase Head")
        XCTAssertNil(CardFields.pick("Anika", from: lines))
        XCTAssertNil(CardFields.pick("Anika Shah, Purchase Head", from: lines))
        XCTAssertNil(CardFields.pick("", from: lines))
    }

    func testCardFieldsRoundTripThroughJSON() throws {
        let fields = CardFields(name: "Anika Shah", company: "Northlight", title: nil, phones: ["1"], emails: [], website: "x.in")
        let data = try JSONEncoder().encode(fields)
        XCTAssertEqual(try JSONDecoder().decode(CardFields.self, from: data), fields)
    }

    // MARK: Bill amounts

    func testAmountsReadDigitsCommasAndPaise() {
        XCTAssertEqual(BillRules.amounts(in: "Total 1,250.00"), [125000])
        XCTAssertEqual(BillRules.amounts(in: "Rs.450"), [45000])
        XCTAssertEqual(BillRules.amounts(in: "INR 1,25,000.50"), [12500050])
        XCTAssertEqual(BillRules.amounts(in: "₹ 99.5"), [9950])
        XCTAssertEqual(BillRules.amounts(in: "Coffee x2 240.00"), [24000])
        XCTAssertEqual(BillRules.amounts(in: "CGST 9% 22.50"), [2250])
        XCTAssertEqual(BillRules.amounts(in: "Paid 1250/-"), [125000])
    }

    func testAmountsSkipDatesTimesAndCodes() {
        XCTAssertEqual(BillRules.amounts(in: "Date: 15/12/2026 10:20"), [])
        XCTAssertEqual(BillRules.amounts(in: "15-12-2026"), [])
        XCTAssertEqual(BillRules.amounts(in: "15.12.2026"), [])
        XCTAssertEqual(BillRules.amounts(in: "GSTIN 27AAPFU0939F1Z5"), [])
        XCTAssertEqual(BillRules.amounts(in: "Call +91 9820012345"), [])
        XCTAssertEqual(BillRules.amounts(in: "Rice 5kg"), [])
    }

    func testAmountTakesTheLastOnTheLine() {
        XCTAssertEqual(BillRules.amount(in: "Total 3 450.00"), 45000)
        XCTAssertNil(BillRules.amount(in: "Thank you"))
        XCTAssertNil(BillRules.amount(in: "Total 0.00"))
    }

    // MARK: Bill total

    func testTotalPrefersGrandTotal() {
        let lines = [
            "Cafe Mocha",
            "Coffee 2 240.00",
            "Sandwich 1 180.00",
            "Sub Total 420.00",
            "CGST 2.5% 10.50",
            "SGST 2.5% 10.50",
            "Grand Total 441.00",
            "Thank you",
        ]
        XCTAssertEqual(BillRules.total(in: lines), 44100)
    }

    func testTotalReadsTheAmountOnTheNextLine() {
        XCTAssertEqual(BillRules.total(in: ["Cafe Mocha", "Total", "1,250.00"]), 125000)
    }

    func testNetPayableBeatsTotal() {
        XCTAssertEqual(BillRules.total(in: ["Total 500.00", "Discount 50.00", "Net Payable 450.00"]), 45000)
        XCTAssertEqual(BillRules.total(in: ["Amount due: Rs. 780"]), 78000)
    }

    func testTotalSkipsQuantityAndSubtotalLines() {
        XCTAssertEqual(BillRules.total(in: ["Total Qty 3", "Total 640.00"]), 64000)
        XCTAssertEqual(BillRules.total(in: ["Sub Total 300.00", "Paid 320.00"]), 32000)
    }

    func testTotalFallsBackToTheLargestAmount() {
        let lines = ["Sharma Stores", "Ph: 98200 12345", "Rice 5kg 450.00", "Oil 210.00"]
        XCTAssertEqual(BillRules.total(in: lines), 45000)
        XCTAssertNil(BillRules.total(in: []))
        XCTAssertNil(BillRules.total(in: ["Thank you"]))
    }

    // MARK: Merchant

    func testMerchantSkipsHeadings() {
        XCTAssertEqual(BillRules.merchant(in: ["TAX INVOICE", "Cafe Mocha", "GSTIN 27AAPFU0939F1Z5"]), "Cafe Mocha")
        XCTAssertEqual(BillRules.merchant(in: ["Welcome to Sharma Stores", "Rice 450.00"]), "Sharma Stores")
        XCTAssertEqual(BillRules.merchant(in: ["  ", "15/12/2026", "Hotel Sagar"]), "Hotel Sagar")
        XCTAssertNil(BillRules.merchant(in: ["15/12/2026", "1,250.00"]))
    }

    // MARK: Rupees

    func testRupeesUseIndianGrouping() {
        XCTAssertEqual(BillRules.rupees(125000), "₹1,250")
        XCTAssertEqual(BillRules.rupees(12500050), "₹1,25,000.50")
        XCTAssertEqual(BillRules.rupees(1250000000), "₹1,25,00,000")
        XCTAssertEqual(BillRules.rupees(99900), "₹999")
        XCTAssertEqual(BillRules.rupees(5), "₹0.05")
        XCTAssertEqual(BillRules.rupees(0), "₹0")
        XCTAssertEqual(BillRules.rupees(125000, symbol: false), "1,250")
    }

    // MARK: Spoken sentences

    func testSpokenSentences() {
        XCTAssertEqual(CapturePhrases.opening(.card), "Opening the camera for the card.")
        XCTAssertEqual(CapturePhrases.opening(.bill), "Opening the camera for the bill.")
        XCTAssertEqual(CapturePhrases.opening(.photoNote), "Opening the camera for a photo note.")
        XCTAssertEqual(CapturePhrases.cardSaved(name: "Anika Shah"), "Saved the card for Anika Shah.")
        XCTAssertEqual(CapturePhrases.cardSaved(name: nil), "Saved the card.")
        XCTAssertEqual(CapturePhrases.cardSaved(name: "  "), "Saved the card.")
        XCTAssertEqual(CapturePhrases.billSaved(paise: 44100, merchant: "Cafe Mocha"), "Saved a bill of ₹441 from Cafe Mocha.")
        XCTAssertEqual(CapturePhrases.billSaved(paise: 125050, merchant: nil), "Saved a bill of ₹1,250.50.")
        XCTAssertEqual(CapturePhrases.photoNoteSaved, "Saved the photo note.")
        XCTAssertEqual(CapturePhrases.nothingRead, "I could not read any text in that photo.")
    }

    func testFixedNowIsATuesday() {
        // The shared test clock: Tue 15 Dec 2026 10:20 in Kolkata.
        let now = makeDate(2026, 12, 15, 10, 20, calendar: kolkata)
        XCTAssertEqual(kolkata.component(.weekday, from: now), 3)
    }
}
