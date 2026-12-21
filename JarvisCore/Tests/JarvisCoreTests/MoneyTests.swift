import XCTest
@testable import JarvisCore

private func makeCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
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

private func draft(_ text: String) -> MoneyDraft? {
    if case .entry(let draft)? = MoneyCommand.parse(text) { return draft }
    return nil
}

final class MoneyTests: XCTestCase {
    private let kolkata = makeCalendar()
    private var now: Date { makeDate(2026, 12, 15, 10, 20, calendar: kolkata) }

    // MARK: - Amounts

    func testDigitAmounts() {
        XCTAssertEqual(MoneyRules.amount(in: "spent 450 on lunch"), 45_000)
        XCTAssertEqual(MoneyRules.amount(in: "paid 1,250 for groceries"), 125_000)
        XCTAssertEqual(MoneyRules.amount(in: "paid 1250 for groceries"), 125_000)
        XCTAssertEqual(MoneyRules.amount(in: "spent 450.50 on coffee"), 45_050)
        XCTAssertEqual(MoneyRules.amount(in: "received 1,25,000 from Mehta"), 12_500_000)
        XCTAssertEqual(MoneyRules.amount(in: "spent 2k on dinner"), 200_000)
        XCTAssertEqual(MoneyRules.amount(in: "spent 2.5k on dinner"), 250_000)
        XCTAssertEqual(MoneyRules.amount(in: "spent 2 k on dinner"), 200_000)
    }

    func testRupeeWordsAreSkipped() {
        XCTAssertEqual(MoneyRules.amount(in: "spent 450 rupees on lunch"), 45_000)
        XCTAssertEqual(MoneyRules.amount(in: "spent rs 450 on lunch"), 45_000)
        XCTAssertEqual(MoneyRules.amount(in: "spent Rs. 450 on lunch"), 45_000)
        XCTAssertEqual(MoneyRules.amount(in: "spent rs450 on lunch"), 45_000)
        XCTAssertEqual(MoneyRules.amount(in: "spent ₹450 on lunch"), 45_000)
        XCTAssertEqual(MoneyRules.amount(in: "spent ₹ 1,250 on lunch"), 125_000)
        XCTAssertEqual(MoneyRules.amount(in: "spent 450 bucks on lunch"), 45_000)
        XCTAssertEqual(MoneyRules.amount(in: "paid 450/- for lunch"), 45_000)
        XCTAssertEqual(MoneyRules.amount(in: "paid 450rs for lunch"), 45_000)
    }

    func testNumberWords() {
        XCTAssertEqual(MoneyRules.amount(in: "spent four hundred fifty on lunch"), 45_000)
        XCTAssertEqual(MoneyRules.amount(in: "spent four hundred and fifty on lunch"), 45_000)
        XCTAssertEqual(MoneyRules.amount(in: "paid two thousand five hundred for the hotel"), 250_000)
        XCTAssertEqual(MoneyRules.amount(in: "received one and a half lakh from Mehta"), 15_000_000)
        XCTAssertEqual(MoneyRules.amount(in: "received 25 thousand from Mehta"), 2_500_000)
        XCTAssertEqual(MoneyRules.amount(in: "received twenty five thousand from Mehta"), 2_500_000)
        XCTAssertEqual(MoneyRules.amount(in: "received twenty-five thousand from Mehta"), 2_500_000)
        XCTAssertEqual(MoneyRules.amount(in: "received two lakh from Mehta"), 20_000_000)
        XCTAssertEqual(MoneyRules.amount(in: "received 1.5 lakh from Mehta"), 15_000_000)
        XCTAssertEqual(MoneyRules.amount(in: "received half a lakh from Mehta"), 5_000_000)
        XCTAssertEqual(MoneyRules.amount(in: "paid a thousand for the cab"), 100_000)
        XCTAssertEqual(MoneyRules.amount(in: "received one lakh twenty thousand"), 12_000_000)
        XCTAssertEqual(MoneyRules.amount(in: "spent fifteen on tea"), 1_500)
    }

