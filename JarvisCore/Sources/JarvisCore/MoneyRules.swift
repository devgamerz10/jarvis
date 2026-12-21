import Foundation

/// Reading money out of spoken words, by rule only: the amount, the category,
/// business or personal, and the short note. The model never decides an amount.
public enum MoneyRules: Sendable {

    // MARK: - Amount

    /// The amount in whole paise, or nil when the sentence holds none.
    /// Reads "1,250", "450.50", "2k", "four hundred fifty", "two thousand five hundred",
    /// "one and a half lakh", "25 thousand". Clock times, dates and counts of days,
    /// hours or people are never taken as the amount. When several amounts remain,
    /// one beside a rupee word wins, otherwise the largest.
    public static func amount(in text: String) -> Int? {
        best(in: tokens(text))?.paise
    }

    /// Whole rupees and paise read from a typed field ("1,250", "450.50"), or nil.
    public static func typedAmount(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = digitValue(trimmed), value > 0, value < 1e12 else { return nil }
        return Int((value * 100).rounded())
    }

    // MARK: - Category

    /// The category by keyword. Expense rules are tried in a fixed order so that
    /// "movie ticket" is Entertainment and "restaurant bill" is Food.
    public static func category(for text: String, isIncome: Bool = false) -> MoneyCategory {
        let words = Set(tokens(text).map(\.lower))
        let rules = isIncome ? incomeRules : expenseRules
        for (category, keywords) in rules where !words.isDisjoint(with: keywords) {
            return category
        }
        return .other
    }

    /// "personal" marks personal; "business", "for work" or "office" mark business;
    /// otherwise expenses are personal and consulting income is business.
    public static func isBusiness(_ text: String, isIncome: Bool, category: MoneyCategory) -> Bool {
        let words = tokens(text).map(\.lower)
        if words.contains("personal") { return false }
        if words.contains("business") || words.contains("office") { return true }
        for k in words.indices.dropLast() where words[k] == "for" && words[k + 1] == "work" {
            return true
        }
        return isIncome && category == .consulting
    }

    // MARK: - Words

    struct Token: Equatable, Sendable {
        let raw: String
        let lower: String
    }

    struct Found: Equatable, Sendable {
        let range: Range<Int>
        let paise: Int
        let marked: Bool
    }

    static let rupeeWords: Set<String> = ["₹", "rs", "inr", "rupee", "rupees", "bucks"]

    private static let leadingTrim: Set<Character> = ["\"", "'", "\u{201C}", "\u{2018}", "(", "[", "{", "-"]
    private static let trailingTrim: Set<Character> = [
        ".", ",", "!", "?", ";", ":", "\"", "'", "\u{201D}", "\u{2019}", ")", "]", "}", "-",
    ]

    /// Words with their spoken case kept, punctuation trimmed, and "₹450", "2k",
    /// "2pm", "15th", "rs450", "450/-" split into their parts.
    static func tokens(_ text: String) -> [Token] {
        var result: [Token] = []
        for piece in text.split(whereSeparator: { $0.isWhitespace }) {
            var word = String(piece)
            if word.hasSuffix("/-") { word = String(word.dropLast(2)) }
            for part in parts(of: trim(word)) {
                let clean = trim(part)
                guard !clean.isEmpty else { continue }
                result.append(Token(raw: clean, lower: normalise(clean.lowercased())))
            }
        }
        return result
    }

    private static func trim(_ word: String) -> String {
        var chars = Substring(word)
        while let first = chars.first, leadingTrim.contains(first) { chars = chars.dropFirst() }
        while let last = chars.last, trailingTrim.contains(last) { chars = chars.dropLast() }
        return String(chars)
    }

    private static func parts(of word: String) -> [String] {
        guard !word.isEmpty else { return [] }
        if word.hasPrefix("₹") { return ["₹"] + parts(of: String(word.dropFirst())) }
        if word.hasSuffix("₹") { return parts(of: String(word.dropLast())) + ["₹"] }
        let lower = word.lowercased()
        for prefix in ["rs.", "rs"] where lower.hasPrefix(prefix) {
            let rest = word.dropFirst(prefix.count)
            if let first = rest.first, first.isASCII, first.isNumber {
                return ["rs"] + parts(of: String(rest))
            }
        }
        let hasDigit = word.contains { $0.isASCII && $0.isNumber }
        if !hasDigit, word.contains("-") {
            return word.split(separator: "-").map(String.init)
        }
        // Digits followed by letters: "2k", "2pm", "15th", "450rs".
        if let first = word.first, first.isASCII, first.isNumber {
            let numberPart = word.prefix { ($0.isASCII && $0.isNumber) || $0 == "," || $0 == "." }
            let rest = word.dropFirst(numberPart.count)
            if !rest.isEmpty, rest.allSatisfy({ $0.isLetter }) {
                return [String(numberPart), String(rest)]
            }
        }
        return [word]
    }

