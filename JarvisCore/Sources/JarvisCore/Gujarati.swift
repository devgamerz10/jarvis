import Foundation

/// Gujarati in and out. The speech model writes Gujarati script with no punctuation,
/// English words spelt in Gujarati letters and about one word in five slightly off,
/// so nothing here compares spellings directly: every word is first folded to a `key`.
///
/// This file holds the script, the number words and the names; `GujaratiCommand.swift`
/// turns a spoken command into the English the parsers read, and `GujaratiPhrases.swift`
/// holds what Jarvis says back.
public enum Gujarati: Sendable {

    // MARK: - Script

    static func isGujaratiScalar(_ scalar: Unicode.Scalar) -> Bool {
        scalar.value >= 0x0A80 && scalar.value <= 0x0AFF
    }

    /// Consonants only: ક (0A95) to હ (0AB9).
    static func isConsonant(_ scalar: Unicode.Scalar) -> Bool {
        scalar.value >= 0x0A95 && scalar.value <= 0x0AB9
    }

    private static func isDigit(_ scalar: Unicode.Scalar) -> Bool {
        (scalar.value >= 48 && scalar.value <= 57) || (scalar.value >= 0x0AE6 && scalar.value <= 0x0AEF)
    }

    private static func isLatinLetter(_ scalar: Unicode.Scalar) -> Bool {
        (scalar.value >= 65 && scalar.value <= 90) || (scalar.value >= 97 && scalar.value <= 122)
    }

    /// True when the text is mostly Gujarati script. Letters are counted, not vowel
    /// signs, and a Gujarati word has about half the letters of its Latin spelling.
    public static func isGujarati(_ text: String) -> Bool {
        var gujarati = 0
        var latin = 0
        for scalar in text.unicodeScalars {
            if scalar.value >= 0x0A85 && scalar.value <= 0x0AB9 {
                gujarati += 1
            } else if isLatinLetter(scalar) {
                latin += 1
            }
        }
        return gujarati > 0 && gujarati * 2 >= latin
    }

    // MARK: - Words

    /// One spoken word: as heard, and folded for comparing.
    struct Word: Equatable, Sendable {
        let raw: String
        let key: String

        init(_ raw: String) {
            self.raw = raw
            self.key = Gujarati.key(raw)
        }
    }

    static func string(_ scalars: [Unicode.Scalar]) -> String {
        var view = String.UnicodeScalarView()
        view.append(contentsOf: scalars)
        return String(view)
    }

    /// Spellings the ear cannot tell apart, folded to one: long and short i and u,
    /// the three s sounds, ળ and લ, ણ and ન, the English-only vowels.
    private static let folds: [UInt32: UInt32] = [
        0x0A88: 0x0A87, 0x0A8A: 0x0A89, 0x0AC0: 0x0ABF, 0x0AC2: 0x0AC1,
        0x0A8D: 0x0A8F, 0x0A90: 0x0A8F, 0x0AC5: 0x0AC7, 0x0AC8: 0x0AC7,
        0x0A91: 0x0A93, 0x0A94: 0x0A93, 0x0AC9: 0x0ACB, 0x0ACC: 0x0ACB,
        0x0AB6: 0x0AB8, 0x0AB7: 0x0AB8,
        0x0AB3: 0x0AB2,
        0x0AA3: 0x0AA8, 0x0A99: 0x0AA8, 0x0A9E: 0x0AA8,
    ]

    private static let virama: UInt32 = 0x0ACD
    /// ન and મ, the nasals left after folding.
    private static let nasals: Set<UInt32> = [0x0AA8, 0x0AAE]
    /// ય ર લ વ હ ન મ: a nasal before one of these is a real sound ("ન્યુ", "જન્મ").
    private static let softConsonants: Set<UInt32> = [0x0AAF, 0x0AB0, 0x0AB2, 0x0AB5, 0x0AB9, 0x0AA8, 0x0AAE]