    func testClockTimesAndDatesAreNeverTheAmount() {
        XCTAssertEqual(MoneyRules.amount(in: "spent 450 on lunch at 2 pm"), 45_000)
        XCTAssertEqual(MoneyRules.amount(in: "spent 450 on lunch at 2pm"), 45_000)
        XCTAssertEqual(MoneyRules.amount(in: "spent 450 on lunch at 2"), 45_000)
        XCTAssertEqual(MoneyRules.amount(in: "spent 15 on tea at 11:30"), 1_500)
        XCTAssertEqual(MoneyRules.amount(in: "spent 450 on lunch at 2 p.m."), 45_000)
        XCTAssertEqual(MoneyRules.amount(in: "paid 1200 for petrol on 12 December"), 120_000)
        XCTAssertEqual(MoneyRules.amount(in: "paid 1200 for petrol on December 12"), 120_000)
        XCTAssertEqual(MoneyRules.amount(in: "paid 1200 for petrol on the 12th"), 120_000)
        XCTAssertEqual(MoneyRules.amount(in: "paid 1200 for petrol on 12/12/2026"), 120_000)
        XCTAssertEqual(MoneyRules.amount(in: "spent 450 on lunch with 3 friends"), 45_000)
        XCTAssertEqual(MoneyRules.amount(in: "bought 2 shirts for 1500"), 150_000)
    }

    func testSentencesWithNoAmount() {
        XCTAssertNil(MoneyRules.amount(in: "remind me to call Rao at 4 pm"))
        XCTAssertNil(MoneyRules.amount(in: "spent 3 hours on the report"))
        XCTAssertNil(MoneyRules.amount(in: "spent 2 days in Goa"))
        XCTAssertNil(MoneyRules.amount(in: "meeting on 12 December at 10:30"))
        XCTAssertNil(MoneyRules.amount(in: "spent half the day on calls"))
        XCTAssertNil(MoneyRules.amount(in: "spent a lot on lunch"))
        XCTAssertNil(MoneyRules.amount(in: ""))
    }

    func testRupeeMarkedAmountWins() {
        XCTAssertEqual(MoneyRules.amount(in: "paid ₹300 for 1000 sheets of paper"), 30_000)
    }

    func testTypedAmount() {
        XCTAssertEqual(MoneyRules.typedAmount("1,250"), 125_000)
        XCTAssertEqual(MoneyRules.typedAmount(" 450.5 "), 45_050)
        XCTAssertNil(MoneyRules.typedAmount("0"))
        XCTAssertNil(MoneyRules.typedAmount("abc"))
        XCTAssertNil(MoneyRules.typedAmount(""))
    }

    // MARK: - Categories and markers

    func testExpenseCategories() {
        XCTAssertEqual(MoneyRules.category(for: "spent 450 on lunch"), .food)
        XCTAssertEqual(MoneyRules.category(for: "paid 300 for an uber"), .travel)
        XCTAssertEqual(MoneyRules.category(for: "paid 1200 for petrol"), .fuel)
        XCTAssertEqual(MoneyRules.category(for: "bought shoes for 2000"), .shopping)
        XCTAssertEqual(MoneyRules.category(for: "paid the electricity bill 1800"), .bills)
        XCTAssertEqual(MoneyRules.category(for: "paid 15000 rent"), .rent)
        XCTAssertEqual(MoneyRules.category(for: "paid 1600 for the Figma subscription"), .software)
        XCTAssertEqual(MoneyRules.category(for: "spent 500 on stationery"), .office)
        XCTAssertEqual(MoneyRules.category(for: "paid 700 at the pharmacy"), .health)
        XCTAssertEqual(MoneyRules.category(for: "paid 4000 for the course"), .education)
        XCTAssertEqual(MoneyRules.category(for: "spent 600 on movie tickets"), .entertainment)
        XCTAssertEqual(MoneyRules.category(for: "spent 600 on something"), .other)
    }

    func testCategoryOrderResolvesOverlaps() {
        XCTAssertEqual(MoneyRules.category(for: "paid the restaurant bill 2400"), .food)
        XCTAssertEqual(MoneyRules.category(for: "paid 649 for the Netflix subscription"), .entertainment)
        XCTAssertEqual(MoneyRules.category(for: "spent 900 on office lunch"), .food)
    }

