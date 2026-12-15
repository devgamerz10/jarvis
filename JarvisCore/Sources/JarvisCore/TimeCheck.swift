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
    }

    private static let monthNames =
        "january|february|march|april|may|june|july|august|september|october|november|december|jan|feb|mar|apr|jun|jul|aug|sept|sep|oct|nov|dec"

    public static func gap(in text: String, detected: Date?, now: Date, calendar: Calendar) -> TimeGap {
        let lower = text.lowercased()

        guard let detected = detected else { return .missingTime }

        let clock = clockMention(in: lower)
        let named = dayNamed(in: lower)

        if let clock = clock,
           clock.hour >= 1, clock.hour <= 12,
           !clock.hasSuffix,
           !matches(#"\b(?:morning|afternoon|evening|tonight|noon|midnight)\b"#, in: lower) {
            return .missingAmPm(hour: clock.hour, minute: clock.minute)
        }

        let hasTime = clock != nil
            || matches(#"\b(?:noon|midnight)\b"#, in: lower)
            || matches(#"\bin\s+(?:\d+|an|a|half an?)\s+(?:minutes?|mins?|hours?|hrs?)\b"#, in: lower)

        if named && !hasTime { return .missingTime }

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

    // MARK: - Helpers

    private static func dayNamed(in lower: String) -> Bool {
        let words = #"\b(?:today|tomorrow|yesterday|tonight|monday|tuesday|wednesday|thursday|friday|saturday|sunday|next\s+week)\b"#
        if matches(words, in: lower) { return true }
        if matches(#"\b\d{1,2}(?:st|nd|rd|th)\b"#, in: lower) { return true }
        if matches(#"\b(?:"# + monthNames + #")\.?\s+\d{1,2}\b"#, in: lower) { return true }
        if matches(#"\b\d{1,2}(?:st|nd|rd|th)?\s+(?:of\s+)?(?:"# + monthNames + #")\b"#, in: lower) { return true }
        return false
    }

    private static func clockMention(in lower: String) -> ClockMention? {
        // "4:30", "4:30 pm", "16:00"
        if let m = firstMatch(#"\b(\d{1,2}):(\d{2})\b\s*(am|pm|a\.m\.|p\.m\.)?"#, in: lower),
           let hour = Int(m[1] ?? ""), hour <= 23,
           let minute = Int(m[2] ?? ""), minute <= 59 {
            return ClockMention(hour: hour, minute: minute, hasSuffix: m[3] != nil)
        }
        // "6 pm", "9am"
        if let m = firstMatch(#"\b(\d{1,2})\s*(am|pm|a\.m\.|p\.m\.)(?![a-z])"#, in: lower),
           let hour = Int(m[1] ?? ""), hour <= 23 {
            return ClockMention(hour: hour, minute: 0, hasSuffix: true)
        }
        // "at 4"
        if let m = firstMatch(#"\bat\s+(\d{1,2})\b(?!\s*(?:st|nd|rd|th|:))"#, in: lower),
           let hour = Int(m[1] ?? ""), hour <= 23 {
            return ClockMention(hour: hour, minute: 0, hasSuffix: false)
        }
        return nil
    }

    private static func matches(_ pattern: String, in text: String) -> Bool {
        return firstMatch(pattern, in: text) != nil
    }

    /// Returns capture groups (index 0 is the whole match); nil for groups that did not take part.
    private static func firstMatch(_ pattern: String, in text: String) -> [String?]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        let ns = NSString(string: text)
        let full = NSRange(location: 0, length: ns.length)
        guard let result = regex.firstMatch(in: text, options: [], range: full) else { return nil }
        var groups: [String?] = []
        for i in 0..<result.numberOfRanges {
            let r = result.range(at: i)
            if r.location == NSNotFound {
                groups.append(nil)
            } else {
                groups.append(ns.substring(with: r))
            }
        }
        return groups
    }
}
