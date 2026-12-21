import Foundation

// MARK: - Stored types

public enum MoneyCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case food, travel, fuel, shopping, bills, rent, software, office, health, education, entertainment
    case salary, consulting, trading
    case other

    public var id: String { rawValue }

    /// "Food", "Entertainment".
    public var name: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

    public static let expenseCategories: [MoneyCategory] = [
        .food, .travel, .fuel, .shopping, .bills, .rent, .software, .office,
        .health, .education, .entertainment, .other,
    ]
    public static let incomeCategories: [MoneyCategory] = [.salary, .consulting, .trading, .other]
}

public struct MoneyEntry: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var paise: Int
    public var isIncome: Bool
    public var isBusiness: Bool
    public var category: MoneyCategory
    public var note: String
    public var date: Date

    public init(
        id: UUID = UUID(),
        paise: Int,
        isIncome: Bool,
        isBusiness: Bool,
        category: MoneyCategory,
        note: String,
        date: Date
    ) {
        self.id = id
        self.paise = paise
        self.isIncome = isIncome
        self.isBusiness = isBusiness
        self.category = category
        self.note = note
        self.date = date
    }
}

extension MoneyEntry {
    /// What he called it: "Chocolate". Entries with no words show their category.
    public var title: String {
        let words = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !words.isEmpty { return MoneyWords.capitalized(words) }
        if category != .other { return category.name }
        return isIncome ? "Income" : "Expense"
    }
}

/// Comparing the words of entries and budgets: "Chocolates" is "chocolate".
enum MoneyWords {
    static func keys(_ text: String) -> [String] {
        MoneyRules.tokens(text).map { token in
            let word = token.lower
            return word.count > 3 && word.hasSuffix("s") && !word.hasSuffix("ss") ? String(word.dropLast()) : word
        }
    }

    static func key(_ text: String) -> String { keys(text).joined(separator: " ") }

    /// True when every word of `topic` is in `text`: "petrol" covers "petrol for the car".
    static func covers(_ topic: String, _ text: String) -> Bool {
        let wanted = keys(topic)
        return !wanted.isEmpty && Set(wanted).isSubset(of: keys(text))
    }

    static func capitalized(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }
}

/// A monthly budget: for a word of his own ("Chocolate"), or for a whole category ("Food").
public struct Budget: Codable, Equatable, Identifiable, Sendable {
    public var category: MoneyCategory
    public var monthlyPaise: Int
    /// Nil for a category budget, which is all that older files hold.
    public var word: String?

    public var id: String { word.map { "word " + MoneyWords.key($0) } ?? category.rawValue }
    public var name: String { word ?? category.name }

    public init(category: MoneyCategory, monthlyPaise: Int, word: String? = nil) {
        self.category = category
        self.monthlyPaise = monthlyPaise
        self.word = word
    }

    /// "food" is the Food category; any other words are a budget of their own.
    public init?(named text: String, monthlyPaise: Int) {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !MoneyWords.key(name).isEmpty else { return nil }
        if let category = MoneyCategory.expenseCategories.first(where: { $0.rawValue == name.lowercased() }) {
            self.init(category: category, monthlyPaise: monthlyPaise)
        } else {
            self.init(category: .other, monthlyPaise: monthlyPaise, word: MoneyWords.capitalized(name))
        }
    }

    public func covers(_ entry: MoneyEntry) -> Bool {
        guard !entry.isIncome else { return false }
        if let word { return MoneyWords.covers(word, entry.note) }
        return entry.category == category
    }
}

// MARK: - Commands

/// An entry heard in speech, before it has an id and a date.
public struct MoneyDraft: Equatable, Sendable {
    public var paise: Int
    public var isIncome: Bool
    public var isBusiness: Bool
    public var category: MoneyCategory
    public var note: String
    /// 0 for today, -1 when "yesterday" was said.
    public var dayOffset: Int