    /// The form words are compared in. Besides the folds, the anusvara and a nasal
    /// written before a stop are dropped ("મીટિંગ", "મિટીંગ" and "મીટીન્ગ" are one word),
    /// and a doubled consonant counts once ("પચ્ચીસ", "પચીસ").
    static func key(_ word: String) -> String {
        var folded: [Unicode.Scalar] = []
        for scalar in word.unicodeScalars {
            var value = scalar.value
            // joiners, candrabindu, anusvara, nukta
            if value == 0x200C || value == 0x200D || value == 0x0A81 || value == 0x0A82 || value == 0x0ABC {
                continue
            }
            if value >= 65 && value <= 90 { value += 32 }
            value = folds[value] ?? value
            folded.append(Unicode.Scalar(value) ?? scalar)
        }
        var out: [Unicode.Scalar] = []
        var index = 0
        while index < folded.count {
            let scalar = folded[index]
            if index + 2 < folded.count, folded[index + 1].value == virama {
                let next = folded[index + 2]
                let doubled = next == scalar
                let nasalBeforeStop = nasals.contains(scalar.value) && isConsonant(next)
                    && !softConsonants.contains(next.value)
                if doubled || nasalBeforeStop {
                    index += 2
                    continue
                }
            }
            out.append(scalar)
            index += 1
        }
        return string(out)
    }

    static func keys(_ words: [String]) -> Set<String> {
        Set(words.map(key))
    }

    static func keyed<Value>(_ table: [String: Value]) -> [String: Value] {
        var out: [String: Value] = [:]
        for (word, value) in table { out[key(word)] = value }
        return out
    }

    // A consonant with its vowel sign is one Character, so prefixes and endings are
    // compared scalar by scalar; `hasPrefix` and `hasSuffix` would miss "વાગ" in "વાગ્યે".

    static func begins(_ word: String, with lead: String) -> Bool {
        word.unicodeScalars.starts(with: lead.unicodeScalars)
    }

    /// What follows `lead` in `word`, or nil when the word does not begin with it.
    static func rest(_ word: String, after lead: String) -> String? {
        guard begins(word, with: lead) else { return nil }
        return string(Array(word.unicodeScalars.dropFirst(lead.unicodeScalars.count)))
    }

    /// `word` without `ending`, or nil when it does not end so or nothing would be left.
    static func stem(_ word: String, minus ending: String) -> String? {
        let scalars = Array(word.unicodeScalars)
        let tail = Array(ending.unicodeScalars)
        guard scalars.count > tail.count, Array(scalars.suffix(tail.count)) == tail else { return nil }
        return string(Array(scalars.dropLast(tail.count)))
    }

    /// The words of a sentence. Gujarati digits become ASCII, "2,000" loses its comma,
    /// "4:30" stays whole, and every other mark is a space.
    static func words(_ text: String) -> [Word] {
        let scalars = Array(text.unicodeScalars)
        var cleaned: [Unicode.Scalar] = []
        for (index, scalar) in scalars.enumerated() {
            let value = scalar.value
            if value >= 0x0AE6 && value <= 0x0AEF {
                cleaned.append(Unicode.Scalar(value - 0x0AE6 + 48) ?? scalar)
            } else if isGujaratiScalar(scalar) || value == 0x200C || value == 0x200D
                        || isLatinLetter(scalar) || isDigit(scalar) {
                cleaned.append(scalar)
            } else if value == 0x20B9 {
                cleaned.append(contentsOf: " રૂપિયા ".unicodeScalars)
            } else if value == 58 || value == 46 || value == 44,
                      index > 0, index + 1 < scalars.count,
                      isDigit(scalars[index - 1]), isDigit(scalars[index + 1]) {
                if value != 44 { cleaned.append(scalar) }
            } else {
                cleaned.append(" ")
            }
        }
        return string(cleaned).split(separator: " ").map { Word(String($0)) }
    }

    // MARK: - Number words

