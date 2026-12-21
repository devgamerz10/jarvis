import Foundation

/// "Remind me tomorrow 4 pm for medicine, sorry, 5 pm": the time or day said after
/// "sorry" takes the place of the one before it. Anything else is left as it was said.
public enum SpokenCorrection {
    private static let marker =
        #"\b(?:sorry|i\s+mean|i\s+meant|no\s+wait|wait\s+no|no\s+no|actually|make\s+it|make\s+that)\b"#
    private static let lead =
        #"^(?:[\s,.!-]|(?:no|sorry|wait|actually|i\s+mean|i\s+meant|make\s+it|make\s+that|it'?s|at|on|to|for)\b)*"#
    private static let suffix = #"(?:am|pm|a\.m\.?|p\.m\.?)(?![a-z])"#
    private static let day =
        #"\b(?:(?:the\s+)?day\s+after\s+tomorrow|today|tomorrow|tonight|(?:(?:next|this)\s+)?(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday))\b"#

    /// Groups: 1 the clock, 2 its am or pm.
    private static let oldClocks = [
        #"\b(\d{1,2}(?::\d{2})?)\s*("# + suffix + ")",
        #"\b(\d{1,2}:\d{2})\b()"#,
        #"\bat\s+(\d{1,2})\b()(?!\s*(?:st|nd|rd|th)\b)"#,
    ]
    /// A bare hour counts only when nothing follows it: "sorry 5", not "sorry 5 people".
    private static let newClock =
        #"^(\d{1,2}(?::\d{2})?)(?:\s*("# + suffix + #")|\s*o'?clock\b|(?=\s*[.!?,]*\s*$)|(?<=:\d\d)\b)"#

    public static func settled(_ text: String) -> String {
        var current = text
        // "4 pm, sorry 5, sorry 6 pm": each correction in turn.
        for _ in 0..<3 {
            guard let fixed = first(in: current) else { break }
            current = fixed
        }
        return current
    }

    private static func first(in text: String) -> String? {
        let ns = text as NSString
        for mark in found(marker, in: text) {
            let before = ns.substring(to: mark.range.location)
            let after = ns.substring(from: mark.range.location + mark.range.length)
            if let fixed = apply(after, to: before) { return fixed }
        }
        return nil
    }

    private static func apply(_ after: String, to before: String) -> String? {
        var rest = dropLead(after)
        var result = before
        var changed = false
        // A day and a time, in either order: "sorry, Friday at 5 pm".
        for _ in 0..<2 {
            if let new = found(newClock, in: rest).first {
                let clock = group(new, 1, in: rest)
                guard let old = lastClock(in: result) else { return nil }
                var half = group(new, 2, in: rest)
                if half.isEmpty { half = group(old, 2, in: result) }
                let start = old.range(at: 1).location
                let end = old.range.location + old.range.length
                result = (result as NSString).replacingCharacters(
                    in: NSRange(location: start, length: end - start),
                    with: half.isEmpty ? clock : clock + " " + half)
                rest = dropLead((rest as NSString).substring(from: new.range.length), keepWords: true)
                changed = true
            } else if let new = found(day, in: dropLead(rest)).first, new.range.location == 0 {
                rest = dropLead(rest)
                guard let old = found(day, in: result).last else { return nil }
                result = (result as NSString).replacingCharacters(
                    in: old.range, with: (rest as NSString).substring(with: new.range))
                rest = (rest as NSString).substring(from: new.range.length)
                if found(newClock, in: dropLead(rest)).first != nil { rest = dropLead(rest) }
                changed = true
            } else {
                break
            }
        }
        guard changed else { return nil }
        let edges = CharacterSet(charactersIn: " ,.!-")
        return [result, rest].map { $0.trimmingCharacters(in: edges) }
            .filter { !$0.isEmpty }.joined(separator: " ")
    }

    private static func lastClock(in text: String) -> NSTextCheckingResult? {
        oldClocks.compactMap { found($0, in: text).last }
            .max { $0.range(at: 1).location < $1.range(at: 1).location }
    }

    /// Drops the joining words before the new time; with `keepWords` only the punctuation.
    private static func dropLead(_ text: String, keepWords: Bool = false) -> String {
        let pattern = keepWords ? #"^[\s,.!-]*"# : lead
        guard let head = found(pattern, in: text).first else { return text }
        return (text as NSString).substring(from: head.range.length)
    }

    private static func found(_ pattern: String, in text: String) -> [NSTextCheckingResult] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        return regex.matches(in: text, options: [], range: NSRange(location: 0, length: (text as NSString).length))
    }

    private static func group(_ match: NSTextCheckingResult, _ index: Int, in text: String) -> String {
        let range = match.range(at: index)
        return range.location == NSNotFound ? "" : (text as NSString).substring(with: range)
    }
}
