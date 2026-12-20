import Foundation

/// One line of text read from a shop bill. `height` is the line's height as a
/// share of the page (0...1) so the biggest text is known; 0 means unknown.
public struct ReceiptLine: Equatable, Sendable {
    public var text: String
    public var height: Double

    public init(_ text: String, height: Double = 0) {
        self.text = text
        self.height = height
    }
}

/// What was read from a bill. Anything not found stays nil.
public struct ReceiptReading: Equatable, Sendable {
    public var shop: String?
    public var totalPaise: Int?
    public var date: Date?

    public init(shop: String? = nil, totalPaise: Int? = nil, date: Date? = nil) {
        self.shop = shop
        self.totalPaise = totalPaise
        self.date = date
    }
}

/// Rules for reading a shop bill from recognised text. No model: the same
/// lines always give the same answer, and nothing is guessed that is not there.
public enum Receipt {
    public static func read(_ lines: [ReceiptLine], now: Date, calendar: Calendar) -> ReceiptReading {
        let texts = lines.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
        return ReceiptReading(
            shop: shop(in: lines),
            totalPaise: total(in: texts),
            date: date(in: texts, now: now, calendar: calendar))
    }

    /// For text without sizes.
    public static func read(text: [String], now: Date, calendar: Calendar) -> ReceiptReading {
        read(text.map { ReceiptLine($0) }, now: now, calendar: calendar)
    }

    // MARK: - Words

    private static func tokens(_ lowered: String) -> [String] {
        lowered.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    }

    /// Lines whose numbers identify something (phone, GSTIN, invoice number,
    /// pin code, HSN) and are never an amount.
    private static let identityTokens: Set<String> = [
        "gstin", "hsn", "fssai", "cin", "pin", "pincode", "mob", "mobile", "phone", "ph", "tel", "contact",
        "email", "token", "table", "vehicle", "ifsc", "lic", "dl",
    ]
    private static let identityMarks = [
        "invoice no", "invoice #", "invoice number", "inv no", "inv. no", "bill no", "bill #", "bill number",
        "receipt no", "order no", "gst no", "sac code", "a/c no", "ph no", "tin no", "pin code",
    ]

    /// Lines that are tax, payment or discount figures, not the amount owed.
    private static let sideTokens: Set<String> = [
        "gst", "cgst", "sgst", "igst", "tax", "vat", "cess", "discount", "disc", "round", "rounded", "cash",
        "tender", "tendered", "paid", "change", "received", "saving", "savings", "balance", "tip",
    ]

    private static let strongWords = [
        "grand total", "net amount", "net amt", "net payable", "net total", "amount payable", "total payable",
        "bill amount", "total amount", "amount due", "payable amount", "total due",
    ]
    private static let notTotalWords = [
        "sub total", "subtotal", "sub-total", "total qty", "total quantity", "total item", "total tax",
        "total gst", "total discount", "total saving", "total cgst", "total sgst", "total igst",
        "total in words", "total amount in words", "total mrp",
    ]

    private static func isIdentityLine(_ lowered: String) -> Bool {
        if identityMarks.contains(where: { lowered.contains($0) }) { return true }
        return tokens(lowered).contains { identityTokens.contains($0) }
    }

    private static func isSideLine(_ lowered: String) -> Bool {
        tokens(lowered).contains { sideTokens.contains($0) }
    }

    // MARK: - Amounts

    private struct Amount {
        let paise: Int
        /// Had decimals, comma grouping, a currency sign or "/-": surely money.
        let marked: Bool
    }

    private static func isDigit(_ c: Character) -> Bool { c.isASCII && c.isNumber }

