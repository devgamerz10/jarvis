import Foundation

public enum Phrases: Sendable {
    public static let notCaught = "I didn't catch that."
    public static let stillNoTime = "I still don't have a time, so I saved nothing."
    public static let unsupportedRepeat = "I can repeat every day, every weekday, every week or every month."
    public static let notFound = "I couldn't find that."
    public static let noted = "Noted."
    public static let cancelled = "Cancelled."
    public static let nothingToCancel = "Nothing to cancel."
    /// Said only when the item just saved or moved got no alert because of iOS's limit.
    public static let savedWithoutAlert =
        "I can only hold 64 alerts at once, so this one is saved without an alert."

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

    /// `askedDay` is the day the question named, so an empty answer can say "Nothing on Friday."
    public static func confirmation(
        for outcome: Outcome,
        now: Date,
        calendar: Calendar,
        askedDay: Date? = nil
    ) -> String {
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
            return answer(items, day: askedDay, now: now, calendar: calendar)
        case .cancelLast:
            return cancelled
        }
    }

    // MARK: - Answers

    /// Used when the model is unavailable, and as the facts given to the model.
    /// `day` is the day the question named: an empty list then reads "Nothing on Friday."
    public static func answer(_ items: [Item], day: Date? = nil, now: Date, calendar: Calendar) -> String {
        if items.isEmpty {
            guard let day = day else { return "Nothing found." }
            let phrase = dayPhrase(day, now: now, calendar: calendar)
            let isRelative = (phrase == "today" || phrase == "tomorrow")
            return isRelative ? "Nothing \(phrase)." : "Nothing on \(phrase)."
        }
        let readLimit = 5
        let read = items.prefix(readLimit).map { describe($0, now: now, calendar: calendar) }
        var sentence = read.joined(separator: ", ")
        if items.count > readLimit {
            sentence += ", and \(items.count - readLimit) more."
        } else {
            sentence += "."
        }
        return sentence
    }

    /// Today's undone meetings and reminders still to come, then what is overdue.
    public static func morningBrief(_ items: [Item], now: Date, calendar: Calendar) -> String {
        var today: [Item] = []
        var overdue = 0
        // A repeating item counts at its current occurrence, never as overdue forever.
        for item in Recurrence.rollForward(items, now: now, calendar: calendar) {
            guard item.kind != .note, item.doneAt == nil, let due = item.due else { continue }
            if due < now {
                overdue += 1
            } else if calendar.isDate(due, inSameDayAs: now) {
                today.append(item)
            }
        }
        today.sort { ($0.due ?? now) < ($1.due ?? now) }
        let meetings = today.filter { $0.kind == .meeting }
        let reminders = today.filter { $0.kind == .reminder }

        var parts: [String] = []
        let count = meetings.count
        let countWord = countWords.indices.contains(count) ? countWords[count] : "\(count)"
        if count == 0 {
            parts.append("No meetings today.")
        } else {
            parts.append("\(countWord) meeting\(count == 1 ? "" : "s") today.")
        }
        if let first = meetings.first, let due = first.due {
            parts.append("The first is \(first.title) at \(clockPhrase(due, calendar: calendar)).")
        }
        if !reminders.isEmpty {
            parts.append("\(reminders.count) reminder\(reminders.count == 1 ? "" : "s") today.")
        }
        if overdue > 0 {
            parts.append("\(overdue) overdue.")
        }
        return parts.joined(separator: " ")
    }

    /// The brief as it is spoken from the Today screen: a greeting for the time of day,
    /// then the day in short sentences, so the voice has places to pause.
    public static func spokenBrief(_ items: [Item], now: Date, calendar: Calendar) -> String {
        var today: [Item] = []
        var overdue = 0
        for item in Recurrence.rollForward(items, now: now, calendar: calendar) {
            guard item.kind != .note, item.doneAt == nil, let due = item.due else { continue }
            if due < now {
                overdue += 1
            } else if calendar.isDate(due, inSameDayAs: now) {
                today.append(item)
            }
        }
        today.sort { ($0.due ?? now) < ($1.due ?? now) }
        let meetings = today.filter { $0.kind == .meeting }
        let reminders = today.filter { $0.kind == .reminder }

        let hour = calendar.component(.hour, from: now)
        var parts = [hour < 12 ? "Good morning." : (hour < 17 ? "Good afternoon." : "Good evening.")]
        if today.isEmpty && overdue == 0 {
            parts.append("Your day is clear.")
            parts.append("Nothing is due.")
            return parts.joined(separator: " ")
        }
        parts.append(today.isEmpty ? "Nothing more is due today." : "Here is your day.")

        func word(_ count: Int) -> String {
            countWords.indices.contains(count) ? countWords[count].lowercased() : "\(count)"
        }
        if !meetings.isEmpty {
            parts.append("You have \(word(meetings.count)) meeting\(meetings.count == 1 ? "" : "s").")
            if let first = meetings.first, let due = first.due {
                let lead = meetings.count == 1 ? "It is" : "The first is"
                parts.append("\(lead) \(first.title), at \(clockPhrase(due, calendar: calendar)).")
            }
        }
        if !reminders.isEmpty {
            let also = meetings.isEmpty ? "You have" : "And"
            parts.append("\(also) \(word(reminders.count)) reminder\(reminders.count == 1 ? "" : "s").")
            for (index, item) in reminders.prefix(3).enumerated() {
                let lead = index == 0 ? "First" : (index == 1 ? "Then" : "After that")
                parts.append("\(lead), \(item.title), at \(clockPhrase(item.due ?? now, calendar: calendar)).")
            }
        }
        if overdue > 0 {
            parts.append(overdue == 1 ? "One thing is overdue." : "\(capitalized(word(overdue))) things are overdue.")
        }
        return parts.joined(separator: " ")
    }

    /// The morning notification for the day of `now`: what is due that day, earliest
    /// first, and how much is overdue. Nil when there is nothing to say.
    public static func lockScreenBrief(_ items: [Item], now: Date, calendar: Calendar) -> String? {
        var today: [Item] = []
        var overdue = 0
        for item in Recurrence.rollForward(items, now: now, calendar: calendar) {
            guard item.kind != .note, item.doneAt == nil, let due = item.due else { continue }
            if due < now {
                overdue += 1
            } else if calendar.isDate(due, inSameDayAs: now) {
                today.append(item)
            }
        }
        guard !today.isEmpty || overdue > 0 else { return nil }
        today.sort { ($0.due ?? now) < ($1.due ?? now) }
        var parts = today.prefix(4).map { item in
            "\(clockPhrase(item.due ?? now, calendar: calendar)) \(capitalized(item.title))"
        }
        if today.count > 4 { parts.append("and \(today.count - 4) more") }
        var text = parts.joined(separator: ", ")
        if overdue > 0 {
            text += (text.isEmpty ? "" : ". ") + "\(overdue) overdue"
        }
        return text + "."
    }

    private static let countWords = [
        "No", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine", "Ten"
    ]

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