    /// Zero to ninety-nine. Gujarati has a word of its own for each.
    static let numberWords: [String] = [
        "શૂન્ય", "એક", "બે", "ત્રણ", "ચાર", "પાંચ", "છ", "સાત", "આઠ", "નવ",
        "દસ", "અગિયાર", "બાર", "તેર", "ચૌદ", "પંદર", "સોળ", "સત્તર", "અઢાર", "ઓગણીસ",
        "વીસ", "એકવીસ", "બાવીસ", "ત્રેવીસ", "ચોવીસ", "પચ્ચીસ", "છવ્વીસ", "સત્તાવીસ", "અઠ્ઠાવીસ", "ઓગણત્રીસ",
        "ત્રીસ", "એકત્રીસ", "બત્રીસ", "તેત્રીસ", "ચોત્રીસ", "પાંત્રીસ", "છત્રીસ", "સાડત્રીસ", "આડત્રીસ", "ઓગણચાલીસ",
        "ચાલીસ", "એકતાલીસ", "બેતાલીસ", "ત્રેતાલીસ", "ચુંમાલીસ", "પિસ્તાલીસ", "છેતાલીસ", "સુડતાલીસ", "અડતાલીસ", "ઓગણપચાસ",
        "પચાસ", "એકાવન", "બાવન", "ત્રેપન", "ચોપન", "પંચાવન", "છપ્પન", "સત્તાવન", "અઠ્ઠાવન", "ઓગણસાઠ",
        "સાઠ", "એકસઠ", "બાસઠ", "ત્રેસઠ", "ચોસઠ", "પાંસઠ", "છાસઠ", "સડસઠ", "અડસઠ", "અગણોસિત્તેર",
        "સિત્તેર", "એકોતેર", "બોતેર", "તોતેર", "ચુમોતેર", "પંચોતેર", "છોતેર", "સિત્યોતેર", "ઇઠ્યોતેર", "ઓગણાએંસી",
        "એંસી", "એક્યાસી", "બ્યાસી", "ત્યાસી", "ચોર્યાસી", "પંચાસી", "છ્યાસી", "સિત્યાસી", "ઈઠ્યાસી", "નેવ્યાસી",
        "નેવું", "એકાણું", "બાણું", "ત્રાણું", "ચોરાણું", "પંચાણું", "છન્નું", "સત્તાણું", "અઠ્ઠાણું", "નવ્વાણું",
    ]

    /// Other spellings the speech model writes for the same numbers.
    private static let numberVariants: [String: Int] = [
        "અગ્યાર": 11, "ચઉદ": 14, "ઓગણીશ": 19, "તેતાલીસ": 43, "ચુંવાળીસ": 44, "ચુમ્માલીસ": 44,
        "પીસ્તાળીસ": 45, "સુડતાળીસ": 47, "ઓગણસિત્તેર": 69, "અગણોતેર": 69, "ઓગણોતેર": 69,
        "ચુંમોતેર": 74, "સિત્તોતેર": 77, "અઠ્યોતેર": 78, "ઓગણએંસી": 79, "ઓગણ્યાએંસી": 79,
        "છયાસી": 86, "અઠ્યાસી": 88, "નેવુ": 90, "છન્નુ": 96, "નવાણું": 99,
    ]

    static let smallNumbers: [String: Int] = {
        var table: [String: Int] = [:]
        for (value, word) in numberWords.enumerated() { table[key(word)] = value }
        for (word, value) in numberVariants { table[key(word)] = value }
        return table
    }()

    /// English numbers as he says them, written in Gujarati letters.
    static let englishNumbers: [String: Int] = keyed([
        "ઝીરો": 0, "વન": 1, "ટુ": 2, "થ્રી": 3, "ફોર": 4, "ફાઇવ": 5, "ફાયવ": 5, "સિક્સ": 6,
        "સેવન": 7, "એઇટ": 8, "નાઇન": 9, "નાયન": 9, "ટેન": 10, "ઇલેવન": 11, "ટ્વેલ્વ": 12,
        "ટ્વેલ": 12, "થર્ટીન": 13, "ફોર્ટીન": 14, "ફિફ્ટીન": 15, "સિક્સ્ટીન": 16, "સેવન્ટીન": 17,
        "એઇટીન": 18, "નાઇન્ટીન": 19, "ટ્વેન્ટી": 20, "થર્ટી": 30, "ફોર્ટી": 40, "ફિફ્ટી": 50,
        "સિક્સ્ટી": 60, "સેવન્ટી": 70, "એઇટી": 80, "નાઇન્ટી": 90,
    ])

    static let scales: [String: Double] = keyed([
        "સો": 100, "હજાર": 1_000, "લાખ": 100_000, "કરોડ": 10_000_000,
        "હન્ડ્રેડ": 100, "થાઉઝન્ડ": 1_000, "થાઉસન્ડ": 1_000, "લેક": 100_000, "ક્રોર": 10_000_000,
    ])

    enum NumberPart: Equatable, Sendable {
        case count(Double, english: Bool)
        /// સાડા (+ a half), સવા (+ a quarter), પોણા (- a quarter): changes the count that follows.
        case modifier(Double)
        case scale(Double)
    }

    private static let fractions: [String: NumberPart] = keyed([
        "અડધો": .count(0.5, english: false), "અડધા": .count(0.5, english: false),
        "અડધી": .count(0.5, english: false), "અડધું": .count(0.5, english: false),
        "અર્ધો": .count(0.5, english: false), "હાફ": .count(0.5, english: true),
        "દોઢ": .count(1.5, english: false), "અઢી": .count(2.5, english: false),
        "સાડા": .modifier(0.5), "સવા": .modifier(0.25),
        "પોણા": .modifier(-0.25), "પોણો": .modifier(-0.25), "પોણી": .modifier(-0.25), "પોણું": .modifier(-0.25),
    ])