    /// "a.m" -> "am", "o’clock" -> "o'clock".
    private static func normalise(_ lower: String) -> String {
        var word = lower.replacingOccurrences(of: "\u{2019}", with: "'")
        if word.contains("."), !word.contains(where: { $0.isASCII && $0.isNumber }) {
            word = word.replacingOccurrences(of: ".", with: "")
        }
        return word
    }

    /// "1,250" -> 1250, "450.50" -> 450.5; nil for anything else.
    static func digitValue(_ word: String) -> Double? {
        guard let first = word.first, first.isASCII, first.isNumber else { return nil }
        var digits = ""
        var seenDot = false
        for ch in word {
            if ch == "," {
                if seenDot { return nil }
                continue
            }
            if ch == "." {
                if seenDot { return nil }
                seenDot = true
                digits.append(ch)
                continue
            }
            guard ch.isASCII, ch.isNumber else { return nil }
            digits.append(ch)
        }
        return Double(digits)
    }

    /// "2:30", "15/12", "15-12-2026": a time or a date written with digits.
    static func isWrittenTimeOrDate(_ word: String) -> Bool {
        word.contains { $0.isASCII && $0.isNumber } && word.contains { $0 == ":" || $0 == "/" || $0 == "-" }
    }

    // MARK: - Number words

    private static let unitWords: [String: Double] = [
        "zero": 0, "one": 1, "two": 2, "three": 3, "four": 4,
        "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9,
    ]
    private static let teenWords: [String: Double] = [
        "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14,
        "fifteen": 15, "sixteen": 16, "seventeen": 17, "eighteen": 18, "nineteen": 19,
    ]
    private static let tensWords: [String: Double] = [
        "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50,
        "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90,
    ]
    private static let bigScales: [String: Double] = [
        "thousand": 1_000, "thousands": 1_000, "k": 1_000,
        "lakh": 100_000, "lakhs": 100_000, "lac": 100_000, "lacs": 100_000,
        "crore": 10_000_000, "crores": 10_000_000,
    ]

    static func isNumberWord(_ word: String) -> Bool {
        digitValue(word) != nil || unitWords[word] != nil || teenWords[word] != nil
            || tensWords[word] != nil
    }

    private enum Last { case none, digit, unit, teen, tens, hundred, scale, and, half }

    /// One number phrase starting at `start`, or nil when none starts there.
    private static func readNumber(_ w: [String], from start: Int) -> (range: Range<Int>, value: Double)? {
        var total = 0.0
        var current = 0.0
        var last = Last.none
        var hasNumber = false
        var j = start

        func isScale(_ k: Int) -> Bool {
            k < w.count && (w[k] == "hundred" || bigScales[w[k]] != nil)
        }

        reading: while j < w.count {
            let word = w[j]
            let opens = last == .none || last == .hundred || last == .scale || last == .and
            let counted = last == .digit || last == .unit || last == .teen || last == .tens
            if let value = digitValue(word) {
                guard opens else { break reading }
                current += value
                last = .digit
                hasNumber = true
            } else if let value = unitWords[word] {
                guard opens || last == .tens else { break reading }
                current += value
                last = .unit
                hasNumber = true
            } else if let value = teenWords[word] {
                guard opens else { break reading }
                current += value
                last = .teen
                hasNumber = true
            } else if let value = tensWords[word] {
                guard opens else { break reading }
                current += value
                last = .tens
                hasNumber = true
            } else if word == "hundred" {
                guard counted else { break reading }
                current *= 100
                last = .hundred
            } else if let scale = bigScales[word] {
                guard counted || last == .hundred || last == .half, current > 0 else { break reading }
                total += current * scale
                current = 0
                last = .scale
                hasNumber = true
            } else if word == "and" {
                if last == .hundred || last == .scale, j + 1 < w.count, isNumberWord(w[j + 1]) {
                    last = .and
                } else if counted, j + 2 < w.count, w[j + 1] == "a", w[j + 2] == "half" {
                    last = .and
                } else {
                    break reading
                }
            } else if word == "half" {
                guard last == .none || last == .and else { break reading }
                current += 0.5
                last = .half
            } else if word == "a" {
                if last == .none, isScale(j + 1) {
                    current = 1
                    last = .unit
                    hasNumber = true
                } else if last == .and || last == .half, j + 1 < w.count, w[j + 1] == "half" || isScale(j + 1) {
                    // "one and a half", "half a lakh": the "a" adds nothing.
                } else {
                    break reading
                }
            } else {
                break reading
            }
            j += 1
        }
        guard hasNumber, j > start else { return nil }
        return (start..<j, total + current)
    }

    // MARK: - Times and dates

