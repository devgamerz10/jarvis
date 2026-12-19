import Foundation

// Phase 3, Capture: business cards, bills and photo notes. The app reads the
// text from a photo; these rules sort it. Phones, emails, links and dates come
// from NSDataDetector in the app; amounts come from the rules below. The model
// may only pick which recognised line is the name, company and job title.

/// What Jarvis was asked to capture.
public enum CaptureCommand: String, Codable, Equatable, Sendable {
    case card
    case bill
    case photoNote

    private static let leadingFillers: Set<String> = ["jarvis", "please", "hey", "ok", "okay", "now"]
    private static let trailingFillers: Set<String> = ["please", "now", "jarvis"]
    private static let determiners: Set<String> = ["this", "a", "the", "my", "that"]

    /// "scan card", "scan this business card", "scan bill", "scan receipt", "photo note".
    /// The whole sentence must be the command; anything more returns nil.
    public static func parse(_ text: String) -> CaptureCommand? {
        var words = text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        while let first = words.first, leadingFillers.contains(first) { words.removeFirst() }
        while let last = words.last, trailingFillers.contains(last) { words.removeLast() }
        guard !words.isEmpty else { return nil }

        if words[0] == "scan" {
            var rest = Array(words.dropFirst())
            if let first = rest.first, determiners.contains(first) { rest.removeFirst() }
            switch rest {
            case ["card"], ["business", "card"], ["visiting", "card"]: return .card
            case ["bill"], ["receipt"]: return .bill
            default: return nil
            }
        }

        var rest = words
        if let first = rest.first, ["take", "new", "add", "make"].contains(first) { rest.removeFirst() }
        if rest.first == "a" { rest.removeFirst() }
        return rest == ["photo", "note"] ? .photoNote : nil
    }
}

/// The details read from a business card.
public struct CardFields: Codable, Equatable, Sendable {
    public var name: String?
    public var company: String?
    public var title: String?
    public var phones: [String]
    public var emails: [String]
    public var website: String?
    public var address: String?

    public init(
        name: String? = nil,
        company: String? = nil,
        title: String? = nil,
        phones: [String] = [],
        emails: [String] = [],
        website: String? = nil,
        address: String? = nil
    ) {
        self.name = name
        self.company = company
        self.title = title
        self.phones = phones
        self.emails = emails
        self.website = website
        self.address = address
    }

    /// True when nothing at all was read.
    public var isEmpty: Bool {
        name == nil && company == nil && title == nil && phones.isEmpty && emails.isEmpty && website == nil
            && address == nil
    }

    /// The card after its back was read too: the front keeps what it has, the back
    /// fills what is missing, and phones and emails from both sides are kept once each.
    public func adding(back: CardFields) -> CardFields {
        var merged = self
        merged.name = name ?? back.name
        merged.company = company ?? back.company
        merged.title = title ?? back.title
        merged.website = website ?? back.website
        merged.address = address ?? back.address
        for phone in back.phones where !merged.phones.contains(phone) { merged.phones.append(phone) }
        for email in back.emails where !merged.emails.contains(where: { $0.lowercased() == email.lowercased() }) {
            merged.emails.append(email)
        }
        return merged
    }

    /// The fields cleaned up for showing, using the card's recognised `lines`:
    /// - a name or company printed in capitals is written normally ("DHARMESH" to "Dharmesh");
    /// - a company split over two lines by its logo is joined ("AMISHA" + "CONSULTANCY");
    /// - a slogan picked as the job title is dropped;
    /// - a symbol read in front of the address (a map pin) is removed.
    public func tidied(lines: [String]) -> CardFields {
        var result = self
        let clean = lines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }

        if let role = result.title {
            let slogan = role.hasSuffix("...") || role.hasSuffix("\u{2026}") || role.hasSuffix("..")
            // A long line is only judged on a fresh scan; a saved title is left alone.
            let long = !lines.isEmpty && role.split(separator: " ").count > 4 && !Self.hasTitleWord(role)
            if slogan || long { result.title = nil }
        }

