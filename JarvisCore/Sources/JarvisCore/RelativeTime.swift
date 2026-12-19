import Foundation

/// "in two minutes", "in 20 mins", "in an hour and a half": a time counted from now.
/// Speech recognition writes small numbers as words, so both forms are read here,
/// by rule; NSDataDetector misses the word forms.
public enum RelativeTime {
    /// The number part of the pattern, as regex alternatives (longest first).
    static let amount =
        #"(?:\d+(?:\.\d+)?|a\s+couple\s+of|a\s+couple|half\s+an?|an|a|"# + wordAlternatives + ")"

    /// Matches "in <amount> [and a half] minutes|hours [and a half]".
    static let pattern =
        #"\bin\s+("# + amount + #")\s+(?:and\s+a\s+half\s+)?(minutes?|mins?|hours?|hrs?)(\s+and\s+a\s+half)?\b"#

    /// Minutes from now, or nil when the text holds no counted time.
    public static func minutes(in text: String) -> Int? {
        let lower = text.lowercased().replacingOccurrences(of: "-", with: " ")
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: lower, range: NSRange(lower.startIndex..., in: lower)),
              let amountRange = Range(match.range(at: 1), in: lower),
              let unitRange = Range(match.range(at: 2), in: lower)
        else { return nil }
        let whole = String(lower[Range(match.range, in: lower)!])
        guard var count = value(of: String(lower[amountRange])) else { return nil }
        if whole.contains("and a half") { count += 0.5 }
        let perUnit: Double = lower[unitRange].hasPrefix("h") ? 60 : 1
        let total = Int((count * perUnit).rounded())
        return total > 0 ? total : nil
    }

    private static func value(of amount: String) -> Double? {
        let words = amount.split(separator: " ").joined(separator: " ")
        if let number = Double(words) { return number }
        switch words {
        case "a", "an": return 1
        case "half a", "half an": return 0.5
        case "a couple", "a couple of": return 2
        default: break
        }
        // "twenty five" -> 25
        var total = 0
        for part in words.split(separator: " ") {
            guard let n = numberWords[String(part)] else { return nil }
            total += n
        }
        return Double(total)
    }

    static let numberWords: [String: Int] = [
        "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7,
        "eight": 8, "nine": 9, "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13,
        "fourteen": 14, "fifteen": 15, "sixteen": 16, "seventeen": 17, "eighteen": 18,
        "nineteen": 19, "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60,
        "seventy": 70, "eighty": 80, "ninety": 90,
    ]

    /// "twenty five", "two", ... as regex alternatives; tens may take a unit word.
    private static var wordAlternatives: String {
        let tens = "twenty|thirty|forty|fifty"
        let units = "one|two|three|four|five|six|seven|eight|nine"
        let teens = "ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|sixty|seventy|eighty|ninety"
        return "(?:\(tens))(?:\\s+(?:\(units)))?|\(teens)|\(units)"
    }
}
