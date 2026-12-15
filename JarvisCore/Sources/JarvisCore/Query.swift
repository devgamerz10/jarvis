import Foundation

public enum Query: Sendable {
    private static let maxItems = 8

    private static let stopWords: Set<String> = [
        "what", "whats", "s", "did", "do", "does", "i", "me", "my", "we", "you", "the", "a", "an",
        "say", "said", "tell", "about", "have", "has", "had", "is", "are", "was", "were", "be",
        "when", "who", "where", "which", "how", "any", "anything", "of", "on", "in", "for", "to",
        "and", "or", "with", "at", "it", "that", "this", "there", "got", "get", "show", "list",
        "remind", "reminder", "reminders", "meeting", "meetings", "note", "notes", "jarvis"
    ]

    /// Items that answer a question, newest or soonest first, at most 8.
    public static func items(
        for text: String,
        detected: Date?,
        in items: [Item],
        now: Date,
        calendar: Calendar
    ) -> [Item] {
        let lower = text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        // A repeating item is asked about at its current occurrence, not a stale one.
        let usable = Recurrence.rollForward(items, now: now, calendar: calendar)
            .filter { isUsable($0, now: now) }

        // "what's next", "next meeting", "next reminder"
        let wantsMeeting = lower.contains("next meeting")
        let wantsReminder = lower.contains("next reminder")
        if matches(#"\bwhat(?:'s|s| is)\s+next\b"#, in: lower) || wantsMeeting || wantsReminder {
            let upcoming = usable.filter { item in
                guard item.kind != .note, item.doneAt == nil, let due = item.due, due >= now else { return false }
                if wantsMeeting { return item.kind == .meeting }
                if wantsReminder { return item.kind == .reminder }
                return true
            }
            if let first = sortedByDue(upcoming).first { return [first] }
            return []
        }

        // "this week": the next 7 days
        if matches(#"\bthis week\b"#, in: lower) {
            let start = calendar.startOfDay(for: now)
            guard let end = calendar.date(byAdding: .day, value: 7, to: start) else { return [] }
            let week = usable.filter { item in
                guard item.kind != .note, let due = item.due else { return false }
                return due >= start && due < end
            }
            return Array(sortedByDue(week).prefix(maxItems))
        }

        // a named day
        if let day = detected {
            let onDay = usable.filter { item in
                guard item.kind != .note, let due = item.due else { return false }
                return calendar.isDate(due, inSameDayAs: day)
            }
            return Array(sortedByDue(onDay).prefix(maxItems))
        }

        // shared words with titles, notes included
        let wanted = words(lower).subtracting(stopWords)
        if wanted.isEmpty { return [] }
        var scored: [(item: Item, score: Int, index: Int)] = []
        for (index, item) in usable.enumerated() {
            let score = wanted.intersection(words(item.title.lowercased())).count
            if score > 0 { scored.append((item, score, index)) }
        }
        scored.sort { a, b in
            if a.score != b.score { return a.score > b.score }
            switch (a.item.due, b.item.due) {
            case let (x?, y?):
                if x != y { return x < y }
            case (.some, .none):
                return true
            case (.none, .some):
                return false
            case (.none, .none):
                if a.item.createdAt != b.item.createdAt { return a.item.createdAt > b.item.createdAt }
            }
            return a.index < b.index
        }
        return Array(scored.prefix(maxItems).map { $0.item })
    }

    // MARK: - Helpers

    /// Done items count for 7 days after `doneAt`, then are excluded.
    private static func isUsable(_ item: Item, now: Date) -> Bool {
        guard let doneAt = item.doneAt else { return true }
        return now.timeIntervalSince(doneAt) <= 7 * 24 * 60 * 60
    }

    private static func sortedByDue(_ items: [Item]) -> [Item] {
        let indexed = items.enumerated().map { (index: $0.offset, item: $0.element) }
        let sorted = indexed.sorted { a, b in
            let x = a.item.due ?? Date.distantFuture
            let y = b.item.due ?? Date.distantFuture
            if x != y { return x < y }
            return a.index < b.index
        }
        return sorted.map { $0.item }
    }

    private static func words(_ lower: String) -> Set<String> {
        let parts = lower
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        return Set(parts)
    }

    private static func matches(_ pattern: String, in text: String) -> Bool {
        return text.range(of: pattern, options: .regularExpression) != nil
    }
}