        if let firm = result.company, firm.split(separator: " ").count == 1,
           let index = clean.firstIndex(of: firm), index > 0 {
            let above = clean[index - 1]
            let wordCount = above.split(separator: " ").count
            let lettersOnly = !above.isEmpty && above.allSatisfy { $0.isLetter || $0 == " " || $0 == "&" }
            if (1...2).contains(wordCount), lettersOnly, above != result.name, above != result.title {
                result.company = above + " " + firm
            }
        }

        result.name = result.name.map(Self.normalCase)
        result.company = result.company.map(Self.normalCase)
        if let place = result.address {
            let trimmed = String(place.drop(while: { !$0.isLetter && !$0.isNumber }))
            result.address = trimmed.isEmpty ? nil : trimmed
        }
        return result
    }

    /// Words printed all in capitals become capitalised words; anything else is left alone.
    static func normalCase(_ text: String) -> String {
        let letters = text.filter { $0.isLetter }
        guard letters.count >= 3, letters == letters.uppercased() else { return text }
        return text.split(separator: " ").map { word -> String in
            // Initials and joined letters ("K.R.", "L&T") and abbreviations stay as printed.
            if word.contains(".") || word.contains("&") { return String(word) }
            let bare = String(word.filter { $0.isLetter })
            let noVowel = !bare.contains { "AEIOU".contains($0) }
            if bare.count <= 5, ["IT", "ITC", "IIT", "IIM", "SBI", "ICICI", "UAE", "USA", "UK", "LLP", "LLC"].contains(bare) {
                return String(word)
            }
            if bare.count >= 2, bare.count <= 4, noVowel, !["MR", "MRS", "DR", "MS", "PVT", "LTD"].contains(bare) {
                return String(word)
            }
            // A capital after an apostrophe too: "D'SOUZA" is "D'Souza".
            return word.split(separator: "'", omittingEmptySubsequences: false).map { part in
                part.prefix(1).uppercased() + part.dropFirst().lowercased()
            }.joined(separator: "'")
        }.joined(separator: " ")
    }

    private static let titleWords: Set<String> = [
        "director", "manager", "head", "founder", "ceo", "cfo", "coo", "cto", "md", "partner",
        "engineer", "consultant", "advisor", "adviser", "officer", "executive", "president",
        "proprietor", "owner", "analyst", "designer", "lead", "architect", "specialist",
        "chairman", "chairperson", "secretary", "accountant", "planner", "agent",
        "representative", "coordinator", "supervisor", "developer", "sales", "marketing", "purchase",
    ]

    private static let companyWords: Set<String> = [
        "ltd", "limited", "pvt", "private", "llp", "llc", "inc", "corp", "corporation", "company",
        "co", "group", "industries", "enterprises", "technologies", "technology", "solutions",
        "traders", "trading", "associates", "bank", "capital", "ventures", "textiles", "exports",
        "imports", "services", "systems", "labs", "studio", "agency", "consultancy", "consultants",
        "partners", "holdings", "foods", "pharma", "motors", "infotech", "software",
        "international", "global",
    ]

    /// The rule-based reading used when the on-device model is unavailable.
    /// `lines` are the recognised lines, top to bottom; `phones`, `emails` and
    /// `urls` are what the app's data detector found in them.
    public static func fromLines(_ lines: [String], phones: [String], emails: [String], urls: [String]) -> CardFields {
        let candidates = lines
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !isContactLine($0, phones: phones, emails: emails, urls: urls) }

        var title = candidates.first { hasTitleWord($0) && !hasCompanyWord($0) }
        let company = candidates.first { $0 != title && hasCompanyWord($0) }
        if title == nil {
            title = candidates.first { $0 != company && hasTitleWord($0) }
        }
        let name = candidates.first { $0 != title && $0 != company && looksLikeName($0) }

        return CardFields(
            name: name,
            company: company,
            title: title,
            phones: phones,
            emails: emails,
            website: urls.first,
            address: address(in: lines, phones: phones, emails: emails, urls: urls))
    }

    private static let addressWords: Set<String> = [
        "road", "rd", "street", "st", "lane", "marg", "nagar", "society", "soc", "colony", "floor",
        "plot", "block", "sector", "phase", "near", "nr", "opp", "opposite", "behind", "beside",
        "complex", "tower", "towers", "plaza", "arcade", "chambers", "building", "bldg", "estate",
        "market", "chowk", "circle", "char", "rasta", "gidc", "park", "shop", "office", "house",
        "apartment", "apartments", "residency", "village", "taluka", "dist", "district", "highway",
        "bazaar", "bazar", "mill", "compound", "wing", "gate", "station", "india", "gujarat",
        "surat", "ahmedabad", "vadodara", "rajkot", "mumbai", "maharashtra", "delhi", "pune",
    ]

    /// The postal address: every line with an address word or a six-digit pin code that
    /// is not a phone, email or link, joined top to bottom. Nil when there is none.
    public static func address(in lines: [String], phones: [String], emails: [String], urls: [String]) -> String? {
        var parts: [String] = []
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = line.lowercased()
            if line.isEmpty || lower.contains("@") || lower.contains("www.") || lower.contains("http") { continue }
            if urls.contains(where: { !$0.isEmpty && lower.contains($0.lowercased()) }) { continue }
            let lineDigits = digits(line)
            if phones.contains(where: { digits($0).count >= 5 && lineDigits.contains(digits($0)) }) { continue }
            let lineWords = words(line)
            let hasWord = lineWords.contains { addressWords.contains($0) }
            let hasPin = lineWords.contains { $0.count == 6 && $0.allSatisfy { $0.isASCII && $0.isNumber } }
                || zip(lineWords, lineWords.dropFirst()).contains { pair in
                    pair.0.count == 3 && pair.1.count == 3 && (pair.0 + pair.1).allSatisfy { $0.isASCII && $0.isNumber }
                }
            // A long run of digits is a phone number the detector missed, unless the line is
            // plainly an address ("Plot 1234, GIDC, Surat 394221").
            if lineDigits.count >= 10 && !(hasWord && hasPin) { continue }
            // An address word alone is not enough ("Print House"): it needs a number or a comma too.
            guard hasPin || (hasWord && (!lineDigits.isEmpty || line.contains(","))) else { continue }
            parts.append(line.trimmingCharacters(in: CharacterSet(charactersIn: ", ")))
        }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    /// The recognised line that `answer` names, or nil when the answer is not
    /// one of the lines (the model may not invent or merge text).
    public static func pick(_ answer: String, from lines: [String]) -> String? {
        let wanted = normalised(answer)
        guard !wanted.isEmpty else { return nil }
        return lines
            .first { normalised($0) == wanted }?
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Helpers

    private static func normalised(_ text: String) -> String {
        text.lowercased()
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private static func words(_ line: String) -> [String] {
        line.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }

    private static func hasTitleWord(_ line: String) -> Bool {
        words(line).contains { titleWords.contains($0) }
    }

    private static func hasCompanyWord(_ line: String) -> Bool {
        line.contains("&") || words(line).contains { companyWords.contains($0) }
    }

    private static func digits(_ text: String) -> String {
        String(text.filter { $0.isASCII && $0.isNumber })
    }

    private static func isContactLine(_ line: String, phones: [String], emails: [String], urls: [String]) -> Bool {
        let lower = line.lowercased()
        if lower.contains("@") || lower.contains("www.") || lower.contains("http") { return true }
        for email in emails where !email.isEmpty && lower.contains(email.lowercased()) { return true }
        for url in urls where !url.isEmpty && lower.contains(url.lowercased()) { return true }
        let lineDigits = digits(line)
        for phone in phones {
            let phoneDigits = digits(phone)
            if phoneDigits.count >= 5 && lineDigits.contains(phoneDigits) { return true }
        }
        // Pin codes, phone fragments and street numbers.
        return lineDigits.count >= 5
    }

    /// Two to four words made only of letters, dots, apostrophes and hyphens.
    private static func looksLikeName(_ line: String) -> Bool {
        let parts = line.split(separator: " ").map(String.init)
        guard (2...4).contains(parts.count) else { return false }
        let allowed = CharacterSet.letters.union(CharacterSet(charactersIn: ".'-"))
        for part in parts {
            guard let first = part.unicodeScalars.first, CharacterSet.letters.contains(first) else { return false }
            if !part.unicodeScalars.allSatisfy({ allowed.contains($0) }) { return false }
        }
        return line.filter { $0.isLetter }.count >= 3
    }
}

/// Rules for reading a bill. Amounts are whole paise.
public enum BillRules {
    /// Lines that name the final amount, strongest first.
    private static let strongTotalWords = [
        "grand total", "net payable", "amount due", "amount payable", "total payable", "total due",
        "balance due", "net amount", "net total", "bill amount", "total amount",
    ]

    /// Lines with "total" that are not the amount paid.
    private static let notTheTotal = [
        "sub total", "subtotal", "sub-total", "total qty", "total quantity", "total items", "total item",
        "total tax", "total gst", "total discount", "total saving",
    ]

    /// Lines whose numbers are never the amount paid, skipped when guessing the
    /// largest amount: whole words, then marks found anywhere in the line.
    private static let notAmountWords: Set<String> = [
        "invoice", "inv", "phone", "ph", "tel", "mob", "mobile", "contact", "date", "time", "table",
        "order", "token", "pin", "pincode", "fssai", "cin", "card", "upi", "qty",
    ]
    private static let notAmountMarks = ["bill no", "receipt no", "no.", "gst", "#", "a/c"]

    private static func isNotAnAmountLine(_ lowered: String) -> Bool {
        if notAmountMarks.contains(where: { lowered.contains($0) }) { return true }
        return lowered
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .contains { notAmountWords.contains($0) }
    }

    private static let genericHeaders: Set<String> = [
        "tax invoice", "invoice", "receipt", "cash memo", "bill", "retail invoice", "original",
        "duplicate", "estimate", "cash bill", "bill of supply", "welcome", "thank you",
    ]

    private static func isDigit(_ c: Character) -> Bool { c.isASCII && c.isNumber }

    /// Every amount on one line, in paise, left to right. Dates, times, phone
    /// fragments, percentages and codes mixed with letters are not amounts.
    public static func amounts(in line: String) -> [Int] {
        let chars = Array(line)
        var found: [Int] = []
        var i = 0
        while i < chars.count {
            guard isDigit(chars[i]) else {
                i += 1
                continue
            }
            let start = i
            var j = i
            while j < chars.count,
                isDigit(chars[j]) || (chars[j] == "," && j + 1 < chars.count && isDigit(chars[j + 1])) {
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

            if fraction.count > 2 || whole.isEmpty || whole.count > 8 { continue }
            if let b = before {
                if b == "/" || b == ":" || b == "+" { continue }
                if (b == "-" || b == ".") && beforeThat.map(isDigit) == true { continue }
                if b.isLetter {
                    let lead = String(chars[0..<start]).lowercased()
                    if !(lead.hasSuffix("rs") || lead.hasSuffix("inr")) { continue }
                }
            }
            if let a = after {
                if a == "%" || a.isLetter { continue }
                if (a == "/" || a == ":" || a == "-" || a == ".") && afterThat.map(isDigit) == true { continue }
            }
            guard let rupees = Int(whole) else { continue }
            var paise = rupees * 100
            if fraction.count == 1, let tenth = Int(fraction) { paise += tenth * 10 }
            if fraction.count == 2, let hundredth = Int(fraction) { paise += hundredth }
            found.append(paise)
        }
        return found
    }

    /// The amount a line states: the last one on it, so "Total 3 450.00" is 450.
    public static func amount(in line: String) -> Int? {
        amounts(in: line).last { $0 > 0 }
    }

    /// The bill's total: the amount on or just after the strongest total line
    /// ("grand total", "net payable", "amount due", then "total"); otherwise
    /// the largest amount on the bill.
    public static func total(in lines: [String]) -> Int? {
        let lowered = lines.map { $0.lowercased() }

        let strong = lowered.indices.filter { index in
            strongTotalWords.contains { lowered[index].contains($0) }
        }
        if let amount = amountAt(strong, in: lines) { return amount }

        let plain = lowered.indices.filter { index in
            lowered[index].contains("total") && !notTheTotal.contains { lowered[index].contains($0) }
        }
        if let amount = amountAt(plain, in: lines) { return amount }

        var largest: Int?
        for (index, line) in lines.enumerated() {
            if isNotAnAmountLine(lowered[index]) { continue }
            for amount in amounts(in: line) where amount > (largest ?? 0) {
                largest = amount
            }
        }
        return largest
    }

    /// The last matching line that gives an amount, on the line itself or on one of the next two.
    private static func amountAt(_ indices: [Int], in lines: [String]) -> Int? {
        for index in indices.reversed() {
            if let found = amount(in: lines[index]) { return found }
            for next in (index + 1)..<min(index + 3, lines.count) {
                if let found = amount(in: lines[next]) { return found }
            }
        }
        return nil
    }

    /// The shop: the first line with more letters than digits that is not a
    /// heading such as "Tax invoice". "Welcome to " is dropped.
    public static func merchant(in lines: [String]) -> String? {
        for raw in lines {
            var line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let letters = line.filter { $0.isLetter }.count
            let digitCount = line.filter(isDigit).count
            guard letters >= 2, letters > digitCount else { continue }
            if line.lowercased().hasPrefix("welcome to ") {
                line = String(line.dropFirst("welcome to ".count)).trimmingCharacters(in: .whitespaces)
            }
            let key = line.lowercased()
                .components(separatedBy: CharacterSet.letters.inverted)
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            if key.isEmpty || genericHeaders.contains(key) { continue }
            return line
        }
        return nil
    }

    /// "₹1,250", "₹1,25,000.50" (Indian grouping). With `symbol` false: "1,250".
    public static func rupees(_ paise: Int, symbol: Bool = true) -> String {
        let sign = paise < 0 ? "-" : ""
        let magnitude = paise.magnitude
        let whole = magnitude / 100
        let part = magnitude % 100
        var text = (symbol ? "₹" : "") + grouped(whole)
        if part != 0 {
            text += "." + (part < 10 ? "0\(part)" : "\(part)")
        }
        return sign + text
    }

    private static func grouped(_ number: UInt) -> String {
        let digits = String(number)
        guard digits.count > 3 else { return digits }
        var head = String(digits.dropLast(3))
        var groups = [String(digits.suffix(3))]
        while head.count > 2 {
            groups.insert(String(head.suffix(2)), at: 0)
            head = String(head.dropLast(2))
        }
        if !head.isEmpty { groups.insert(head, at: 0) }
        return groups.joined(separator: ",")
    }
}

/// What Jarvis says about a capture.
public enum CapturePhrases {
    public static func opening(_ command: CaptureCommand) -> String {
        switch command {
        case .card: return "Opening the camera for the card."
        case .bill: return "Opening the camera for the bill."
        case .photoNote: return "Opening the camera for a photo note."
        }
    }

    public static func cardSaved(name: String?) -> String {
        guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
            return "Saved the card."
        }
        return "Saved the card for \(name)."
    }

    public static func billSaved(paise: Int, merchant: String?) -> String {
        let amount = BillRules.rupees(paise)
        guard let merchant = merchant?.trimmingCharacters(in: .whitespacesAndNewlines), !merchant.isEmpty else {
            return "Saved a bill of \(amount)."
        }
        return "Saved a bill of \(amount) from \(merchant)."
    }

    public static let photoNoteSaved = "Saved the photo note."
    public static let nothingRead = "I could not read any text in that photo."
}
