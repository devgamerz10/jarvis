import Foundation

/// A word the speech model gets wrong, and what he means by it.
public struct WordFix: Codable, Equatable, Identifiable, Sendable {
    public var heard: String
    public var meant: String
    public var addedAt: Date

    public init(heard: String, meant: String, addedAt: Date) {
        self.heard = heard
        self.meant = meant
        self.addedAt = addedAt
    }

    public var id: String { WordFixes.fold(heard) }
}

/// Puts right the words he has corrected before. Whole words only: "દેસિગ્નર" is fixed
/// in "દેસિગ્નરને" (a Gujarati ending), never in the middle of another word.
public enum WordFixes {
    private static let gujaratiEndings = ["ને", "નું", "નુ", "ની", "નો", "ના", "નાં", "માં", "થી"]
    private static let englishEndings = ["'s", "\u{2019}s"]

    /// Words that carry an amount, a day or the command itself. Swapping one of these in
    /// every later sentence would save wrong money or wrong times without a word said.
    private static let neverRemembered: Set<String> = [
        "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve",
        "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen", "twenty", "thirty",
        "forty", "fifty", "sixty", "seventy", "eighty", "ninety", "hundred", "thousand", "lakh", "crore", "half",
        "today", "tomorrow", "yesterday", "morning", "afternoon", "evening", "night", "am", "pm", "noon",
        "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
        "remind", "reminder", "meeting", "note", "call", "message", "spent", "paid", "received", "cancel",
        "yes", "no", "not", "the", "and", "for", "from", "with", "to", "on", "in", "at", "me", "my",
        "આજે", "કાલે", "પરમદિવસે", "સવારે", "બપોરે", "સાંજે", "રાત્રે", "વાગ્યે", "વાગે",
        "સોમવારે", "મંગળવારે", "બુધવારે", "ગુરુવારે", "શુક્રવારે", "શનિવારે", "રવિવારે",
        "યાદ", "મીટિંગ", "ફોન", "રૂપિયા", "રૂપિયો", "ખર્ચ", "હા", "ના", "નહીં", "મને", "અને", "માટે",
    ]

    static func fold(_ word: String) -> String { word.lowercased() }

    /// The text with every remembered word put right.
    public static func apply(_ fixes: [WordFix], to text: String) -> String {
        guard !fixes.isEmpty, !text.isEmpty else { return text }
        let table = Dictionary(fixes.map { (fold($0.heard), $0.meant) }, uniquingKeysWith: { _, last in last })
        var result = ""
        var token = ""
        for character in text {
            if character.isWhitespace {
                result += fixed(token, table)
                token = ""
                result.append(character)
            } else {
                token.append(character)
            }
        }
        return result + fixed(token, table)
    }

    /// One correction made in one piece of text.
    public static func replace(_ heard: String, with meant: String, in text: String) -> String {
        apply([WordFix(heard: heard, meant: meant, addedAt: Date(timeIntervalSince1970: 0))], to: text)
    }

    /// The word without the marks around it: "“Rao,”" gives "Rao".
    public static func bare(_ token: String) -> String {
        parts(token).word
    }

    /// The list after one more correction; newest first. Correcting a correction changes
    /// the old one, so a slip does not stay behind.
    public static func learned(_ heard: String, meant: String, at now: Date, into fixes: [WordFix]) -> [WordFix] {
        let heard = bare(heard)
        let meant = meant.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !heard.isEmpty, !meant.isEmpty, canRemember(heard) else { return fixes }
        var next = fixes.map { fix -> WordFix in
            guard fold(fix.meant) == fold(heard) else { return fix }
            return WordFix(heard: fix.heard, meant: meant, addedAt: now)
        }
        next.removeAll { fold($0.heard) == fold(heard) }
        next.insert(WordFix(heard: heard, meant: meant, addedAt: now), at: 0)
        return next.filter { $0.heard != $0.meant }
    }

    /// False for numbers, days and the words commands are made of.
    public static func canRemember(_ heard: String) -> Bool {
        let word = bare(heard)
        guard word.count >= 2, !word.contains(where: { $0.isNumber }) else { return false }
        guard !neverRemembered.contains(fold(word)) else { return false }
        return Gujarati.numberParts(Gujarati.key(word)) == nil
    }

    /// Names he already has that look like the word that was heard, closest first.
    public static func suggestions(for heard: String, names: [String], limit: Int = 4) -> [String] {
        let word = bare(heard)
        let target = fold(Gujarati.isGujarati(word) ? Gujarati.romanise(word) : word)
        guard target.count >= 3 else { return [] }
        var seen: Set<String> = [fold(word)]
        var found: [(name: String, distance: Int)] = []
        for part in names.flatMap({ $0.split(whereSeparator: { $0.isWhitespace }) }) {
            let name = bare(String(part))
            guard name.count >= 3, seen.insert(fold(name)).inserted else { continue }
            let distance = ClientMatch.editDistance(target, fold(name))
            if distance <= max(1, max(target.count, name.count) / 3) { found.append((name, distance)) }
        }
        return found.sorted { ($0.distance, $0.name) < ($1.distance, $1.name) }.prefix(limit).map { $0.name }
    }

    // MARK: - One word

    private static func parts(_ token: String) -> (lead: String, word: String, tail: String) {
        func counts(_ character: Character) -> Bool { character.isLetter || character.isNumber }
        guard let first = token.firstIndex(where: counts), let last = token.lastIndex(where: counts) else {
            return (token, "", "")
        }
        let end = token.index(after: last)
        return (String(token[..<first]), String(token[first..<end]), String(token[end...]))
    }

    private static func fixed(_ token: String, _ table: [String: String]) -> String {
        let (lead, word, tail) = parts(token)
        guard !word.isEmpty else { return token }
        if let meant = table[fold(word)] { return lead + meant + tail }
        let endings = Gujarati.isGujarati(word) ? gujaratiEndings : englishEndings
        for ending in endings where word.count > ending.count && word.hasSuffix(ending) {
            let base = String(word.dropLast(ending.count))
            if let meant = table[fold(base)] { return lead + meant + ending + tail }
        }
        return token
    }
}

extension Recap {
    /// The same recap with one word put right everywhere in it.
    public func fixing(_ heard: String, to meant: String) -> Recap {
        fixing([WordFix(heard: heard, meant: meant, addedAt: startedAt)])
    }

    public func fixing(_ fixes: [WordFix]) -> Recap {
        var recap = self
        recap.title = WordFixes.apply(fixes, to: title)
        recap.transcript = WordFixes.apply(fixes, to: transcript)
        recap.summary = summary.map { WordFixes.apply(fixes, to: $0) }
        recap.actions = actions.map { WordFixes.apply(fixes, to: $0) }
        for index in recap.lines.indices {
            recap.lines[index].text = WordFixes.apply(fixes, to: recap.lines[index].text)
        }
        for index in recap.promises.indices {
            recap.promises[index].text = WordFixes.apply(fixes, to: recap.promises[index].text)
        }
        return recap
    }
}
