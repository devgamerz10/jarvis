import Foundation

public enum RepeatRule: Codable, Equatable, Sendable {
    case daily
    case weekdays
    case weekly(weekday: Int)   // 1 = Sunday
    case monthly(day: Int)

    public enum Parse: Equatable, Sendable {
        case none
        case rule(RepeatRule)
        case unsupported
    }

    private static let weekdayNumbers: [String: Int] = [
        "sunday": 1, "sundays": 1,
        "monday": 2, "mondays": 2,
        "tuesday": 3, "tuesdays": 3,
        "wednesday": 4, "wednesdays": 4,
        "thursday": 5, "thursdays": 5,
        "friday": 6, "fridays": 6,
        "saturday": 7, "saturdays": 7
    ]

    /// Words that make "each" a repeat phrase ("each day", "each Monday"), unlike "each client".
    private static let eachTargets: Set<String> = ["day", "week", "month", "weekday", "weekdays"]

    /// Reads a repeat phrase out of spoken text. Case-insensitive.
    /// Repeat phrases are "every ...", "each day|week|month|weekday|<weekday name>", and
    /// "daily", "weekly", "monthly" (and other -ly repeat adverbs) only when used as an
    /// adverb: at the end of the sentence or followed by "at" or "from". "The daily
    /// report" and "each client" are not repeats.
    public static func parse(_ text: String) -> Parse {
        let lower = text.lowercased()
        let words = lower
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }

        let start = words.indices.first { index in
            if words[index] == "every" { return true }
            if words[index] == "each", index + 1 < words.count {
                let next = words[index + 1]
                return eachTargets.contains(next) || weekdayNumbers[next] != nil
            }
            return false
        }

        guard let start else {
            if isAdverb("daily", in: lower) { return .rule(.daily) }
            let otherAdverbs = ["weekly", "monthly", "hourly", "yearly", "annually", "fortnightly"]
            if otherAdverbs.contains(where: { isAdverb($0, in: lower) }) { return .unsupported }
            return .none
        }

        let rest = Array(words[(start + 1)...])
        guard let first = rest.first else { return .unsupported }