    func testIncomeCategories() {
        XCTAssertEqual(MoneyRules.category(for: "received 40000 salary", isIncome: true), .salary)
        XCTAssertEqual(MoneyRules.category(for: "received 25000 consulting fee", isIncome: true), .consulting)
        XCTAssertEqual(MoneyRules.category(for: "earned 8000 from trading", isIncome: true), .trading)
        XCTAssertEqual(MoneyRules.category(for: "received 25000 from Mehta", isIncome: true), .other)
    }

    func testBusinessMarkers() {
        XCTAssertTrue(MoneyRules.isBusiness("paid 1200 for petrol business", isIncome: false, category: .fuel))
        XCTAssertTrue(MoneyRules.isBusiness("spent 500 on lunch for work", isIncome: false, category: .food))
        XCTAssertTrue(MoneyRules.isBusiness("paid 300 for office supplies", isIncome: false, category: .office))
        XCTAssertFalse(MoneyRules.isBusiness("spent 450 on lunch", isIncome: false, category: .food))
        XCTAssertFalse(MoneyRules.isBusiness("spent 450 on office lunch personal", isIncome: false, category: .food))
        XCTAssertTrue(MoneyRules.isBusiness("received 25000 consulting", isIncome: true, category: .consulting))
        XCTAssertFalse(MoneyRules.isBusiness("received 40000 salary", isIncome: true, category: .salary))
        XCTAssertFalse(MoneyRules.isBusiness("received 25000 consulting personal", isIncome: true, category: .consulting))
    }

    // MARK: - Commands

    func testSpentOnLunch() {
        XCTAssertEqual(
            MoneyCommand.parse("spent 450 on lunch"),
            .entry(MoneyDraft(paise: 45_000, isIncome: false, isBusiness: false, category: .food, note: "lunch")))
    }

    func testSpentHeardAsSpendOrAsAClockTime() {
        let chocolate = MoneyCommand.entry(MoneyDraft(
            paise: 21_000, isIncome: false, isBusiness: false, category: .food, note: "chocolate"))
        for heard in [
            "spent 210 on chocolate", "Spend 210 on chocolate", "I spend 210 rupees on chocolate",
            "spent 2:10 on chocolate", "Spend 2:10 on chocolate.", "spent \u{20B9}2:10 on chocolate",
        ] {
            XCTAssertEqual(MoneyCommand.parse(heard), chocolate, heard)
        }
        XCTAssertEqual(draft("spent 12:50 on dinner")?.paise, 125_000)
    }

    func testPlansAndRealTimesAreNotSpending() {
        XCTAssertNil(MoneyCommand.parse("I want to spend 500 on gifts"))
        XCTAssertNil(MoneyCommand.parse("spend 500 on gifts tomorrow"))
        XCTAssertNil(MoneyCommand.parse("don't spend 500 on gifts"))
        XCTAssertNil(MoneyCommand.parse("spend 3 hours on the report"))
        XCTAssertNil(MoneyCommand.parse("spent 2:10 to 3:30 on calls"))
        XCTAssertNil(MoneyCommand.parse("spent the morning on calls at 2:10"))
    }

    func testPaidForPetrolBusiness() {
        XCTAssertEqual(
            MoneyCommand.parse("Paid 1200 for petrol business"),
            .entry(MoneyDraft(paise: 120_000, isIncome: false, isBusiness: true, category: .fuel, note: "petrol")))
    }

    func testReceivedFromMehta() {
        XCTAssertEqual(
            MoneyCommand.parse("Received 25000 from Mehta."),
            .entry(MoneyDraft(paise: 2_500_000, isIncome: true, isBusiness: false, category: .other, note: "Mehta")))
    }

    func testLunchAtTwoKeepsAmountAndTrimsNote() {
        let heard = draft("spent 450 on lunch at 2 pm")
        XCTAssertEqual(heard?.paise, 45_000)
        XCTAssertEqual(heard?.note, "lunch")
    }