    private static let unitsAfter: Set<String> = [
        "am", "pm", "o'clock", "oclock", "hr", "hrs", "hour", "hours", "min", "mins",
        "minute", "minutes", "sec", "secs", "second", "seconds", "day", "days", "week",
        "weeks", "month", "months", "year", "years", "percent", "%", "kg", "kgs", "km",
        "litre", "litres", "liter", "liters", "people", "persons", "times", "st", "nd",
        "rd", "th",
    ]
    static let monthNames: Set<String> = [
        "january", "february", "march", "april", "june", "july", "august", "september",
        "october", "november", "december", "jan", "feb", "mar", "apr", "jun", "jul",
        "aug", "sep", "sept", "oct", "nov", "dec",
    ]
    static let weekdayNames: Set<String> = [
        "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
    ]
    static let clockLeads: Set<String> = ["at", "by", "till", "until", "around", "before", "after"]

    private static func isTimeOrDate(_ w: [String], _ range: Range<Int>, value: Double) -> Bool {
        let before = range.lowerBound > 0 ? w[range.lowerBound - 1] : ""
        let beforeThat = range.lowerBound > 1 ? w[range.lowerBound - 2] : ""
        let after = range.upperBound < w.count ? w[range.upperBound] : ""
        if unitsAfter.contains(after) || monthNames.contains(after) || after == "may" { return true }
        if monthNames.contains(before) { return true }
        let whole = value == value.rounded()
        if range.count == 1, whole, value <= 24, clockLeads.contains(before) { return true }
        if range.count == 1, whole, value <= 31, before == "the", beforeThat == "on" { return true }
        return false
    }

    /// Every amount in the words, times and dates left out.
    static func amounts(in tokens: [Token]) -> [Found] {
        let w = tokens.map(\.lower)
        var found: [Found] = []
        var i = 0
        while i < w.count {
            guard let phrase = readNumber(w, from: i) else {
                i += 1
                continue
            }
            let range = phrase.range
            if phrase.value > 0, phrase.value < 1e12, !isTimeOrDate(w, range, value: phrase.value) {
                let before = range.lowerBound > 0 ? w[range.lowerBound - 1] : ""
                let after = range.upperBound < w.count ? w[range.upperBound] : ""
                found.append(Found(
                    range: range,
                    paise: Int((phrase.value * 100).rounded()),
                    marked: rupeeWords.contains(before) || rupeeWords.contains(after)))
            }
            i = range.upperBound
        }
        return found
    }

    /// The amount a sentence means: one beside a rupee word first, then the largest.
    static func best(in tokens: [Token]) -> Found? {
        let all = amounts(in: tokens)
        let marked = all.filter(\.marked)
        let pool = marked.isEmpty ? all : marked
        return pool.max { $0.paise < $1.paise }
    }

    // MARK: - Note

    private static let connectors: Set<String> = ["on", "for", "from"]
    private static let periodWords: Set<String> = [
        "morning", "afternoon", "evening", "night", "week", "weekend", "month",
    ]
    private static let edgeWords: Set<String> = [
        "on", "for", "from", "at", "of", "and", "to", "the", "a", "an", "my", "some", "office", "only",
    ]
    private static let fillers: Set<String> = [
        "i", "we", "me", "have", "has", "had", "just", "already", "a", "an", "the", "my",
        "some", "worth", "of", "to", "only", "total", "about", "around", "nearly", "roughly",
    ]

    /// The words after "on", "for" or "from", with the amount, rupee words, the
    /// business or personal marker, and any time or date left out. For an expense
    /// with nothing after the connector, the words between the verb and the
    /// connector ("bought shoes for 2000" -> "shoes").
    static func note(in tokens: [Token], amount: Range<Int>?, verb: Int, isIncome: Bool) -> String {
        let w = tokens.map(\.lower)
        var dropped = Set<Int>()
        if let amount {
            dropped.formUnion(amount)
            if amount.upperBound < w.count, w[amount.upperBound] == "only" { dropped.insert(amount.upperBound) }
        }
        for k in w.indices {
            let word = w[k]
            if rupeeWords.contains(word) || ["business", "personal", "today", "yesterday", "tonight"].contains(word) {
                dropped.insert(k)
            }
            if word == "for", k + 1 < w.count, w[k + 1] == "work" || w[k + 1] == "business" {
                dropped.insert(k)
                dropped.insert(k + 1)
            }
        }
        let first = verb + 1
        let end = max(first, stopIndex(w, from: first, amount: amount))
        let connector = (first..<end).first(where: { connectors.contains(w[$0]) && !dropped.contains($0) })

        var text = ""
        if let connector {
            text = tidy((connector + 1..<end).filter { !dropped.contains($0) }.map { tokens[$0] })
        }
        if text.isEmpty, !isIncome {
            let stop = connector ?? end
            let kept = (first..<stop).filter { !dropped.contains($0) && !fillers.contains(w[$0]) }
            text = tidy(kept.map { tokens[$0] })
        }
        return text
    }