    /// Every amount on one line, left to right. Dates, times, codes mixed with
    /// letters, percentages and long digit runs (phones) are not amounts.
    private static func amounts(in line: String) -> [Amount] {
        let chars = Array(line)
        var found: [Amount] = []
        var i = 0
        while i < chars.count {
            guard isDigit(chars[i]) else {
                i += 1
                continue
            }
            let start = i
            var j = i
            var grouped = false
            while j < chars.count,
                isDigit(chars[j]) || (chars[j] == "," && j + 1 < chars.count && isDigit(chars[j + 1])) {
                if chars[j] == "," { grouped = true }
                j += 1
            }
            let whole = String(chars[start..<j]).replacingOccurrences(of: ",", with: "")
            var fraction = ""
            if j + 1 < chars.count, chars[j] == ".", isDigit(chars[j + 1]) {
                var k = j + 1
                while k < chars.count, isDigit(chars[k]) { k += 1 }
                fraction = String(chars[(j + 1)..<k])
                j = k
            }
            i = j

            let before: Character? = start > 0 ? chars[start - 1] : nil
            let beforeThat: Character? = start > 1 ? chars[start - 2] : nil
            let after: Character? = j < chars.count ? chars[j] : nil
            let afterThat: Character? = j + 1 < chars.count ? chars[j + 1] : nil
            let lead = String(chars[0..<start]).lowercased().trimmingCharacters(in: .whitespaces)
            let signed = lead.hasSuffix("rs") || lead.hasSuffix("rs.") || lead.hasSuffix("inr") || lead.hasSuffix("₹")

            if fraction.count > 2 || whole.count > 8 { continue }
            if let b = before {
                if b == "/" || b == ":" || b == "+" { continue }
                if (b == "-" || b == ".") && beforeThat.map(isDigit) == true { continue }
                if b.isLetter && !signed { continue }
            }
            var slashDash = false
            if let a = after {
                if a == "%" || a.isLetter { continue }
                if (a == "/" || a == ":" || a == "-" || a == ".") && afterThat.map(isDigit) == true { continue }
                slashDash = a == "/" && afterThat == "-"
            }
            let marked = !fraction.isEmpty || grouped || signed || slashDash
            // A plain run of six or more digits is a pin code or an id.
            if !marked && whole.count > 5 { continue }
            guard let rupees = Int(whole) else { continue }
            var paise = rupees * 100
            if fraction.count == 1, let tenth = Int(fraction) { paise += tenth * 10 }
            if fraction.count == 2, let hundredth = Int(fraction) { paise += hundredth }
            if paise > 0, paise <= maxPaise { found.append(Amount(paise: paise, marked: marked)) }
        }
        return found
    }

    /// One crore rupees: more than any shop bill.
    private static let maxPaise = 1_000_000_000

    /// A line that is only a sign and a number, such as "Rs. 450.00".
    private static func isAmountOnly(_ lowered: String) -> Bool {
        var rest = lowered
        for sign in ["rs.", "rs", "inr", "₹", "/-", ":"] { rest = rest.replacingOccurrences(of: sign, with: "") }
        return !rest.contains { $0.isLetter }
    }

    // MARK: - Total

    static func total(in lines: [String]) -> Int? {
        let lowered = lines.map { $0.lowercased() }
        let usable = lowered.indices.filter { !isIdentityLine(lowered[$0]) }

        let strong = usable.filter { index in strongWords.contains { lowered[index].contains($0) } }
        if let found = amountAtLabel(strong, lines: lines, lowered: lowered) { return found }

        let plain = usable.filter { index in
            lowered[index].contains("total") && !notTotalWords.contains { lowered[index].contains($0) }
        }
        if let found = amountAtLabel(plain, lines: lines, lowered: lowered) { return found }

        var largest: Int?
        for index in usable where !isSideLine(lowered[index]) {
            for amount in amounts(in: lines[index]) where amount.marked && amount.paise > (largest ?? 0) {
                largest = amount.paise
            }
        }
        if let largest { return largest }

        // Only a bare number on a line of its own, such as "450".
        for index in usable where !isSideLine(lowered[index]) {
            let line = lowered[index].trimmingCharacters(in: .whitespaces)
            guard line.allSatisfy(isDigit), line.count <= 5, !(line.count == 4 && line.hasPrefix("20")) else { continue }
            if let value = amounts(in: line).last { return value.paise }
        }
        return nil
    }