    func testNoteDropsMarkersAndRupeeWords() {
        XCTAssertEqual(draft("spent 500 on lunch for work")?.note, "lunch")
        XCTAssertEqual(draft("spent 500 on lunch for work")?.isBusiness, true)
        XCTAssertEqual(draft("spent 450 rupees on lunch, personal")?.note, "lunch")
        XCTAssertEqual(draft("paid 300 for tea for office")?.note, "tea")
        XCTAssertEqual(draft("paid 649 for the Netflix subscription")?.note, "Netflix subscription")
        XCTAssertEqual(draft("spent 450 on lunch yesterday")?.note, "lunch")
        XCTAssertEqual(draft("spent 450 on the cab")?.note, "cab")
        XCTAssertEqual(draft("spent 450 on lunch on Monday")?.note, "lunch")
        XCTAssertEqual(draft("paid 1200 for petrol on 12 December")?.note, "petrol")
        XCTAssertEqual(draft("paid 1200 for petrol on the 12th")?.note, "petrol")
    }

    func testNoteFallsBackToWordsBeforeTheAmount() {
        let shoes = draft("bought shoes for 2000")
        XCTAssertEqual(shoes?.note, "shoes")
        XCTAssertEqual(shoes?.category, .shopping)
        XCTAssertEqual(draft("paid 15000 rent")?.note, "rent")
        XCTAssertEqual(draft("spent 450 today")?.note, "")
    }

    func testYesterdayMovesTheDate() {
        let heard = draft("spent 450 on lunch yesterday")
        XCTAssertEqual(heard?.dayOffset, -1)
        let entry = heard?.entry(now: now, calendar: kolkata)
        XCTAssertEqual(entry?.date, makeDate(2026, 12, 14, 10, 20, calendar: kolkata))
        XCTAssertEqual(draft("spent 450 on lunch")?.entry(now: now, calendar: kolkata).date, now)
    }

    func testIncomePhrasings() {
        XCTAssertEqual(draft("got paid 30000 for the Rao project")?.isIncome, true)
        XCTAssertEqual(draft("got paid 30000 for the Rao project")?.category, .consulting)
        XCTAssertEqual(draft("got paid 30000 for the Rao project")?.isBusiness, true)
        XCTAssertEqual(draft("Mehta paid me 25000")?.isIncome, true)
        XCTAssertEqual(draft("salary credited 40000")?.category, .salary)
        XCTAssertEqual(draft("earned 8000 from trading")?.category, .trading)
        XCTAssertEqual(draft("received one and a half lakh from Mehta")?.paise, 15_000_000)
    }

    func testNumberWordEntry() {
        let heard = draft("spent two thousand five hundred on the hotel")
        XCTAssertEqual(heard?.paise, 250_000)
        XCTAssertEqual(heard?.category, .travel)
        XCTAssertEqual(heard?.note, "hotel")
    }

    func testSetBudget() {
        XCTAssertEqual(MoneyCommand.parse("set food budget to 8000"), .setBudget(Budget(category: .food, monthlyPaise: 800_000)))
        XCTAssertEqual(MoneyCommand.parse("Set the budget for travel to 12,000 a month"), .setBudget(Budget(category: .travel, monthlyPaise: 1_200_000)))
        XCTAssertEqual(MoneyCommand.parse("change software budget to 15k"), .setBudget(Budget(category: .software, monthlyPaise: 1_500_000)))
    }

    func testMonthTotal() {
        XCTAssertEqual(MoneyCommand.parse("how much did I spend this month"), .monthTotal)
        XCTAssertEqual(MoneyCommand.parse("How much have I spent this month?"), .monthTotal)
        XCTAssertEqual(MoneyCommand.parse("what's my monthly total"), .monthTotal)
    }

