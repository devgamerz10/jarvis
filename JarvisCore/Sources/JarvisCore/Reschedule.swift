import Foundation

/// "Push everything today by one hour", "move all my meetings to tomorrow": one sentence
/// that moves the rest of today. A single named item is the Planner's job, not this one's.
public struct RescheduleCommand: Equatable, Sendable {
    public enum Shift: Equatable, Sendable {
        case minutes(Int)
        case tomorrow
    }

    public enum Scope: Equatable, Sendable {
        case everything, meetings, reminders
    }

    public var shift: Shift
    public var scope: Scope

    public init(shift: Shift, scope: Scope = .everything) {
        self.shift = shift
        self.scope = scope
    }

    private static let verbs: Set<String> = ["push", "move", "shift", "delay", "postpone", "reschedule"]
    private static let numbers: [String: Int] = [
        "a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6,
        "ten": 10, "fifteen": 15, "twenty": 20, "thirty": 30, "forty": 40, "fortyfive": 45
    ]
    /// Words that may stand around the command. Any other word names something, and then
    /// the sentence is about one item and must not move the whole day.
    private static let filler: Set<String> = [
        "please", "jarvis", "can", "could", "you", "my", "of", "the", "for", "today", "todays", "s",
        "by", "back", "to", "till", "until", "rest", "day", "and", "out", "on", "from", "in"
    ]
    private static let scopes: [String: Scope] = [
        "everything": .everything, "all": .everything, "tasks": .everything, "things": .everything,
        "schedule": .everything, "meetings": .meetings, "reminders": .reminders
    ]

    public static func parse(_ text: String) -> RescheduleCommand? {
        let joined = text.lowercased()
            .replacingOccurrences(of: "forty-five", with: "fortyfive")
            .replacingOccurrences(of: "forty five", with: "fortyfive")
        let words = joined.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        guard words.contains(where: verbs.contains) else { return nil }
        // Pulling the day earlier is not offered, and must not be read as later.
        var scope: Scope?
        var amount: Int?
        var half = false
        var unit: Int?
        var tomorrow = false
        for word in words {
            if verbs.contains(word) { continue }
            if let found = scopes[word] {
                // "all my meetings" is about the meetings.
                if scope == nil || scope == .everything { scope = found }
            } else if word == "tomorrow" {
                tomorrow = true
            } else if word == "half" {
                half = true
            } else if ["hour", "hours", "hr", "hrs"].contains(word) {
                unit = 60
            } else if ["minute", "minutes", "min", "mins"].contains(word) {
                unit = 1
            } else if let number = Int(word) ?? numbers[word] {
                // "half an hour" and "one and a half hours": the article is not a second number.
                if word == "a" || word == "an" {
                    if amount == nil && !half { amount = 1 }
                } else {
                    if let amount, amount != 1 { return nil }
                    amount = number
                }
            } else if !filler.contains(word) {
                return nil
            }
        }
        guard let scope else { return nil }
        if tomorrow {
            return unit == nil && amount == nil && !half ? RescheduleCommand(shift: .tomorrow, scope: scope) : nil
        }
        guard let unit else { return nil }
        let minutes: Int
        if half {
            guard unit == 60 else { return nil }
            minutes = (amount ?? 0) * 60 + 30
        } else {
            guard let amount else { return nil }
            minutes = amount * unit
        }
        guard minutes > 0, minutes <= 12 * 60 else { return nil }
        return RescheduleCommand(shift: .minutes(minutes), scope: scope)
    }

    /// What the command changes: the items as they will be, and how many repeating ones
    /// were left alone, since moving one would move every later occurrence.
    public func plan(_ items: [Item], now: Date, calendar: Calendar) -> (moved: [Item], repeating: Int) {
        var moved: [Item] = []
        var repeating = 0
        for item in items {
            guard item.doneAt == nil, let due = item.due, due >= now, calendar.isDate(due, inSameDayAs: now),
                  includes(item.kind) else { continue }
            if item.repeatRule != nil {
                repeating += 1
                continue
            }
            let later: Date?
            switch shift {
            case .minutes(let minutes): later = due.addingTimeInterval(Double(minutes) * 60)
            case .tomorrow: later = calendar.date(byAdding: .day, value: 1, to: due)
            }
            guard let later else { continue }
            var next = item
            next.due = later
            next.snoozedUntil = nil
            moved.append(next)
        }
        return (moved, repeating)
    }

    private func includes(_ kind: ItemKind) -> Bool {
        switch scope {
        case .everything: return kind != .note
        case .meetings: return kind == .meeting
        case .reminders: return kind == .reminder
        }
    }

    /// What Jarvis says afterwards.
    public func sentence(moved: Int, repeating: Int) -> String {
        let left = repeating == 0 ? "" : " Repeating ones stay where they are."
        guard moved > 0 else { return "Nothing left today to move." + left }
        let things = moved == 1 ? "1 thing" : "\(moved) things"
        switch shift {
        case .tomorrow:
            return "Moved \(things) to tomorrow, at the same time." + left
        case .minutes(let minutes):
            return "Moved \(things) by \(Self.length(minutes))." + left
        }
    }

    private static func length(_ minutes: Int) -> String {
        let hours = minutes / 60
        let rest = minutes % 60
        var parts: [String] = []
        if hours > 0 { parts.append(hours == 1 ? "1 hour" : "\(hours) hours") }
        if rest > 0 { parts.append(rest == 1 ? "1 minute" : "\(rest) minutes") }
        return parts.joined(separator: " ")
    }
}