        if first == "day" {
            return .rule(.daily)
        }
        if first == "weekday" || first == "weekdays" {
            return .rule(.weekdays)
        }
        if let number = weekdayNumbers[first] {
            // "every Monday and Wednesday" is not a single rule.
            if rest.count >= 3, rest[1] == "and", weekdayNumbers[rest[2]] != nil {
                return .unsupported
            }
            return .rule(.weekly(weekday: number))
        }
        if first == "week", rest.count >= 3, rest[1] == "on", let number = weekdayNumbers[rest[2]] {
            return .rule(.weekly(weekday: number))
        }
        if first == "month", rest.count >= 3, rest[1] == "on" {
            let dayWord = rest[2] == "the" && rest.count >= 4 ? rest[3] : rest[2]
            if let day = dayNumber(dayWord) {
                return .rule(.monthly(day: day))
            }
        }
        return .unsupported
    }

    /// True when `word` is said as an adverb: last in the sentence (punctuation aside),
    /// before a sentence mark, or followed by "at" or "from".
    private static func isAdverb(_ word: String, in lower: String) -> Bool {
        let pattern = #"\b"# + word + #"\b(?=\s*[.!?;,]|\s*$|\s+(?:at|from)\b)"#
        return lower.range(of: pattern, options: .regularExpression) != nil
    }

    /// "5th" -> 5, "22nd" -> 22, "5" -> 5. Only 1...31.
    private static func dayNumber(_ word: String) -> Int? {
        var digits = word
        for suffix in ["st", "nd", "rd", "th"] where digits.hasSuffix(suffix) {
            digits = String(digits.dropLast(suffix.count))
            break
        }
        guard let value = Int(digits), (1...31).contains(value) else { return nil }
        return value
    }

    /// The first matching date strictly after `date`, at `date`'s hour and minute.
    public func next(after date: Date, calendar: Calendar) -> Date {
        switch self {
        case .daily:
            return nextDay(after: date, calendar: calendar) { _ in true }
        case .weekdays:
            return nextDay(after: date, calendar: calendar) { (2...6).contains($0) }
        case .weekly(let weekday):
            return nextDay(after: date, calendar: calendar) { $0 == weekday }
        case .monthly(let day):
            return nextMonthly(after: date, day: day, calendar: calendar)
        }
    }

    private func nextDay(after date: Date, calendar: Calendar, matches: (Int) -> Bool) -> Date {
        for offset in 1...14 {
            guard let candidate = calendar.date(byAdding: .day, value: offset, to: date) else { continue }
            if matches(calendar.component(.weekday, from: candidate)) {
                return candidate
            }
        }
        return date
    }

    private func nextMonthly(after date: Date, day: Int, calendar: Calendar) -> Date {
        let parts = calendar.dateComponents([.year, .month, .hour, .minute], from: date)
        var firstOfMonth = DateComponents()
        firstOfMonth.year = parts.year
        firstOfMonth.month = parts.month
        firstOfMonth.day = 1
        guard let base = calendar.date(from: firstOfMonth) else { return date }
        let wanted = max(1, day)

        for offset in 0..<24 {
            guard let month = calendar.date(byAdding: .month, value: offset, to: base) else { continue }
            let lastDay = calendar.range(of: .day, in: .month, for: month)?.count ?? 28
            var target = calendar.dateComponents([.year, .month], from: month)
            target.day = min(wanted, lastDay)
            target.hour = parts.hour
            target.minute = parts.minute
            if let candidate = calendar.date(from: target), candidate > date {
                return candidate
            }
        }
        return date
    }

    /// True when the rule allows `date`'s day ("every weekday" does not allow a Saturday).
    public func allows(_ date: Date, calendar: Calendar) -> Bool {
        let weekday = calendar.component(.weekday, from: date)
        switch self {
        case .daily:
            return true
        case .weekdays:
            return (2...6).contains(weekday)
        case .weekly(let wanted):
            return weekday == wanted
        case .monthly(let day):
            let lastDay = calendar.range(of: .day, in: .month, for: date)?.count ?? 28
            return calendar.component(.day, from: date) == min(max(1, day), lastDay)
        }
    }

    /// `date` itself when the rule allows its day, otherwise the next allowed day at the
    /// same hour and minute.
    public func firstOccurrence(onOrAfter date: Date, calendar: Calendar) -> Date {
        if allows(date, calendar: calendar) { return date }
        return next(after: date, calendar: calendar)
    }
}

/// Moving a repeating item on to its next occurrence.
public enum Recurrence: Sendable {
    /// An occurrence stays current this long after it is due (or after its alert, if
    /// later), so its 3 repeats every 5 minutes can still fire.
    public static let graceMinutes = 15

    private static let maxSteps = 5000

    /// A repeating item whose current occurrence is done, or more than 15 minutes past,
    /// moved to its next occurrence that is not yet past: `doneAt` and `snoozedUntil`
    /// are cleared. Any other item comes back unchanged.
    public static func rollForward(_ item: Item, now: Date, calendar: Calendar) -> Item {
        guard let rule = item.repeatRule, let start = item.due else { return item }
        let grace = Double(graceMinutes) * 60
        let alert = item.alertAt ?? start
        let currentEnd = max(start, alert).addingTimeInterval(grace)
        guard item.doneAt != nil || now > currentEnd else { return item }

        var due = start
        var steps = 0
        repeat {
            let next = rule.next(after: due, calendar: calendar)
            if next <= due { break }   // the rule could not advance
            due = next
            steps += 1
        } while now > due.addingTimeInterval(grace) && steps < maxSteps

        if steps == 0 { return item }
        var rolled = item
        rolled.due = due
        rolled.doneAt = nil
        rolled.snoozedUntil = nil
        return rolled
    }

    /// `rollForward` applied to every item.
    public static func rollForward(_ items: [Item], now: Date, calendar: Calendar) -> [Item] {
        items.map { rollForward($0, now: now, calendar: calendar) }
    }
}