    public init(
        paise: Int,
        isIncome: Bool,
        isBusiness: Bool,
        category: MoneyCategory,
        note: String,
        dayOffset: Int = 0
    ) {
        self.paise = paise
        self.isIncome = isIncome
        self.isBusiness = isBusiness
        self.category = category
        self.note = note
        self.dayOffset = dayOffset
    }

    public func entry(now: Date, calendar: Calendar, id: UUID = UUID()) -> MoneyEntry {
        let date = dayOffset == 0 ? now : (calendar.date(byAdding: .day, value: dayOffset, to: now) ?? now)
        return MoneyEntry(
            id: id, paise: paise, isIncome: isIncome, isBusiness: isBusiness,
            category: category, note: note, date: date)
    }
}

public enum MoneyCommand: Equatable, Sendable {
    case entry(MoneyDraft)
    case setBudget(Budget)
    case monthTotal

    private static let expenseVerbs: Set<String> = ["spent", "paid", "bought", "purchased", "expense"]
    /// All that may come before "spend" for it to be a misheard "spent" and not a plan.
    private static let spendLeads: Set<String> = ["i", "we", "just", "today", "yesterday", "hey", "ok", "okay", "jarvis"]
    private static let incomeVerbs: Set<String> = ["received", "earned", "credited"]
    private static let negations: Set<String> = [
        "not", "never", "didn't", "didnt", "haven't", "havent", "hasn't", "hasnt", "won't", "don't",
    ]
    /// Words in a budget command that are not what the budget is for.
    private static let budgetFillers: Set<String> = [
        "budget", "budgets", "the", "a", "an", "my", "for", "to", "of", "on", "in", "at", "as", "from", "is",
        "monthly", "month", "per", "each", "every", "this", "please", "hey", "jarvis", "and", "only",
    ]
    private static let setVerbs: Set<String> = ["set", "make", "change", "update", "put"]

    /// Recognises "spent 450 on lunch", "paid 1200 for petrol business",
    /// "received 25000 from Mehta", "set food budget to 8000" and
    /// "how much did I spend this month". Nil for anything else.
    public static func parse(_ text: String) -> MoneyCommand? {
        let tokens = clockAmountRead(MoneyRules.tokens(text))
        let words = tokens.map(\.lower)
        guard !words.isEmpty else { return nil }
        if words.contains("remind") || words.contains("reminder") { return nil }
        if words.contains(where: { negations.contains($0) }) { return nil }

        let found = MoneyRules.best(in: tokens)
        if found == nil, asksMonthTotal(words) { return .monthTotal }

        if words.contains("budget") {
            guard let found, words.contains(where: { setVerbs.contains($0) }) else { return nil }
            let name = words.indices.filter {
                !found.range.contains($0) && !setVerbs.contains(words[$0]) && !budgetFillers.contains(words[$0])
                    && !MoneyRules.rupeeWords.contains(words[$0]) && !MoneyRules.isNumberWord(words[$0])
            }.map { tokens[$0].raw }
            guard (1...3).contains(name.count),
                let budget = Budget(named: name.joined(separator: " "), monthlyPaise: found.paise)
            else { return nil }
            return .setBudget(budget)
        }

        guard let found, let match = moneyVerb(in: words) else { return nil }
        let verb = match.index
        let isIncome = match.isIncome
        let category = MoneyRules.category(for: text, isIncome: isIncome)
        let draft = MoneyDraft(
            paise: found.paise,
            isIncome: isIncome,
            isBusiness: MoneyRules.isBusiness(text, isIncome: isIncome, category: category),
            category: category,
            note: MoneyRules.note(in: tokens, amount: found.range, verb: verb, isIncome: isIncome),
            dayOffset: words.contains("yesterday") ? -1 : 0)
        return .entry(draft)
    }