    func testNearMissesReturnNil() {
        XCTAssertNil(MoneyCommand.parse("remind me to call Rao at 4 pm"))
        XCTAssertNil(MoneyCommand.parse("remind me to pay rent of 15000 tomorrow"))
        XCTAssertNil(MoneyCommand.parse("received a call from Rao at 4 pm"))
        XCTAssertNil(MoneyCommand.parse("spent 3 hours on the report"))
        XCTAssertNil(MoneyCommand.parse("spent the day with family"))
        XCTAssertNil(MoneyCommand.parse("paid the electricity bill"))
        XCTAssertNil(MoneyCommand.parse("call Mehta about the 25000 payment"))
        XCTAssertNil(MoneyCommand.parse("pay the electricity bill tomorrow at 5"))
        XCTAssertNil(MoneyCommand.parse("I haven't paid 500 to Rao yet"))
        XCTAssertNil(MoneyCommand.parse("note that the Rao family wants a review in March"))
        XCTAssertNil(MoneyCommand.parse("how much is left in my food budget"))
        XCTAssertNil(MoneyCommand.parse("set budget to 8000"))
        XCTAssertNil(MoneyCommand.parse("set food budget"))
        XCTAssertNil(MoneyCommand.parse("what's on this month"))
        XCTAssertNil(MoneyCommand.parse("meeting with Rao at 10:30"))
        XCTAssertNil(MoneyCommand.parse(""))
    }

    // MARK: - Formatting

    func testRupees() {
        XCTAssertEqual(MoneyPhrases.rupees(0), "₹0")
        XCTAssertEqual(MoneyPhrases.rupees(45_000), "₹450")
        XCTAssertEqual(MoneyPhrases.rupees(100_000), "₹1,000")
        XCTAssertEqual(MoneyPhrases.rupees(125_000), "₹1,250")
        XCTAssertEqual(MoneyPhrases.rupees(12_500_000), "₹1,25,000")
        XCTAssertEqual(MoneyPhrases.rupees(1_250_000_000), "₹1,25,00,000")
        XCTAssertEqual(MoneyPhrases.rupees(45_050), "₹450.50")
        XCTAssertEqual(MoneyPhrases.rupees(45_005), "₹450.05")
        XCTAssertEqual(MoneyPhrases.rupees(-60_000), "-₹600")
        XCTAssertEqual(MoneyPhrases.grouped(999), "999")
        XCTAssertEqual(MoneyPhrases.grouped(1_000_000), "10,00,000")
    }

    // MARK: - Sentences

    func testNotedSentences() {
        let lunch = MoneyEntry(paise: 45_000, isIncome: false, isBusiness: false, category: .food, note: "lunch", date: now)
        XCTAssertEqual(MoneyPhrases.noted(lunch), "Noted, ₹450 on lunch.")
        let petrol = MoneyEntry(paise: 120_000, isIncome: false, isBusiness: true, category: .fuel, note: "petrol", date: now)
        XCTAssertEqual(MoneyPhrases.noted(petrol), "Noted, ₹1,200 on petrol.")
        let mehta = MoneyEntry(paise: 2_500_000, isIncome: true, isBusiness: false, category: .other, note: "Mehta", date: now)
        XCTAssertEqual(MoneyPhrases.noted(mehta), "Noted, ₹25,000 received from Mehta.")
        let salary = MoneyEntry(paise: 4_000_000, isIncome: true, isBusiness: false, category: .salary, note: "", date: now)
        XCTAssertEqual(MoneyPhrases.noted(salary), "Noted, ₹40,000 received.")
        let food = MoneyEntry(paise: 45_000, isIncome: false, isBusiness: false, category: .food, note: "", date: now)
        XCTAssertEqual(MoneyPhrases.noted(food), "Noted, ₹450 on food.")
        let other = MoneyEntry(paise: 45_000, isIncome: false, isBusiness: false, category: .other, note: "", date: now)
        XCTAssertEqual(MoneyPhrases.noted(other), "Noted, ₹450 spent.")
    }

    func testBillSentence() {
        let bill = MoneyEntry(paise: 125_000, isIncome: false, isBusiness: false, category: .food, note: "Spencer's", date: now)
        XCTAssertEqual(MoneyPhrases.billNoted(bill, merchant: "Spencer's"), "Noted, ₹1,250 at Spencer's.")
        XCTAssertEqual(MoneyPhrases.billNoted(bill, merchant: nil), "Noted, ₹1,250 on Spencer's.")
    }

