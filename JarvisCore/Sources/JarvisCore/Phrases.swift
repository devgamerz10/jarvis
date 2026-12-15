import Foundation

public enum Phrases: Sendable {
    public static let notCaught = "I didn't catch that."
    public static let stillNoTime = "I still don't have a time, so I saved nothing."
    public static let unsupportedRepeat = "I can repeat every day, every weekday, every week or every month."
    public static let notFound = "I couldn't find that."
    public static let noted = "Noted."

    private static let weekdayNames = [
        "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"
    ]
    private static let monthNames = [
        "January", "February", "March", "April", "May", "June",
        "July", "August", "September", "October", "November", "December"
    ]

    /// "Client call now" / "Rao family review in 10 minutes".
    public static func alert(for item: Item) -> String {
        let title = capitalized(item.title)
        if item.leadMinutes <= 0 {
            return "\(title) now"
        }
        let unit = item.leadMinutes == 1 ? "minute" : "minutes"
        return "\(title) in \(item.leadMinutes) \(unit)"
    }

    public static func confirmation(for outcome: Outcome, now: Date, calendar: Calendar) -> String {
        switch outcome {
        case .save(let item):
            return saved(item, now: now, calendar: calendar)
        case .update(let item):
            if item.doneAt != nil {
                return "Marked \(item.title) done."
            }
            if let due = item.due {
                return "Moved \(item.title) to \(whenPhrase(due, now: now, calendar: calendar))."
            }
            return "Updated \(item.title)."
        case .remove(let item):
            return "Deleted \(item.title)."
        case .askBack(let question):
            return question
        case .refuse(let sentence):
            return sentence
        case .choose(let items):
            let parts = items.map { describe($0, now: now, calendar: calendar) }
            let list: String
            if parts.count <= 1 {
                list = parts.joined()
            } else {
                list = parts.dropLast().joined(separator: ", ") + ", and " + (parts.last ?? "")
            }
            return "I found \(items.count): \(list). Which one?"
        case .answer(let items):
            if items.isEmpty { return notFound }
            return items.map { describe($0, now: now, calendar: calendar) }.joined(separator: ". ") + "."
        }
    }

    // MARK: - Time wording

    /// "Friday 4 pm", "today 4:30 pm", "18 December 12 am".
    static func whenPhrase(_ date: Date, now: Date, calendar: Calendar) -> String {
        return dayPhrase(date, now: now, calendar: calendar) + " " + clockPhrase(date, calendar: calendar)
    }

    /// "today", "tomorrow", the weekday name within the next 6 days, otherwise "18 December".
    static func dayPhrase(_ date: Date, now: Date, calendar: Calendar) -> String {
        let startNow = calendar.startOfDay(for: now)
        let startDate = calendar.startOfDay(for: date)
        let days = calendar.dateComponents([.day], from: startNow, to: startDate).day ?? 0
        if days == 0 { return "today" }
        if days == 1 { return "tomorrow" }
        if days >= 2 && days <= 6 {
            return weekdayName(calendar.component(.weekday, from: date))
        }
        let day = calendar.component(.day, from: date)
        let month = calendar.component(.month, from: date)
        let monthName = (month >= 1 && month <= 12) ? monthNames[month - 1] : ""
        return "\(day) \(monthName)"
    }

    /// 12-hour clock: "4 pm", "4:30 pm", "12 pm" for noon, "12 am" for midnight.
    static func clockPhrase(_ date: Date, calendar: Calendar) -> String {
        let hour = calendar.component(.hour, from: date)
        let minute = calendar.component(.minute, from: date)
        let hour12 = hour % 12 == 0 ? 12 : hour % 12
        let suffix = hour < 12 ? "am" : "pm"
        if minute == 0 {
            return "\(hour12) \(suffix)"
        }
        let minuteText = minute < 10 ? "0\(minute)" : "\(minute)"
        return "\(hour12):\(minuteText) \(suffix)"
    }

    /// 1 = Sunday.
    static func weekdayName(_ weekday: Int) -> String {
        guard weekday >= 1 && weekday <= 7 else { return "" }
        return weekdayNames[weekday - 1]
    }

    // MARK: - Helpers

    private static func saved(_ item: Item, now: Date, calendar: Calendar) -> String {
        if item.kind == .note {
            return noted
        }
        let label = item.kind == .meeting ? "Meeting" : "Reminder"
        let when: String
        if let rule = item.repeatRule, let due = item.due {
            when = repeatPhrase(rule) + " " + clockPhrase(due, calendar: calendar)
        } else if let due = item.due {
            when = whenPhrase(due, now: now, calendar: calendar)
        } else {
            return "\(label) set, \(item.title)."
        }
        var sentence = "\(label) set, \(when), \(item.title)."
        if item.kind == .meeting && item.leadMinutes > 0 {
            let unit = item.leadMinutes == 1 ? "minute" : "minutes"
            sentence += " I will alert you \(item.leadMinutes) \(unit) before."
        }
        return sentence
    }

    private static func repeatPhrase(_ rule: RepeatRule) -> String {
        switch rule {
        case .daily:
            return "every day"
        case .weekdays:
            return "every weekday"
        case .weekly(let weekday):
            return "every \(weekdayName(weekday))"
        case .monthly(let day):
            return "every month on the \(ordinal(day))"
        }
    }

    private static func ordinal(_ n: Int) -> String {
        let lastTwo = n % 100
        if lastTwo >= 11 && lastTwo <= 13 { return "\(n)th" }
        switch n % 10 {
        case 1: return "\(n)st"
        case 2: return "\(n)nd"
        case 3: return "\(n)rd"
        default: return "\(n)th"
        }
    }

    private static func describe(_ item: Item, now: Date, calendar: Calendar) -> String {
        guard let due = item.due else { return item.title }
        return "\(item.title) \(whenPhrase(due, now: now, calendar: calendar))"
    }

    private static func capitalized(_ text: String) -> String {
        guard let first = text.first else { return text }
        return String(first).uppercased() + text.dropFirst()
    }
}