    /// The recogniser writes "spent two ten on chocolate" as "spent 2:10 on chocolate".
    /// Straight after the verb and before "on", "for" or the end, that is 210 rupees.
    private static func clockAmountRead(_ tokens: [MoneyRules.Token]) -> [MoneyRules.Token] {
        var tokens = tokens
        guard let verb = tokens.firstIndex(where: { ["spent", "spend", "paid"].contains($0.lower) }) else { return tokens }
        var k = verb + 1
        if k < tokens.count, MoneyRules.rupeeWords.contains(tokens[k].lower) { k += 1 }
        guard k < tokens.count else { return tokens }
        let parts = tokens[k].lower.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, (1...2).contains(parts[0].count), parts[1].count == 2,
            parts.allSatisfy({ $0.allSatisfy { $0.isASCII && $0.isNumber } })
        else { return tokens }
        let next = k + 1 < tokens.count ? tokens[k + 1].lower : ""
        guard next.isEmpty || next == "on" || next == "for" || MoneyRules.rupeeWords.contains(next) else { return tokens }
        let digits = parts.joined()
        tokens[k] = MoneyRules.Token(raw: digits, lower: digits)
        return tokens
    }

    /// The first money verb and whether it means money coming in.
    private static func moneyVerb(in words: [String]) -> (index: Int, isIncome: Bool)? {
        for (k, word) in words.enumerated() {
            let next = k + 1 < words.count ? words[k + 1] : ""
            if word == "got", next == "paid" { return (k + 1, true) }
            if word == "got", words.contains("from") { return (k, true) }
            if word == "paid", next == "me" || next == "us" { return (k, true) }
            if incomeVerbs.contains(word) { return (k, true) }
            if expenseVerbs.contains(word) { return (k, false) }
            if word == "spend", !words.contains("tomorrow"), words[..<k].allSatisfy({ spendLeads.contains($0) }) {
                return (k, false)
            }
        }
        return nil
    }

    private static func asksMonthTotal(_ words: [String]) -> Bool {
        let month = words.contains("month") || words.contains("monthly")
        let money = words.contains { ["spend", "spent", "spending", "expenses", "total"].contains($0) }
        let asks =
            words.contains("total") || words.contains("what") || words.contains("what's")
            || (words.contains("how") && words.contains("much"))
        return month && money && asks
    }
}

// MARK: - Sums

public enum BudgetStatus: String, Equatable, Sendable {
    case under, near, over
}

public struct CategoryTotal: Equatable, Sendable {
    public var category: MoneyCategory
    public var paise: Int

    public init(category: MoneyCategory, paise: Int) {
        self.category = category
        self.paise = paise
    }
}

public struct TitleTotal: Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var paise: Int
}

public struct MonthSummary: Equatable, Sendable {
    public var start: Date
    public var spentPaise: Int
    public var receivedPaise: Int
    /// Spending by category, largest first.
    public var byCategory: [CategoryTotal]
    /// Income by category, largest first.
    public var incomeByCategory: [CategoryTotal]
    /// The month's entries, newest first.
    public var entries: [MoneyEntry]

    public var netPaise: Int { receivedPaise - spentPaise }

    public init(
        start: Date, spentPaise: Int, receivedPaise: Int, byCategory: [CategoryTotal],
        incomeByCategory: [CategoryTotal], entries: [MoneyEntry]
    ) {
        self.start = start
        self.spentPaise = spentPaise
        self.receivedPaise = receivedPaise
        self.byCategory = byCategory
        self.incomeByCategory = incomeByCategory
        self.entries = entries
    }

    public func spent(on category: MoneyCategory) -> Int {
        byCategory.first(where: { $0.category == category })?.paise ?? 0
    }

    public func spent(on budget: Budget) -> Int {
        entries.filter { budget.covers($0) }.reduce(0) { $0 + $1.paise }
    }

    /// Spending by his own words, largest first: every "chocolate" adds up in one line.
    public var byTitle: [TitleTotal] {
        var totals: [String: TitleTotal] = [:]
        // Newest first, so the latest spelling is the one shown.
        for entry in entries where !entry.isIncome {
            let key = MoneyWords.key(entry.title)
            totals[key, default: TitleTotal(id: key, title: entry.title, paise: 0)].paise += entry.paise
        }
        return totals.values.sorted { $0.paise != $1.paise ? $0.paise > $1.paise : $0.title < $1.title }
    }
}