    /// The last labelled line that has an amount: on the line itself, else on
    /// one of the next two when that line is only an amount.
    private static func amountAtLabel(_ indices: [Int], lines: [String], lowered: [String]) -> Int? {
        for index in indices.reversed() {
            if let amount = amounts(in: lines[index]).last { return amount.paise }
            for next in (index + 1)..<min(index + 3, lines.count) where isAmountOnly(lowered[next]) {
                if let amount = amounts(in: lines[next]).first { return amount.paise }
            }
        }
        return nil
    }

    // MARK: - Shop

    private static let notShopTokens: Set<String> = [
        "invoice", "receipt", "memo", "gstin", "gst", "tel", "phone", "mob", "mobile", "ph", "email", "fssai",
        "cin", "date", "time", "table", "token", "order", "cashier", "customer", "thank", "thanks", "welcome",
        "www", "prop", "proprietor", "dealers", "dealer", "road", "rd", "street", "nagar", "near", "opp",
        "opposite", "behind", "floor", "plot", "society", "colony", "sector", "highway", "lane", "chowk",
        "complex", "gujarat", "india", "pin", "pincode", "tin", "lic",
    ]
    private static let plainHeaders: Set<String> = [
        "bill", "cash", "estimate", "original", "duplicate", "copy", "credit", "retail", "tax", "cash bill",
        "cash memo", "bill of supply", "customer copy", "tax invoice",
    ]
    private static let cityWords: Set<String> = [
        "ahmedabad", "surat", "vadodara", "rajkot", "gandhinagar", "mumbai", "delhi", "pune", "bhavnagar",
        "jamnagar", "anand", "nadiad", "bharuch", "navsari", "morbi",
    ]

    private static func isNotShop(_ line: String) -> Bool {
        let lowered = line.lowercased()
        let words = tokens(lowered)
        if lowered.contains("@") || lowered.contains(".com") || lowered.contains("shop no") { return true }
        if line.filter({ $0.isLetter }).count < 3 { return true }
        if line.filter({ isDigit($0) }).count >= 4 { return true }
        if words.contains(where: { notShopTokens.contains($0) || cityWords.contains($0) }) { return true }
        let phrase = words.joined(separator: " ")
        return plainHeaders.contains(phrase) || (words.count <= 2 && words.contains("bill"))
    }

    /// "SHREE KRISHNA SWEETS" becomes "Shree Krishna Sweets"; mixed case stays.
    private static func tidy(_ line: String) -> String {
        var name = line.trimmingCharacters(in: CharacterSet(charactersIn: " *-_=|.,:;~#"))
        let lowered = name.lowercased()
        for prefix in ["m/s.", "m/s", "ms."] where lowered.hasPrefix(prefix) {
            name = String(name.dropFirst(prefix.count)).trimmingCharacters(in: CharacterSet(charactersIn: " .:-"))
            break
        }
        guard !name.contains(where: { $0.isLowercase }) else { return name }
        return name.split(separator: " ").map { word in
            word.prefix(1).uppercased() + word.dropFirst().lowercased()
        }.joined(separator: " ")
    }

    static func shop(in lines: [ReceiptLine]) -> String? {
        let top = lines.prefix(8).map { ReceiptLine($0.text.trimmingCharacters(in: .whitespacesAndNewlines), height: $0.height) }
        let candidates = top.filter { !isNotShop($0.text) }.prefix(4)
        guard var best = candidates.first else { return nil }
        for line in candidates.dropFirst() where line.height > best.height + 0.0005 {
            best = line
        }
        let name = tidy(best.text)
        return name.isEmpty ? nil : name
    }