    private static let hundred = key("સો")
    /// "નું", "ની", "નો", "ના" as they look in a key.
    static let ofEndings: [String] = ["નું", "ની", "નો", "ના"].map(key)

    /// The number parts one word holds, or nil when it is not a number word.
    static func numberParts(_ key: String) -> [NumberPart]? {
        if let first = key.unicodeScalars.first, first.value >= 48, first.value <= 57 {
            guard let value = Double(key) else { return nil }
            return [.count(value, english: false)]
        }
        if let part = fractions[key] { return [part] }
        if let value = smallNumbers[key] { return [.count(Double(value), english: false)] }
        if let value = englishNumbers[key] { return [.count(Double(value), english: true)] }
        if let scale = scales[key] { return [.scale(scale)] }
        // "પાંચસો", "બસો", "દોઢસો", "સવાસો": the hundred is written onto its count.
        if let head = stem(key, minus: hundred) {
            if head == "બ" { return [.count(2, english: false), .scale(100)] }
            if let parts = numberParts(head), !parts.contains(where: isScale) {
                return parts + [.scale(100)]
            }
        }
        // "હજારના", "લાખનું"
        for ending in ofEndings {
            if let head = stem(key, minus: ending), let scale = scales[head], scale >= 1_000 {
                return [.scale(scale)]
            }
        }
        return nil
    }

    private static func isScale(_ part: NumberPart) -> Bool {
        if case .scale = part { return true }
        return false
    }

    /// Adds number parts up the Indian way: counts, hundreds, then thousands, lakhs, crores.
    private struct NumberState {
        var total = 0.0
        var hundreds = 0.0
        var current: Double?
        var modifier: Double?
        /// "ટ્વેન્ટી" was just read, so "ફાઇવ" may still follow.
        var tensOpen = false
        var used = false

        var value: Double { total + hundreds + (current ?? 0) }
        var settled: Bool { used && modifier == nil }

        mutating func take(_ part: NumberPart) -> Bool {
            switch part {
            case .modifier(let amount):
                guard current == nil, modifier == nil else { return false }
                modifier = amount
            case .count(let amount, let english):
                if let have = current {
                    guard english, tensOpen, amount >= 1, amount <= 9 else { return false }
                    current = have + amount
                    tensOpen = false
                } else {
                    current = amount + (modifier ?? 0)
                    modifier = nil
                    tensOpen = english && amount >= 20 && amount.truncatingRemainder(dividingBy: 10) == 0
                }
            case .scale(let scale):
                var count = current
                // "સવા લાખ" is one and a quarter lakh, "પોણો લાખ" three quarters.
                if count == nil, let pending = modifier { count = 1 + pending }
                modifier = nil
                if scale == 100 {
                    hundreds += (count ?? 1) * 100
                } else {
                    total += (hundreds + (count ?? (hundreds == 0 ? 1 : 0))) * scale
                    hundreds = 0
                }
                current = nil
                tensOpen = false
            }
            used = true
            return true
        }
    }

    /// The longest number that starts at `start`: "સાડા ત્રણ હજાર" is 3500, "દોઢ લાખ"
    /// 150000, "બે હજાર પાંચસો" 2500, "ટુ થાઉઝન્ડ" 2000. `end` is the word after it.
    static func readNumber(_ keys: [String], from start: Int) -> (value: Double, end: Int)? {
        var state = NumberState()
        var best: (value: Double, end: Int)?
        var index = start
        while index < keys.count, let parts = numberParts(keys[index]) {
            var next = state
            var fits = true
            for part in parts {
                if !next.take(part) {
                    fits = false
                    break
                }
            }
            if !fits { break }
            state = next
            index += 1
            if state.settled, state.value > 0 { best = (state.value, index) }
        }
        return best
    }

    /// A number, or a lone "સવા" / "પોણા" before a unit: "સવા કલાક", "પોણા વાગ્યે".
    static func readQuantity(_ keys: [String], from start: Int) -> (value: Double, end: Int)? {
        if let number = readNumber(keys, from: start) { return number }
        guard start < keys.count, let parts = numberParts(keys[start]), parts.count == 1,
              case .modifier(let amount) = parts[0], amount != 0.5
        else { return nil }
        return (1 + amount, start + 1)
    }

