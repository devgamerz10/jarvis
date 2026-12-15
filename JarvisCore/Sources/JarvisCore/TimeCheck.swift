import Foundation

public enum TimeGap: Equatable, Sendable {
    case none
    case missingAmPm(hour: Int, minute: Int)
    case missingTime          // a day was named but no time, or nothing at all
    case inThePast            // a named day and time that has already gone
}

public enum TimeCheck: Sendable {
    private struct ClockMention {
        let hour: Int
        let minute: Int
        let hasSuffix: Bool
        /// The clock itself ("4", "4:30", "4 pm"), without a leading "at" or "to".
        let range: NSRange
    }

    private static let monthNames =
        "january|february|march|april|may|june|july|august|september|october|november|december|jan|feb|mar|apr|jun|jul|aug|sept|sep|oct|nov|dec"

    private static let dayWords =
        "today|tomorrow|tonight|monday|tuesday|wednesday|thursday|friday|saturday|sunday|next\\s+week"

    private static let suffix = #"(?:am|pm|a\.m\.|p\.m\.)"#

    public static func gap(in text: String, detected: Date?, now: Date, calendar: Calendar) -> TimeGap {
        let lower = text.lowercased()

        guard let detected = detected else { return .missingTime }

        let clock = clockMention(in: lower)
        let named = dayNamed(in: lower)

        if let clock = clock,
           clock.hour >= 1, clock.hour <= 12,
           !clock.hasSuffix,
           !partOfDayQualifies(clock, in: lower) {
            return .missingAmPm(hour: clock.hour, minute: clock.minute)
        }

        if named && !namesTime(lower) { return .missingTime }

        if named && detected < now { return .inThePast }

        return .none
    }

    /// For "at 9" said after 9 with no day named: the same time tomorrow.
    public static func resolved(_ detected: Date, text: String, now: Date, calendar: Calendar) -> Date {
        let lower = text.lowercased()
        if !dayNamed(in: lower) && detected < now {
            return calendar.date(byAdding: .day, value: 1, to: detected) ?? detected
        }
        return detected
    }

    /// True when the text names a day: "today", "Friday", "the 20th", "December 20".
    public static func namesDay(_ text: String) -> Bool {
        dayNamed(in: text.lowercased())
    }

    /// True when the text names a time of day: "4", "4:30 pm", "noon", "in 20 minutes".
    public static func namesTime(_ text: String) -> Bool {
        let lower = text.lowercased()
        return clockMention(in: lower) != nil
            || matches(#"\b(?:noon|midnight)\b"#, in: lower)
            || isRelative(lower)
    }

    /// "in 20 minutes", "in an hour": a time counted from now, not a clock time.
    public static func isRelative(_ text: String) -> Bool {
        matches(#"\bin\s+(?:\d+|an|a|half an?)\s+(?:minutes?|mins?|hours?|hrs?)\b"#, in: text.lowercased())
    }

    // MARK: - Ask-back replies

    /// The sentence to re-plan after an ask-back. The reply's time words replace the
    /// original's ("today at 9 am" + "11 am" -> "today at 11 am"), its day words replace
    /// the original's day, and a bare "pm" (or "in the afternoon") is attached to the
    /// original hour ("at 4 on Friday" + "PM" -> "at 4 pm on Friday"). A reply with no
    /// time or day words is added at the end.
    public static func mergeReply(original: String, reply: String) -> String {
        let first = original.trimmingCharacters(in: .whitespacesAndNewlines)
        let second = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        if first.isEmpty { return second }
        if second.isEmpty { return first }

        if let half = halfOfDay(second), let clock = clockMention(in: first), !clock.hasSuffix {
            let ns = NSString(string: first)
            let end = clock.range.location + clock.range.length
            return collapse(ns.substring(to: end) + " " + half + ns.substring(from: end))
        }

        let replyDay = namesDay(second)
        let replyTime = namesTime(second)
        if !replyDay && !replyTime {
            return collapse(first + " " + second)
        }

        var base = first
        if replyTime {
            base = removing(timePatterns, from: base)
        }
        if replyDay, RepeatRule.parse(first) == RepeatRule.Parse.none {
            base = removing(dayPatterns, from: base)
        }
        base = base.trimmingCharacters(in: CharacterSet(charactersIn: " .!?,;"))

        var addition = second.trimmingCharacters(in: CharacterSet(charactersIn: " .!?"))
        if replyTime, let firstChar = addition.first, firstChar.isNumber {
            addition = "at " + addition
        }
        return collapse(base + " " + addition)
    }

    /// The texts to read a date from after an ask-back, in order. The reply comes first
    /// when it holds a whole date by itself (a time, and a day unless the original named
    /// none); otherwise only the merged sentence, so the original's day is never lost.
    public static func dateTexts(original: String, reply: String) -> [String] {
        let merged = mergeReply(original: original, reply: reply)
        let replyTrimmed = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        if namesTime(replyTrimmed) && (namesDay(replyTrimmed) || !namesDay(original)) {
            return [replyTrimmed, merged]
        }
        return [merged]
    }

    /// "pm", "P.M.", "in the afternoon" -> "pm"; "am", "in the morning" -> "am"; else nil.
    private static func halfOfDay(_ reply: String) -> String? {
        let lower = reply.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " .!?,"))
        let pattern = #"^(?:it'?s\s+|in\s+the\s+|the\s+|at\s+)?(a\.?\s?m|p\.?\s?m|morning|afternoon|evening|night)$"#
        guard let groups = firstMatch(pattern, in: lower), let word = groups[1] else { return nil }
        switch word {
        case "morning": return "am"
        case "afternoon", "evening", "night": return "pm"
        default: return word.hasPrefix("p") ? "pm" : "am"
        }
    }