    // MARK: - Date

    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]

    private static let numericDate = try? NSRegularExpression(
        pattern: "(?<![0-9])([0-9]{1,2})[/\\-.]([0-9]{1,2})[/\\-.]([0-9]{4}|[0-9]{2})(?![0-9])")
    private static let dayMonthName = try? NSRegularExpression(
        pattern: "(?<![0-9])([0-9]{1,2})(?:st|nd|rd|th)?[\\s/\\-.,]*([A-Za-z]{3,9})[\\s/\\-.,]*([0-9]{4}|[0-9]{2})(?![0-9])")
    private static let monthNameDay = try? NSRegularExpression(
        pattern: "([A-Za-z]{3,9})\\.?\\s+([0-9]{1,2})(?:st|nd|rd|th)?,?\\s+([0-9]{4})(?![0-9])")

    /// The bill's date: a line that says "date" first, then any line. Day
    /// first, as written in India; nothing later than tomorrow.
    static func date(in lines: [String], now: Date, calendar: Calendar) -> Date? {
        let ordered = lines.filter { $0.lowercased().contains("date") } + lines.filter { !$0.lowercased().contains("date") }
        for line in ordered {
            for found in candidates(in: line) {
                if let date = make(found, now: now, calendar: calendar) { return date }
            }
        }
        return nil
    }

    private struct Parts {
        let day: Int
        let month: Int
        let year: Int
    }

    private static func monthNumber(_ word: String) -> Int? {
        let key = String(word.lowercased().prefix(3))
        guard let index = months.firstIndex(of: key) else { return nil }
        // "Mar" and "May" must be the month, not the start of another word.
        let full = word.lowercased()
        let names = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december", "sept"]
        return full.count <= 3 || names.contains(where: { $0.hasPrefix(full) }) ? index + 1 : nil
    }

    private static func year(_ text: String) -> Int? {
        guard let value = Int(text) else { return nil }
        return text.count == 2 ? 2000 + value : value
    }

    private static func candidates(in line: String) -> [Parts] {
        let text = line as NSString
        let whole = NSRange(location: 0, length: text.length)
        var found: [(Int, Parts)] = []
        func group(_ match: NSTextCheckingResult, _ n: Int) -> String { text.substring(with: match.range(at: n)) }

        for match in numericDate?.matches(in: line, range: whole) ?? [] {
            if let d = Int(group(match, 1)), let m = Int(group(match, 2)), let y = year(group(match, 3)) {
                found.append((match.range.location, Parts(day: d, month: m, year: y)))
            }
        }
        for match in dayMonthName?.matches(in: line, range: whole) ?? [] {
            if let d = Int(group(match, 1)), let m = monthNumber(group(match, 2)), let y = year(group(match, 3)) {
                found.append((match.range.location, Parts(day: d, month: m, year: y)))
            }
        }
        for match in monthNameDay?.matches(in: line, range: whole) ?? [] {
            if let m = monthNumber(group(match, 1)), let d = Int(group(match, 2)), let y = year(group(match, 3)) {
                found.append((match.range.location, Parts(day: d, month: m, year: y)))
            }
        }
        return found.sorted { $0.0 < $1.0 }.map { $0.1 }
    }

    private static func make(_ parts: Parts, now: Date, calendar: Calendar) -> Date? {
        guard (1...31).contains(parts.day), (1...12).contains(parts.month), parts.year >= 2000 else { return nil }
        var components = DateComponents()
        components.year = parts.year
        components.month = parts.month
        components.day = parts.day
        components.hour = 12
        guard let date = calendar.date(from: components) else { return nil }
        // 31/02 rolls over into March: that is not a date on the bill.
        let back = calendar.dateComponents([.year, .month, .day], from: date)
        guard back.year == parts.year, back.month == parts.month, back.day == parts.day else { return nil }
        let today = calendar.startOfDay(for: now)
        guard let dayAfterTomorrow = calendar.date(byAdding: .day, value: 2, to: today), date < dayAfterTomorrow else {
            return nil
        }
        return date
    }
}