    /// Where the note ends: at a time or a date.
    private static func stopIndex(_ w: [String], from start: Int, amount: Range<Int>?) -> Int {
        guard start < w.count else { return w.count }
        for k in start..<w.count {
            let word = w[k]
            let next = k + 1 < w.count ? w[k + 1] : ""
            let afterNext = k + 2 < w.count ? w[k + 2] : ""
            let nextIsAmount = amount?.lowerBound == k + 1
            if isWrittenTimeOrDate(word) || weekdayNames.contains(word) { return k }
            if clockLeads.contains(word), !nextIsAmount, isNumberWord(next) || isWrittenTimeOrDate(next) { return k }
            // "on Monday", "on 12 December", "on the 12th"; not "on the cab".
            if word == "on", !nextIsAmount,
                weekdayNames.contains(next) || monthNames.contains(next)
                    || (next == "the" && isNumberWord(afterNext))
                    || isNumberWord(next) || isWrittenTimeOrDate(next)
            {
                return k
            }
            if word == "this" || word == "last", periodWords.contains(next) || weekdayNames.contains(next) {
                return k
            }
        }
        return w.count
    }

    /// Joins the kept words, without connectors, articles or "office" at either edge.
    private static func tidy(_ tokens: [Token]) -> String {
        var kept = tokens[...]
        while let last = kept.last, edgeWords.contains(last.lower) { kept = kept.dropLast() }
        while let first = kept.first, edgeWords.contains(first.lower), first.lower != "office" {
            kept = kept.dropFirst()
        }
        return kept.map(\.raw).joined(separator: " ")
    }

    // MARK: - Keywords

    private static let expenseRules: [(MoneyCategory, Set<String>)] = [
        (.rent, ["rent", "landlord", "lease"]),
        (.fuel, ["fuel", "petrol", "diesel", "cng", "refuel"]),
        (.entertainment, [
            "entertainment", "movie", "movies", "cinema", "film", "netflix", "hotstar", "spotify",
            "concert", "game", "games", "gaming", "party", "outing", "bowling", "pub",
        ]),
        (.software, [
            "software", "subscription", "saas", "app", "apps", "licence", "license", "cloud", "aws",
            "github", "notion", "figma", "claude", "chatgpt", "openai", "domain", "hosting", "adobe",
            "server", "api", "plugin",
        ]),
        (.health, [
            "health", "doctor", "medicine", "medicines", "medical", "pharmacy", "chemist", "hospital",
            "clinic", "gym", "dentist", "tablets", "physio", "checkup", "lab",
        ]),
        (.education, [
            "education", "course", "courses", "book", "books", "tuition", "school", "college", "fees",
            "exam", "class", "classes", "udemy", "coaching", "training", "workshop",
        ]),
        (.travel, [
            "travel", "trip", "taxi", "cab", "uber", "ola", "auto", "rickshaw", "metro", "train",
            "flight", "flights", "bus", "toll", "parking", "hotel", "airport", "airfare", "rapido",
            "irctc", "visa",
        ]),
        (.food, [
            "food", "lunch", "dinner", "breakfast", "brunch", "snack", "snacks", "coffee", "tea",
            "chai", "restaurant", "cafe", "café", "swiggy", "zomato", "groceries", "grocery",
            "vegetables", "fruit", "fruits", "pizza", "burger", "meal", "meals", "biryani", "dosa",
            "sweets", "chocolate", "chocolates", "milk", "juice", "bakery", "drinks", "dining",
        ]),
        (.bills, [
            "bill", "bills", "electricity", "power", "water", "internet", "wifi", "broadband",
            "recharge", "mobile", "postpaid", "prepaid", "cylinder", "insurance", "emi",
            "maintenance", "dth", "utilities",
        ]),
        (.office, [
            "office", "stationery", "printer", "printing", "courier", "paper", "desk", "chair",
            "coworking", "xerox", "ink", "supplies", "toner",
        ]),
        (.shopping, [
            "shopping", "clothes", "clothing", "shirt", "shirts", "shoes", "jeans", "dress", "amazon",
            "flipkart", "myntra", "gift", "gifts", "electronics", "phone", "laptop", "headphones",
            "watch", "mall", "bag",
        ]),
    ]

    private static let incomeRules: [(MoneyCategory, Set<String>)] = [
        (.salary, ["salary", "paycheck", "payslip", "stipend", "wages"]),
        (.trading, [
            "trading", "trade", "trades", "shares", "stocks", "stock", "dividend", "dividends",
            "intraday", "options", "futures", "nifty", "crypto",
        ]),
        (.consulting, [
            "consulting", "consultancy", "consultation", "client", "clients", "fee", "fees",
            "invoice", "advisory", "retainer", "project", "commission",
        ]),
    ]
}
