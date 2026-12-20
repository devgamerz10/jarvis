import Foundation

/// Turns an action line from a meeting recap into a reminder: a tidy title and a time.
/// By rule only; the model wrote the line, it never picks the time.
public enum FollowUp: Sendable {
    /// Hour and minute used when the line names a day but no time, or no day at all.
    private static let defaultHour = 10

    private static let weekdays = [
        "sunday": 1, "monday": 2, "tuesday": 3, "wednesday": 4,
        "thursday": 5, "friday": 6, "saturday": 7,
    ]

    /// Days are counted from the day the meeting ended, since "by Friday" was said then.
    /// A time that has already gone moves on to the next one (a week for a weekday, a
    /// day otherwise), so the result is always after `now`. A line that names nothing
    /// gets the next working day (Sunday is not one) at 10:00 AM. Dates like "the 20th"
    /// are not read; those lines get the default too.
    public static func suggestion(
        for action: String,
        meetingEnded: Date,
        now: Date,
        calendar: Calendar
    ) -> (title: String, due: Date) {
        let title = tidy(action)
        let lower = action.lowercased()

        if let minutes = RelativeTime.minutes(in: lower) {
            return (title, now.addingTimeInterval(Double(minutes) * 60))
        }

        let clock = clockTime(in: lower)
        let base = calendar.startOfDay(for: meetingEnded)
        let step: Int
        let day: Date?

        if let weekday = weekdayNamed(in: lower) {
            let today = calendar.component(.weekday, from: base)
            day = calendar.date(byAdding: .day, value: (weekday - today + 7) % 7, to: base)
            step = 7
        } else if lower.contains("tomorrow") {
            day = calendar.date(byAdding: .day, value: 1, to: base)
            step = 1
        } else if lower.contains("today") || lower.contains("tonight") {
            day = base
            step = 1
        } else if lower.contains("next week") {
            // The Monday after the meeting.
            let today = calendar.component(.weekday, from: base)
            day = calendar.date(byAdding: .day, value: (2 - today + 6) % 7 + 1, to: base)
            step = 7
        } else if clock != nil {
            day = base
            step = 1
        } else {
            day = nil
            step = 1
        }

        guard var start = day else { return (title, nextWorkingMorning(after: now, calendar: calendar)) }
        let time = clock ?? (hour: defaultHour, minute: 0)
        var due = at(time, on: start, calendar: calendar) ?? start
        while due <= now, let next = calendar.date(byAdding: .day, value: step, to: start) {
            start = next
            due = at(time, on: start, calendar: calendar) ?? start
        }
        return (title, due)
    }

    // MARK: - Title

    /// "- to send the quote to Rao by Friday." becomes "Send the quote to Rao by Friday".
    static func tidy(_ action: String) -> String {
        var text = RecapMerge.clean([action]).first ?? ""
        if text.lowercased().hasPrefix("to ") { text = String(text.dropFirst(3)) }
        while let last = text.last, ".!;,".contains(last) { text.removeLast() }
        text = text.trimmingCharacters(in: .whitespaces)
        guard let first = text.first else { return "Follow up" }
        return String(first).uppercased() + text.dropFirst()
    }

    // MARK: - Reading the line

    private static func weekdayNamed(in lower: String) -> Int? {
        for (name, number) in weekdays where matches(#"\b"# + name + #"\b"#, in: lower) != nil {
            return number
        }
        return nil
    }

    /// "4 pm", "4:30 pm", "16:00", "at 4", "noon". A bare hour after "at" is read as a
    /// working hour: 1 to 6 is the afternoon, 7 to 11 the morning, 12 noon.
    private static func clockTime(in lower: String) -> (hour: Int, minute: Int)? {
        if matches(#"\bnoon\b"#, in: lower) != nil { return (12, 0) }

        if let m = matches(#"\b(\d{1,2})(?::(\d{2}))?\s*(a\.?m\.?|p\.?m\.?)(?![a-z])"#, in: lower),
           let hour = Int(m[1] ?? ""), (1...12).contains(hour),
           let minute = Int(m[2] ?? "0"), minute < 60
        {
            let pm = m[3]?.hasPrefix("p") == true
            return (hour % 12 + (pm ? 12 : 0), minute)
        }
        if let m = matches(#"\b(?:at\s+)?(\d{1,2}):(\d{2})\b"#, in: lower),
           let hour = Int(m[1] ?? ""), hour < 24,
           let minute = Int(m[2] ?? ""), minute < 60
        {
            return (hour, minute)
        }
        if let m = matches(#"\bat\s+(\d{1,2})\b(?!\s*(?:st|nd|rd|th))"#, in: lower),
           let hour = Int(m[1] ?? ""), (1...23).contains(hour)
        {
            if hour >= 13 || hour >= 7 && hour <= 11 { return (hour, 0) }
            return (hour == 12 ? 12 : hour + 12, 0)
        }
        return nil
    }

    // MARK: - Dates

    private static func at(_ time: (hour: Int, minute: Int), on day: Date, calendar: Calendar) -> Date? {
        calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: day)
    }

    private static func nextWorkingMorning(after now: Date, calendar: Calendar) -> Date {
        var day = calendar.startOfDay(for: now)
        repeat {
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        } while calendar.component(.weekday, from: day) == 1
        return at((defaultHour, 0), on: day, calendar: calendar) ?? day
    }

    /// Capture groups of the first match (index 0 is the whole match), nil for a group
    /// that did not take part.
    private static func matches(_ pattern: String, in text: String) -> [String?]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let result = regex.firstMatch(in: text, range: NSRange(location: 0, length: NSString(string: text).length))
        else { return nil }
        let ns = NSString(string: text)
        return (0..<result.numberOfRanges).map { index in
            let range = result.range(at: index)
            return range.location == NSNotFound ? nil : ns.substring(with: range)
        }
    }
}