    private static let timePatterns: [String] = [
        #"\b(?:(?:at|by|to|around)\s+)?\d{1,2}:\d{2}(?:\s*"# + suffix + #")?"#,
        #"\b(?:(?:at|by|to|around)\s+)?\d{1,2}\s*"# + suffix + #"(?![a-z])"#,
        #"\b(?:at|by|around)\s+\d{1,2}\b(?!\s*(?:st|nd|rd|th|:))"#,
        #"\b(?:to|till|until|for)\s+\d{1,2}\b(?=\s*[.!?,;]*\s*$|\s+(?:on\s+)?(?:"# + dayWords + #")\b)"#,
        #"\b(?:at\s+)?(?:noon|midnight)\b"#,
        #"\b(?:in\s+the|this)\s+(?:morning|afternoon|evening)\b"#,
        #"\bat\s+night\b"#,
        #"\bin\s+(?:\d+|an|a|half\s+an?)\s+(?:minutes?|mins?|hours?|hrs?)\b"#
    ]

    private static let dayPatterns: [String] = [
        #"\b(?:on\s+)?(?:(?:this|next)\s+)?(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday)\b"#,
        #"\b(?:today|tomorrow|tonight|yesterday)\b"#,
        #"\bnext\s+week\b"#,
        #"\b(?:on\s+)?(?:"# + monthNames + #")\.?\s+\d{1,2}(?:st|nd|rd|th)?\b"#,
        #"\b(?:on\s+)?(?:the\s+)?\d{1,2}(?:st|nd|rd|th)?\s+(?:of\s+)?(?:"# + monthNames + #")\b"#,
        #"\b(?:on\s+)?(?:the\s+)?\d{1,2}(?:st|nd|rd|th)\b"#
    ]

