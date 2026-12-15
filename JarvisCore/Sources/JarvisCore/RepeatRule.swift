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

    /// Reads a repeat phrase out of spoken text. Case-insensitive.
    public static func parse(_ text: String) -> Parse {
        let words = text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }

        guard let start = words.firstIndex(where: { $0 == "every" || $0 == "each" }) else {
            if words.contains("daily") { return .rule(.daily) }
            let otherAdverbs: Set<String> = ["weekly", "monthly", "hourly", "yearly", "annually", "fortnightly"]
            if words.contains(where: { otherAdverbs.contains($0) }) { return .unsupported }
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
}
