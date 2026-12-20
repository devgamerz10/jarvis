import XCTest
@testable import JarvisCore

final class ReceiptTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return calendar
    }

    private var now: Date {
        var parts = DateComponents()
        parts.year = 2026
        parts.month = 12
        parts.day = 15
        parts.hour = 10
        parts.minute = 20
        return calendar.date(from: parts)!
    }

    private func read(_ lines: [String]) -> ReceiptReading {
        Receipt.read(text: lines, now: now, calendar: calendar)
    }

    private func day(_ date: Date?) -> String? {
        guard let date else { return nil }
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(parts.year!)-\(parts.month!)-\(parts.day!)"
    }

    // MARK: - Realistic bills

    func testRestaurantWithGST() {
        let bill = read([
            "SHREE KRISHNA RESTAURANT", "Law Garden Road, Ahmedabad - 380006", "GSTIN: 24AABCS1234F1Z5",
            "Ph: 079 2640 1122", "TAX INVOICE", "Bill No: 4521  Date: 12/12/2026", "Table 7",
            "Paneer Tikka 2 x 220.00 440.00", "Butter Naan 4 x 40.00 160.00", "Sub Total 600.00",
            "CGST 2.5% 15.00", "SGST 2.5% 15.00", "Grand Total 630.00",
        ])
        XCTAssertEqual(bill.shop, "Shree Krishna Restaurant")
        XCTAssertEqual(bill.totalPaise, 63000)
        XCTAssertEqual(day(bill.date), "2026-12-12")
    }

    func testPetrolPump() {
        let bill = read([
            "Bharat Petroleum", "Sardar Patel Ring Road", "Mob 9825012345", "Date 14-12-26 Time 18:42",
            "Product: Petrol", "Rate 104.21", "Volume 9.60 L", "Amount Rs. 1,000.42", "Thank you, visit again",
        ])
        XCTAssertEqual(bill.shop, "Bharat Petroleum")
        XCTAssertEqual(bill.totalPaise, 100042)
        XCTAssertEqual(day(bill.date), "2026-12-14")
    }

    func testKiranaHandwrittenStyle() {
        let bill = read([
            "Jay Ambe Kirana Store", "Date 13/12/26", "Sugar 2kg 90", "Atta 5kg 240", "Oil 1L 165", "Total 495/-",
        ])
        XCTAssertEqual(bill.shop, "Jay Ambe Kirana Store")
        XCTAssertEqual(bill.totalPaise, 49500)
        XCTAssertEqual(day(bill.date), "2026-12-13")
    }

    func testCourier() {
        let bill = read([
            "Blue Dart Express", "Consignment Note", "AWB No 50123456789", "Date: 10 Dec 2026", "Weight 0.5 kg",
            "Freight 85.00", "Fuel surcharge 12.00", "IGST 18% 17.46", "Total Amount Rs 114.46",
        ])
        XCTAssertEqual(bill.shop, "Blue Dart Express")
        XCTAssertEqual(bill.totalPaise, 11446)
        XCTAssertEqual(day(bill.date), "2026-12-10")
    }

    func testHardwareStore() {
        let bill = read([
            "Patel Hardware & Paints", "Opp. Bus Stand, Surat", "GST No 24ABCPP5678K1Z2", "CASH MEMO",
            "No. 889  Dt. 09-Dec-26", "PVC Pipe 1 inch 6 x 145.00 870.00", "Fevicol 1kg 1 x 380.00 380.00",
            "Net Amount 1,250.00",
        ])
        XCTAssertEqual(bill.shop, "Patel Hardware & Paints")
        XCTAssertEqual(bill.totalPaise, 125000)
        XCTAssertEqual(day(bill.date), "2026-12-9")
    }

    func testPharmacy() {
        let bill = read([
            "Apollo Pharmacy", "Vastrapur, Ahmedabad", "DL No: GJ-AHD-12345", "Invoice: AP/2026/00912",
            "12/12/2026 09:15", "Dolo 650 10s 30.00", "Cetrizine 10s 25.50", "MRP Total 55.50", "Discount 5.50",
            "Net Payable 50.00",
        ])
        XCTAssertEqual(bill.shop, "Apollo Pharmacy")
        XCTAssertEqual(bill.totalPaise, 5000)
        XCTAssertEqual(day(bill.date), "2026-12-12")
    }

    func testSubTotalCgstSgstRoundOffGrandTotal() {
        let bill = read([
            "Sweet Tooth Bakery", "Sub Total 1,180.00", "CGST 9% 106.20", "SGST 9% 106.20", "Round Off -0.40",
            "Grand Total 1,392.00", "Date: 11/12/2026",
        ])
        XCTAssertEqual(bill.totalPaise, 139200)
        XCTAssertEqual(bill.shop, "Sweet Tooth Bakery")
    }

    func testOnlyOneAmount() {
        let bill = read(["Ganesh Tea Stall", "Rs 20/-"])
        XCTAssertEqual(bill.shop, "Ganesh Tea Stall")
        XCTAssertEqual(bill.totalPaise, 2000)
        XCTAssertNil(bill.date)
    }

    func testNothingUsable() {
        let bill = read(["~~~", "..", ""])
        XCTAssertNil(bill.shop)
        XCTAssertNil(bill.totalPaise)
        XCTAssertNil(bill.date)
    }

    func testEmptyInput() {
        XCTAssertEqual(read([]), ReceiptReading())
    }

    func testAmountSplitOntoNextLine() {
        let bill = read(["Om Sai Stationers", "Pens 40", "Grand Total", "Rs. 1,25,000.00"])
        XCTAssertEqual(bill.totalPaise, 12500000)
    }

    func testIndianCommaGrouping() {
        XCTAssertEqual(read(["Raj Electronics", "Total 1,25,000.00"]).totalPaise, 12500000)
    }

    func testRupeeSignAndINR() {
        XCTAssertEqual(read(["Cafe Mocha", "Total ₹ 340.00"]).totalPaise, 34000)
        XCTAssertEqual(read(["Cafe Mocha", "Total INR 340.50"]).totalPaise, 34050)
        XCTAssertEqual(read(["Cafe Mocha", "Total Rs.340"]).totalPaise, 34000)
    }

    func testLastTotalWinsOverEarlierOne() {
        let bill = read(["Mega Mart", "Total 900.00", "Discount 100.00", "Total 800.00"])
        XCTAssertEqual(bill.totalPaise, 80000)
    }

    func testGrandBeatsLaterPlainTotal() {
        let bill = read(["Mega Mart", "Grand Total 1,000.00", "Total Qty 5", "Total 1,000.00"])
        XCTAssertEqual(bill.totalPaise, 100000)
    }

    func testSubTotalNeverChosenWhenTotalExists() {
        let bill = read(["Mega Mart", "Sub Total 500.00", "GST 18% 90.00", "Total 590.00"])
        XCTAssertEqual(bill.totalPaise, 59000)
    }

    func testCashTenderedIsNotTheTotal() {
        let bill = read(["Hari Om Snacks", "Samosa 3 x 15.00 45.00", "Chai 2 x 10.00 20.00", "Total 65.00", "Cash 100.00", "Change 35.00"])
        XCTAssertEqual(bill.totalPaise, 6500)
    }

    func testNoTotalLineUsesLargestAmount() {
        let bill = read(["Hari Om Snacks", "Samosa 45.00", "Chai 20.00"])
        XCTAssertEqual(bill.totalPaise, 4500)
    }

    func testPhoneGstinPinAndHsnAreIgnored() {
        let bill = read([
            "Krishna Traders", "Plot 45, GIDC Vatva, Ahmedabad 382445", "GSTIN 24AAACK1234L1ZP",
            "Mobile 98250 12345", "HSN 8471", "Invoice No 100234", "Qty 12", "Total 2,360.00",
        ])
        XCTAssertEqual(bill.totalPaise, 236000)
        XCTAssertEqual(bill.shop, "Krishna Traders")
    }

    func testFallbackIgnoresIdsAndPins() {
        let bill = read(["Krishna Traders", "Ahmedabad 380015", "Tel 2640112233", "Bill No 0045", "Item 1 x 75.50"])
        XCTAssertEqual(bill.totalPaise, 7550)
    }

    func testQuantityNotTakenAsTotal() {
        let bill = read(["Dhokla House", "Dhokla 2 plates", "Qty 2", "Total 120.00"])
        XCTAssertEqual(bill.totalPaise, 12000)
    }

    func testAmountPayableAndBillAmount() {
        XCTAssertEqual(read(["Torrent Power", "Bill Amount 2,150.00"]).totalPaise, 215000)
        XCTAssertEqual(read(["City Gas", "Amount Payable Rs. 780.00"]).totalPaise, 78000)
    }

    // MARK: - Shop

    func testShopUsesBiggestTextWhenSizesKnown() {
        let bill = Receipt.read([
            ReceiptLine("Fresh and Tasty", height: 0.012),
            ReceiptLine("MAHAKALI SWEETS", height: 0.03),
            ReceiptLine("Total 250.00", height: 0.012),
        ], now: now, calendar: calendar)
        XCTAssertEqual(bill.shop, "Mahakali Sweets")
    }

    func testShopSkipsHeadersAndAddress() {
        let bill = read(["TAX INVOICE", "CASH MEMO", "Opp. Railway Station, Vadodara", "Ph: 0265 2345678", "New Bombay Tailors", "Total 800.00"])
        XCTAssertEqual(bill.shop, "New Bombay Tailors")
    }

    func testShopKeepsApostropheAndStripsMs() {
        XCTAssertEqual(read(["M/s DOMINO'S PIZZA", "Total 399.00"]).shop, "Domino's Pizza")
    }

    func testGujaratiShopName() {
        XCTAssertEqual(read(["શ્રી જલારામ ફરસાણ", "કુલ 250.00"]).shop, "શ્રી જલારામ ફરસાણ")
    }

    // MARK: - Date

    func testDateFormats() {
        XCTAssertEqual(day(read(["Date 05-12-2026"]).date), "2026-12-5")
        XCTAssertEqual(day(read(["05.12.26"]).date), "2026-12-5")
        XCTAssertEqual(day(read(["12 Dec 2026"]).date), "2026-12-12")
        XCTAssertEqual(day(read(["12-Dec-26"]).date), "2026-12-12")
        XCTAssertEqual(day(read(["Dec 12, 2026"]).date), "2026-12-12")
        XCTAssertEqual(day(read(["3rd November 2026"]).date), "2026-11-3")
    }

    func testDayComesFirst() {
        XCTAssertEqual(day(read(["Date: 03/04/2026"]).date), "2026-4-3")
    }

    func testFutureDateIsRejectedButTomorrowIsKept() {
        XCTAssertNil(read(["Date 20/12/2026"]).date)
        XCTAssertEqual(day(read(["Date 16/12/2026"]).date), "2026-12-16")
        XCTAssertNil(read(["Date 17/12/2026"]).date)
    }

    func testImpossibleDateIsRejected() {
        XCTAssertNil(read(["31/02/2026"]).date)
        XCTAssertNil(read(["13/13/2026"]).date)
    }

    func testDateLineBeatsOtherDates() {
        let bill = read(["Valid till 31/12/2025", "Date: 08/12/2026"])
        XCTAssertEqual(day(bill.date), "2026-12-8")
    }

    func testTimeIsNotADate() {
        XCTAssertNil(read(["Time 12:45:30"]).date)
    }
}