public struct BudgetLine: Equatable, Identifiable, Sendable {
    public var category: MoneyCategory
    public var spentPaise: Int
    public var budgetPaise: Int
    public var word: String?

    public var budget: Budget { Budget(category: category, monthlyPaise: budgetPaise, word: word) }
    public var id: String { budget.id }
    public var name: String { budget.name }
    public var status: BudgetStatus { MoneyMath.status(spentPaise: spentPaise, budgetPaise: budgetPaise) }
    public var percent: Int { MoneyMath.percent(spentPaise: spentPaise, budgetPaise: budgetPaise) }
    public var overByPaise: Int { max(0, spentPaise - budgetPaise) }

    public init(budget: Budget, spentPaise: Int) {
        self.init(
            category: budget.category, spentPaise: spentPaise, budgetPaise: budget.monthlyPaise, word: budget.word)
    }

    public init(category: MoneyCategory, spentPaise: Int, budgetPaise: Int, word: String? = nil) {
        self.word = word
        self.category = category
        self.spentPaise = spentPaise
        self.budgetPaise = budgetPaise
    }
}

public enum MoneyMath: Sendable {
    /// The first moment of the month holding `date`.
    public static func monthStart(of date: Date, calendar: Calendar) -> Date {
        calendar.dateInterval(of: .month, for: date)?.start ?? date
    }

    /// The start of the month `months` away from the month holding `date`.
    public static func month(_ months: Int, from date: Date, calendar: Calendar) -> Date {
        let start = monthStart(of: date, calendar: calendar)
        return calendar.date(byAdding: .month, value: months, to: start) ?? start
    }

    public static func month(of date: Date, entries: [MoneyEntry], calendar: Calendar) -> MonthSummary {
        let interval = calendar.dateInterval(of: .month, for: date) ?? DateInterval(start: date, duration: 0)
        let inMonth = entries
            .filter { $0.date >= interval.start && $0.date < interval.end }
            .sorted { $0.date > $1.date }
        let spending = inMonth.filter { !$0.isIncome }
        let income = inMonth.filter(\.isIncome)
        return MonthSummary(
            start: interval.start,
            spentPaise: spending.reduce(0) { $0 + $1.paise },
            receivedPaise: income.reduce(0) { $0 + $1.paise },
            byCategory: totals(spending),
            incomeByCategory: totals(income),
            entries: inMonth)
    }

    /// The month before the one holding `date`, for comparison.
    public static func previousMonth(of date: Date, entries: [MoneyEntry], calendar: Calendar) -> MonthSummary {
        month(of: month(-1, from: date, calendar: calendar), entries: entries, calendar: calendar)
    }

    /// Under below 80 percent, near from 80 up to the budget, over past it.
    public static func status(spentPaise: Int, budgetPaise: Int) -> BudgetStatus {
        guard budgetPaise > 0 else { return spentPaise > 0 ? .over : .under }
        if spentPaise > budgetPaise { return .over }
        if spentPaise * 100 >= budgetPaise * 80 { return .near }
        return .under
    }

    /// Whole percent of the budget used, rounded down.
    public static func percent(spentPaise: Int, budgetPaise: Int) -> Int {
        guard budgetPaise > 0 else { return 0 }
        return spentPaise * 100 / budgetPaise
    }

    /// One line per budget, the most used first.
    public static func budgetLines(_ summary: MonthSummary, budgets: [Budget]) -> [BudgetLine] {
        budgets
            .filter { $0.monthlyPaise > 0 }
            .map { BudgetLine(budget: $0, spentPaise: summary.spent(on: $0)) }
            .sorted { lhs, rhs in
                let left = Double(lhs.spentPaise) / Double(lhs.budgetPaise)
                let right = Double(rhs.spentPaise) / Double(rhs.budgetPaise)
                if left != right { return left > right }
                if lhs.category != rhs.category { return order(lhs.category) < order(rhs.category) }
                return lhs.name < rhs.name
            }
    }