    private static func removing(_ patterns: [String], from text: String) -> String {
        var result = text
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            let range = NSRange(location: 0, length: NSString(string: result).length)
            result = regex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: " ")
        }
        return result
    }

    private static func collapse(_ text: String) -> String {
        text.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    // MARK: - Helpers

    private static func dayNamed(in lower: String) -> Bool {
        let words = #"\b(?:today|tomorrow|yesterday|tonight|monday|tuesday|wednesday|thursday|friday|saturday|sunday|next\s+week)\b"#
        if matches(words, in: lower) { return true }
        if matches(#"\b\d{1,2}(?:st|nd|rd|th)\b"#, in: lower) { return true }
        if matches(#"\b(?:"# + monthNames + #")\.?\s+\d{1,2}\b"#, in: lower) { return true }
        if matches(#"\b\d{1,2}(?:st|nd|rd|th)?\s+(?:of\s+)?(?:"# + monthNames + #")\b"#, in: lower) { return true }
        return false
    }

    /// A part-of-day word right next to the hour: "4 in the afternoon", "at 4 this
    /// evening", "tomorrow morning at 9", "tonight at 9". Elsewhere in the sentence it
    /// says nothing about the hour ("at 4 to review the morning notes").
    private static func partOfDayQualifies(_ clock: ClockMention, in text: String) -> Bool {
        let ns = NSString(string: text)
        let before = ns.substring(to: clock.range.location)
        let after = ns.substring(from: clock.range.location + clock.range.length)
        let parts = "morning|afternoon|evening|night|tonight"
        let afterPattern = #"^\s*(?:(?:today|tomorrow)\s+)?(?:(?:in\s+the|this|at)\s+)?(?:"#
            + parts + #"|noon|midnight)\b"#
        let beforePattern = #"\b(?:"# + parts + #")\s+(?:(?:at|by|around|to)\s+)?$"#
        return matches(afterPattern, in: after) || matches(beforePattern, in: before)
    }

    private static func clockMention(in text: String) -> ClockMention? {
        // "4:30", "4:30 pm", "16:00"
        if let m = firstResult(#"\b(\d{1,2}):(\d{2})\b(?:\s*("# + suffix + #"))?"#, in: text),
           let hour = Int(group(m, 1, in: text) ?? ""), hour <= 23,
           let minute = Int(group(m, 2, in: text) ?? ""), minute <= 59 {
            return ClockMention(hour: hour, minute: minute, hasSuffix: group(m, 3, in: text) != nil,
                                range: m.range)
        }
        // "6 pm", "9am"
        if let m = firstResult(#"\b(\d{1,2})\s*"# + suffix + #"(?![a-z])"#, in: text),
           let hour = Int(group(m, 1, in: text) ?? ""), hour <= 23 {
            return ClockMention(hour: hour, minute: 0, hasSuffix: true, range: m.range)
        }
        // "at 4"
        if let m = firstResult(#"\bat\s+(\d{1,2})\b(?!\s*(?:st|nd|rd|th|:))"#, in: text),
           let hour = Int(group(m, 1, in: text) ?? ""), hour <= 23 {
            return ClockMention(hour: hour, minute: 0, hasSuffix: false, range: m.range(at: 1))
        }
        // "to 5", "by 5 on Friday": an hour 1-12 that ends the sentence or comes before a day.
        // "to 5 people" is not a time.
        let bare = #"\b(?:to|by|till|until|for)\s+(\d{1,2})\b(?!\s*(?:st|nd|rd|th|:))"#
            + #"(?=\s*[.!?,;]*\s*$|\s+(?:on\s+)?(?:"# + dayWords + #")\b)"#
        if let m = firstResult(bare, in: text),
           let hour = Int(group(m, 1, in: text) ?? ""), (1...12).contains(hour) {
            return ClockMention(hour: hour, minute: 0, hasSuffix: false, range: m.range(at: 1))
        }
        return nil
    }

    private static func matches(_ pattern: String, in text: String) -> Bool {
        return firstResult(pattern, in: text) != nil
    }

    private static func firstResult(_ pattern: String, in text: String) -> NSTextCheckingResult? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let full = NSRange(location: 0, length: NSString(string: text).length)
        return regex.firstMatch(in: text, options: [], range: full)
    }

    private static func group(_ result: NSTextCheckingResult, _ index: Int, in text: String) -> String? {
        guard index < result.numberOfRanges else { return nil }
        let range = result.range(at: index)
        if range.location == NSNotFound { return nil }
        return NSString(string: text).substring(with: range)
    }

    /// Returns capture groups (index 0 is the whole match); nil for groups that did not take part.
    private static func firstMatch(_ pattern: String, in text: String) -> [String?]? {
        guard let result = firstResult(pattern, in: text) else { return nil }
        return (0..<result.numberOfRanges).map { group(result, $0, in: text) }
    }
}