    func testBudgetAndTotalSentences() {
        XCTAssertEqual(MoneyPhrases.budgetSet(Budget(category: .food, monthlyPaise: 800_000)), "Food budget set to ₹8,000 a month.")
        XCTAssertEqual(MoneyPhrases.budgetRemoved(.food), "Food budget removed.")
        XCTAssertEqual(
            MoneyPhrases.monthTotal(spentPaise: 1_240_000, receivedPaise: 4_000_000),
            "This month you spent ₹12,400 and received ₹40,000.")
        XCTAssertEqual(MoneyPhrases.monthTotal(spentPaise: 1_240_000, receivedPaise: 0), "This month you spent ₹12,400.")
        XCTAssertEqual(MoneyPhrases.monthTotal(spentPaise: 0, receivedPaise: 0), "Nothing spent or received this month yet.")
    }

    func testBudgetWarnings() {
        let near = BudgetLine(category: .food, spentPaise: 680_000, budgetPaise: 800_000)
        XCTAssertEqual(MoneyPhrases.budgetWarning(near), "That takes Food to 85 percent of its budget.")
        let over = BudgetLine(category: .food, spentPaise: 860_000, budgetPaise: 800_000)
        XCTAssertEqual(MoneyPhrases.budgetWarning(over), "Food is over budget by ₹600.")
        let under = BudgetLine(category: .food, spentPaise: 600_000, budgetPaise: 800_000)
        XCTAssertNil(MoneyPhrases.budgetWarning(under))
    }

    // MARK: - Sums

    func testBudgetStatus() {
        XCTAssertEqual(MoneyMath.status(spentPaise: 790_000, budgetPaise: 1_000_000), .under)
        XCTAssertEqual(MoneyMath.status(spentPaise: 800_000, budgetPaise: 1_000_000), .near)
        XCTAssertEqual(MoneyMath.status(spentPaise: 1_000_000, budgetPaise: 1_000_000), .near)
        XCTAssertEqual(MoneyMath.status(spentPaise: 1_000_100, budgetPaise: 1_000_000), .over)
        XCTAssertEqual(MoneyMath.percent(spentPaise: 859_000, budgetPaise: 1_000_000), 85)
    }

    func testMonthSummary() {
        let entries = [
            MoneyEntry(paise: 45_000, isIncome: false, isBusiness: false, category: .food, note: "lunch",
                       date: makeDate(2026, 12, 2, 13, 0, calendar: kolkata)),
            MoneyEntry(paise: 120_000, isIncome: false, isBusiness: true, category: .fuel, note: "petrol",
                       date: makeDate(2026, 12, 10, 9, 0, calendar: kolkata)),
            MoneyEntry(paise: 30_000, isIncome: false, isBusiness: false, category: .food, note: "tea",
                       date: makeDate(2026, 12, 15, 9, 0, calendar: kolkata)),
            MoneyEntry(paise: 2_500_000, isIncome: true, isBusiness: true, category: .consulting, note: "Mehta",
                       date: makeDate(2026, 12, 1, 0, 0, calendar: kolkata)),
            // November, and the first moment of January: both outside December.
            MoneyEntry(paise: 99_000, isIncome: false, isBusiness: false, category: .food, note: "dinner",
                       date: makeDate(2026, 11, 30, 23, 59, calendar: kolkata)),
            MoneyEntry(paise: 77_000, isIncome: false, isBusiness: false, category: .food, note: "dinner",
                       date: makeDate(2027, 1, 1, 0, 0, calendar: kolkata)),
        ]
        let month = MoneyMath.month(of: now, entries: entries, calendar: kolkata)
        XCTAssertEqual(month.start, makeDate(2026, 12, 1, 0, 0, calendar: kolkata))
        XCTAssertEqual(month.spentPaise, 195_000)
        XCTAssertEqual(month.receivedPaise, 2_500_000)
        XCTAssertEqual(month.netPaise, 2_305_000)
        XCTAssertEqual(month.byCategory, [
            CategoryTotal(category: .fuel, paise: 120_000),
            CategoryTotal(category: .food, paise: 75_000),
        ])
        XCTAssertEqual(month.incomeByCategory, [CategoryTotal(category: .consulting, paise: 2_500_000)])
        XCTAssertEqual(month.entries.map(\.note), ["tea", "petrol", "lunch", "Mehta"])
        XCTAssertEqual(month.spent(on: .food), 75_000)
        XCTAssertEqual(month.spent(on: .rent), 0)

        let previous = MoneyMath.previousMonth(of: now, entries: entries, calendar: kolkata)
        XCTAssertEqual(previous.start, makeDate(2026, 11, 1, 0, 0, calendar: kolkata))
        XCTAssertEqual(previous.spentPaise, 99_000)
    }