    private static func totals(_ entries: [MoneyEntry]) -> [CategoryTotal] {
        var sums: [MoneyCategory: Int] = [:]
        for entry in entries { sums[entry.category, default: 0] += entry.paise }
        return sums
            .map { CategoryTotal(category: $0.key, paise: $0.value) }
            .sorted { $0.paise != $1.paise ? $0.paise > $1.paise : order($0.category) < order($1.category) }
    }

    private static func order(_ category: MoneyCategory) -> Int {
        MoneyCategory.allCases.firstIndex(of: category) ?? 0
    }
}

// MARK: - Sentences

public enum MoneyPhrases: Sendable {
    /// "₹1,25,000", "₹450.50", "-₹600". Paise only when not zero.
    public static func rupees(_ paise: Int) -> String {
        let sign = paise < 0 ? "-" : ""
        let magnitude = paise.magnitude
        let whole = grouped(magnitude / 100)
        let cents = magnitude % 100
        let tail = cents == 0 ? "" : "." + (cents < 10 ? "0" : "") + String(cents)
        return sign + "₹" + whole + tail
    }

    /// Indian digit grouping: the last three digits, then pairs. 1250000 -> "12,50,000".
    public static func grouped(_ value: UInt) -> String {
        let digits = Array(String(value))
        guard digits.count > 3 else { return String(digits) }
        var head = digits.dropLast(3)
        var groups: [String] = [String(digits.suffix(3))]
        while !head.isEmpty {
            groups.insert(String(head.suffix(2)), at: 0)
            head = head.dropLast(2)
        }
        return groups.joined(separator: ",")
    }

    /// "Noted, ₹450 on lunch." / "Noted, ₹25,000 received from Mehta."
    public static func noted(_ entry: MoneyEntry) -> String {
        let amount = rupees(entry.paise)
        if entry.isIncome {
            return entry.note.isEmpty ? "Noted, \(amount) received." : "Noted, \(amount) received from \(entry.note)."
        }
        if !entry.note.isEmpty { return "Noted, \(amount) on \(entry.note)." }
        if entry.category == .other { return "Noted, \(amount) spent." }
        return "Noted, \(amount) on \(entry.category.name.lowercased())."
    }

    /// "Noted, ₹1,250 at Spencer's." for a scanned bill.
    public static func billNoted(_ entry: MoneyEntry, merchant: String?) -> String {
        if let merchant, !merchant.isEmpty {
            return "Noted, \(rupees(entry.paise)) at \(merchant)."
        }
        return noted(entry)
    }

    /// "Food budget set to ₹8,000 a month."
    public static func budgetSet(_ budget: Budget) -> String {
        "\(budget.name) budget set to \(rupees(budget.monthlyPaise)) a month."
    }

    /// "Food budget removed."
    public static func budgetRemoved(_ category: MoneyCategory) -> String {
        "\(category.name) budget removed."
    }

    /// "This month you spent ₹12,400 and received ₹40,000."
    public static func monthTotal(spentPaise: Int, receivedPaise: Int) -> String {
        if spentPaise == 0, receivedPaise == 0 { return "Nothing spent or received this month yet." }
        if receivedPaise == 0 { return "This month you spent \(rupees(spentPaise))." }
        return "This month you spent \(rupees(spentPaise)) and received \(rupees(receivedPaise))."
    }

    /// "That takes Food to 85 percent of its budget." / "Food is over budget by ₹600."
    /// Nil while under 80 percent.
    public static func budgetWarning(_ line: BudgetLine) -> String? {
        switch line.status {
        case .under:
            return nil
        case .near:
            return "That takes \(line.name) to \(line.percent) percent of its budget."
        case .over:
            return "\(line.name) is over budget by \(rupees(line.overByPaise))."
        }
    }
}