    /// The number as Gujarati words: 2500 is "બે હજાર પાંચસો", 150000 "એક લાખ પચાસ હજાર".
    public static func spokenNumber(_ number: Int) -> String {
        if number < 0 {
            return "માઇનસ " + spokenNumber(number == Int.min ? Int.max : -number)
        }
        if number < 100 { return numberWords[number] }
        var parts: [String] = []
        var rest = number
        let big: [(Int, String)] = [(10_000_000, "કરોડ"), (100_000, "લાખ"), (1_000, "હજાર")]
        for (scale, name) in big where rest >= scale {
            parts.append(spokenNumber(rest / scale) + " " + name)
            rest %= scale
        }
        if rest >= 100 {
            let count = rest / 100
            if count == 1 {
                // A bare hundred is "સો"; inside a longer number it is "એકસો".
                parts.append(parts.isEmpty && rest == 100 ? "સો" : "એકસો")
            } else {
                parts.append(count == 2 ? "બસો" : numberWords[count] + "સો")
            }
            rest %= 100
        }
        if rest > 0 { parts.append(numberWords[rest]) }
        return parts.joined(separator: " ")
    }

    // MARK: - Names

    /// Usual English spellings the rules below would not reach, and names that end
    /// like a case ending ("સોની" is not "સો" + "ની").
    static let names: [String: String] = keyed([
        "રાવ": "Rao", "મહેતા": "Mehta", "અગ્રવાલ": "Agarwal", "અગરવાલ": "Agarwal",
        "ચૌધરી": "Chaudhary", "કાપડિયા": "Kapadia", "ધોળકિયા": "Dholakia", "ભાટિયા": "Bhatia",
        "કૃષ્ણ": "Krishna", "રેડ્ડી": "Reddy", "ઐયર": "Iyer", "અય્યર": "Iyer", "નાયર": "Nair",
        "મેનન": "Menon", "શેખ": "Sheikh", "મેમણ": "Memon", "શ્વેતા": "Shweta", "પૂજા": "Pooja",
        "ગુપ્ત": "Gupta", "તિવારી": "Tiwari", "દ્વિવેદી": "Dwivedi", "જોસેફ": "Joseph",
        "સોની": "Soni", "જાની": "Jani", "ખન્ના": "Khanna", "મીના": "Meena", "ટીના": "Tina",
        "હિના": "Hina", "રીના": "Rina", "સોના": "Sona", "મુન્ના": "Munna",
    ])

    private static let consonantLatin: [UInt32: String] = [
        0x0A95: "k", 0x0A96: "kh", 0x0A97: "g", 0x0A98: "gh", 0x0A99: "n",
        0x0A9A: "ch", 0x0A9B: "chh", 0x0A9C: "j", 0x0A9D: "z", 0x0A9E: "n",
        0x0A9F: "t", 0x0AA0: "th", 0x0AA1: "d", 0x0AA2: "dh", 0x0AA3: "n",
        0x0AA4: "t", 0x0AA5: "th", 0x0AA6: "d", 0x0AA7: "dh", 0x0AA8: "n",
        0x0AAA: "p", 0x0AAB: "f", 0x0AAC: "b", 0x0AAD: "bh", 0x0AAE: "m",
        0x0AAF: "y", 0x0AB0: "r", 0x0AB2: "l", 0x0AB3: "l", 0x0AB5: "v",
        0x0AB6: "sh", 0x0AB7: "sh", 0x0AB8: "s", 0x0AB9: "h",
    ]
    private static let vowelLatin: [UInt32: String] = [
        0x0A85: "a", 0x0A86: "a", 0x0A87: "i", 0x0A88: "i", 0x0A89: "u", 0x0A8A: "u",
        0x0A8B: "ru", 0x0A8D: "e", 0x0A8F: "e", 0x0A90: "ai", 0x0A91: "o", 0x0A93: "o", 0x0A94: "au",
    ]
    private static let signLatin: [UInt32: String] = [
        0x0ABE: "a", 0x0ABF: "i", 0x0AC0: "i", 0x0AC1: "u", 0x0AC2: "u", 0x0AC3: "ru",
        0x0AC5: "e", 0x0AC7: "e", 0x0AC8: "ai", 0x0AC9: "o", 0x0ACB: "o", 0x0ACC: "au",
    ]
    /// A conjunct that ends in one of these keeps its a at the end of a name:
    /// "નરેન્દ્ર" Narendra, "શુક્લ" Shukla, "આદિત્ય" Aditya; but "પાર્થ" Parth.
    private static let finalKeepers: Set<String> = ["r", "y", "n", "l", "m", "v"]
    private static let labials: Set<String> = ["p", "f", "b", "bh", "m"]