    func testBudgetLinesMostUsedFirst() {
        let entries = [
            MoneyEntry(paise: 680_000, isIncome: false, isBusiness: false, category: .food, note: "", date: now),
            MoneyEntry(paise: 100_000, isIncome: false, isBusiness: false, category: .travel, note: "", date: now),
        ]
        let month = MoneyMath.month(of: now, entries: entries, calendar: kolkata)
        let lines = MoneyMath.budgetLines(month, budgets: [
            Budget(category: .travel, monthlyPaise: 1_200_000),
            Budget(category: .food, monthlyPaise: 800_000),
            Budget(category: .rent, monthlyPaise: 0),
        ])
        XCTAssertEqual(lines.map(\.category), [.food, .travel])
        XCTAssertEqual(lines.first?.status, .near)
        XCTAssertEqual(lines.first?.percent, 85)
    }

    func testBudgetsForHisOwnWords() {
        let chocolate = Budget(category: .other, monthlyPaise: 50_000, word: "Chocolate")
        XCTAssertEqual(MoneyCommand.parse("set chocolate budget to 500"), .setBudget(chocolate))
        XCTAssertEqual(
            MoneyCommand.parse("Set a budget of 500 rupees for chocolate every month"), .setBudget(chocolate))
        XCTAssertEqual(Budget(named: " food ", monthlyPaise: 1), Budget(category: .food, monthlyPaise: 1))
        XCTAssertNil(Budget(named: "  ", monthlyPaise: 1))

        let entries = [
            MoneyEntry(paise: 6_000, isIncome: false, isBusiness: false, category: .food, note: "chocolate", date: now),
            MoneyEntry(paise: 4_000, isIncome: false, isBusiness: false, category: .food, note: "Chocolates", date: now),
            MoneyEntry(paise: 45_000, isIncome: false, isBusiness: false, category: .food, note: "lunch", date: now),
        ]
        let month = MoneyMath.month(of: now, entries: entries, calendar: kolkata)
        XCTAssertEqual(month.byTitle.map(\.paise), [45_000, 10_000])
        XCTAssertEqual(month.byTitle.first?.title, "Lunch")
        XCTAssertEqual(month.spent(on: chocolate), 10_000)
        XCTAssertEqual(month.spent(on: Budget(category: .food, monthlyPaise: 1)), 55_000)
    }

    func testOldBudgetFilesStillLoad() throws {
        let old = Data(#"[{"category":"food","monthlyPaise":800000}]"#.utf8)
        XCTAssertEqual(
            try JSONDecoder().decode([Budget].self, from: old), [Budget(category: .food, monthlyPaise: 800_000)])
    }

    func testMonthStepping() {
        let january = MoneyMath.month(1, from: now, calendar: kolkata)
        XCTAssertEqual(january, makeDate(2027, 1, 1, 0, 0, calendar: kolkata))
        let november = MoneyMath.month(-1, from: now, calendar: kolkata)
        XCTAssertEqual(november, makeDate(2026, 11, 1, 0, 0, calendar: kolkata))
    }

    func testStoredTypesRoundTripThroughJSON() throws {
        let entry = MoneyEntry(paise: 45_050, isIncome: false, isBusiness: true, category: .software, note: "Figma", date: now)
        let data = try JSONEncoder().encode([entry])
        XCTAssertEqual(try JSONDecoder().decode([MoneyEntry].self, from: data), [entry])
        let budget = Budget(category: .food, monthlyPaise: 800_000)
        let budgetData = try JSONEncoder().encode([budget])
        XCTAssertEqual(try JSONDecoder().decode([Budget].self, from: budgetData), [budget])
    }
}