    private struct Syllable {
        var consonants: [String] = []
        /// nil is the unwritten a; "" is a consonant with nothing after it.
        var vowel: String?
        var nasal = false
        /// Text that is not Gujarati, carried through.
        var literal: String?
        var sounded = true
    }

    /// A name in Latin letters, spelt the way Indian names usually are: "ધર્મેશ પટેલ"
    /// is "Dharmesh Patel". Words that are not Gujarati pass through unchanged.
    public static func romanise(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace })
            .map { romaniseWord(String($0)) }
            .joined(separator: " ")
    }

    private static func romaniseWord(_ word: String) -> String {
        if let known = names[key(word)] { return known }

        var syllables: [Syllable] = []
        var joining = false
        for scalar in word.unicodeScalars {
            let value = scalar.value
            if let latin = consonantLatin[value] {
                if joining, var open = syllables.popLast() {
                    // જ્ઞ is written gn in names: Jignesh, Pragna.
                    if value == 0x0A9E, open.consonants.last == "j" {
                        open.consonants[open.consonants.count - 1] = "g"
                    }
                    open.consonants.append(latin)
                    open.vowel = nil
                    syllables.append(open)
                } else {
                    syllables.append(Syllable(consonants: [latin]))
                }
                joining = false
            } else if value == virama {
                joining = !syllables.isEmpty
                if joining { syllables[syllables.count - 1].vowel = "" }
            } else if let latin = signLatin[value] {
                if !syllables.isEmpty { syllables[syllables.count - 1].vowel = latin }
                joining = false
            } else if let latin = vowelLatin[value] {
                syllables.append(Syllable(vowel: latin))
                joining = false
            } else if value == 0x0A82 || value == 0x0A81 {
                if !syllables.isEmpty { syllables[syllables.count - 1].nasal = true }
            } else if value == 0x0ABC || value == 0x0A83 || value == 0x200C || value == 0x200D {
                continue
            } else {
                syllables.append(Syllable(literal: String(scalar)))
                joining = false
            }
        }

        // Which unwritten a's are spoken, decided from the end of the word backwards:
        // the last one is silent ("રમેશ" Ramesh), and so is one between two sounded
        // syllables ("કમલેશ" Kamlesh, "રમેશભાઈ" Rameshbhai).
        let count = syllables.count
        var index = count - 1
        while index >= 0 {
            var syllable = syllables[index]
            let cluster = syllable.consonants
            if syllable.literal == nil, !cluster.isEmpty, syllable.vowel == nil {
                if index == count - 1 {
                    let doubled = cluster.count >= 2 && cluster[cluster.count - 1] == cluster[cluster.count - 2]
                    let keeps = cluster.count >= 2 && !doubled && finalKeepers.contains(cluster[cluster.count - 1])
                    syllable.sounded = keeps || syllable.nasal || count == 1
                } else if index > 0 {
                    let next = syllables[index + 1]
                    // "-િયા" surnames keep the a before it: Savaliya, Kakadiya.
                    let beforeIya = next.vowel == "i" && index + 2 == count - 1
                        && syllables[index + 2].consonants == ["y"] && syllables[index + 2].vowel == "a"
                    let silent = cluster.count == 1 && !syllable.nasal
                        && next.literal == nil && next.consonants.count == 1 && next.sounded
                        && syllables[index - 1].literal == nil && !beforeIya
                    syllable.sounded = !silent
                }
            }
            if syllable.vowel == "" { syllable.sounded = false }
            syllables[index] = syllable
            index -= 1
        }

        var out = ""
        for (position, syllable) in syllables.enumerated() {
            if let literal = syllable.literal {
                out += literal
                continue
            }
            out += syllable.consonants.joined()
            if let vowel = syllable.vowel {
                out += vowel
            } else if syllable.sounded, !syllable.consonants.isEmpty {
                out += "a"
            }
            // An anusvara is n, or m before p and b; at the end it only colours the vowel.
            if syllable.nasal, position + 1 < count, let first = syllables[position + 1].consonants.first {
                out += labials.contains(first) ? "m" : "n"
            }
        }
        return out.prefix(1).uppercased() + out.dropFirst()
    }
}
