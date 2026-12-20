import Foundation

/// One line of a briefing, and what it is about so the screen can mark it.
public struct PrepLine: Equatable, Hashable, Sendable {
    public enum Kind: Sendable {
        case who, note, decided, promised, reminder, nothing
    }

    public let kind: Kind
    public let text: String
}

/// What Jarvis already knows about the person in a coming meeting.
public struct MeetingPrep: Equatable, Identifiable, Sendable {
    public let itemID: UUID
    public let client: Client
    public let meetingAt: Date
    /// When the notification goes out: the meeting time minus the lead.
    public let fireAt: Date
    /// "Rao family, 4:00 PM"
    public let headline: String
    /// Two to four lines, most useful first.
    public let lines: [PrepLine]
    /// One or two sentences for reading aloud.
    public let spoken: String

    public var id: UUID { itemID }

    /// The lines as a notification body.
    public var body: String {
        lines.map { $0.text }.joined(separator: "\n")
    }
}

/// Builds briefings from stored data by rule. No model is involved, so the
/// words are the user's own and the dates are always right.
public enum Prep: Sendable {
    /// How long before the meeting the notification arrives.
    public static let lead: TimeInterval = 15 * 60
    /// The Today card shows from this long before the meeting...
    public static let showBefore: TimeInterval = 60 * 60
    /// ...until this long after it has started.
    public static let showAfter: TimeInterval = 10 * 60

    private static let daysAhead = 7
    private static let maxLines = 4
    /// A notification line longer than this is cut at a word.
    private static let lineLength = 90
    /// A person's first name alone is trusted only from this length ("Anika", not "Raj").
    private static let firstNameLength = 4
    /// Words this long may be one slip of the ear away from the saved name.
    private static let tolerantLength = 6

    /// A reminder with one of these words is a meeting with a person: "call Rao".
    private static let meetingWords: Set<String> = [
        "call", "meet", "meeting", "visit", "phone", "ring", "lunch", "dinner", "coffee",
    ]
    private static let monthNames = [
        "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
    ]

    public static let nothingOnRecord = "Nothing on record yet. Ask what matters most to them."

    // MARK: - Building

    /// The briefing for one item; nil unless it is an open meeting (or a reminder
    /// that reads as one) whose title names a saved client.
    public static func build(
        for item: Item,
        clients: [Client],
        notes: [ClientNote],
        recaps: [Recap],
        items: [Item],
        now: Date,
        calendar: Calendar,
        lead: TimeInterval = Prep.lead
    ) -> MeetingPrep? {
        guard item.doneAt == nil, let due = item.due, isMeeting(item),
              let client = named(in: item.title, among: clients)
        else { return nil }

        let lastNote = notes
            .filter { $0.clientID == client.id && !tidy($0.text).isEmpty }
            .max { $0.createdAt < $1.createdAt }
        let lastRecap = recaps
            .filter { $0.startedAt <= now && mentions(client, in: $0, clients: clients) }
            .max { $0.startedAt < $1.startedAt }
        let openActions = lastRecap.map { unticked($0) } ?? []
        let reminders = items
            .filter { other in
                other.id != item.id && other.kind == .reminder && other.doneAt == nil
                    && named(in: other.title, among: clients)?.id == client.id
            }
            .sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }

        var lines = [PrepLine(kind: .who, text: clip(who(client, now: now, calendar: calendar)))]
        if let note = lastNote {
            let label = "Last note, \(day(note.createdAt, now: now, calendar: calendar))"
            lines.append(PrepLine(kind: .note, text: clip("\(label): \(tidy(note.text))")))
        }
        if let recap = lastRecap {
            let when = day(recap.startedAt, now: now, calendar: calendar)
            lines.append(PrepLine(kind: .decided, text: clip("Last meeting, \(when): \(point(of: recap))")))
            if let first = openActions.first {
                let label = openActions.count == 1 ? "Open action" : "Open actions (\(openActions.count))"
                lines.append(PrepLine(kind: .promised, text: clip("\(label), \(when): \(first)")))
            }
        }
        if let first = reminders.first {
            var label = reminders.count == 1 ? "Open reminder" : "Open reminders (\(reminders.count))"
            if let firstDue = first.due {
                label += ", due \(day(firstDue, now: now, calendar: calendar))"
            }
            lines.append(PrepLine(kind: .reminder, text: clip("\(label): \(tidy(first.title))")))
        }
        // What is still owed says more than what was agreed, so that line gives way.
        if lines.count > maxLines {
            lines.removeAll { $0.kind == .decided }
        }
        if lines.count == 1 {
            lines.append(PrepLine(kind: .nothing, text: nothingOnRecord))
        }

        return MeetingPrep(
            itemID: item.id,
            client: client,
            meetingAt: due,
            fireAt: due.addingTimeInterval(-lead),
            headline: "\(client.name), \(clock(due, calendar: calendar))",
            lines: lines,
            spoken: spoken(
                client, due: due, calendar: calendar,
                action: openActions.first,
                reminder: reminders.first.map { tidy($0.title) },
                note: lastNote.map { tidy($0.text) },
                point: lastRecap.map { point(of: $0) })
        )
    }

    /// The briefings to schedule: meetings in the next 7 days whose notification
    /// time is still ahead, earliest first, at most `limit`.
    public static func upcoming(
        _ items: [Item],
        clients: [Client],
        notes: [ClientNote],
        recaps: [Recap],
        now: Date,
        calendar: Calendar,
        lead: TimeInterval = Prep.lead,
        limit: Int = 6
    ) -> [MeetingPrep] {
        if clients.isEmpty { return [] }
        // A repeating meeting is briefed at its current occurrence.
        let current = Recurrence.rollForward(items, now: now, calendar: calendar)
        let end = calendar.date(byAdding: .day, value: daysAhead, to: now) ?? now
        let soon = current
            .filter { item in
                guard let due = item.due else { return false }
                return due <= end && due.addingTimeInterval(-lead) > now
            }
            .sorted { ($0.due ?? now) < ($1.due ?? now) }

        var preps: [MeetingPrep] = []
        for item in soon {
            if preps.count >= limit { break }
            if let prep = build(
                for: item, clients: clients, notes: notes, recaps: recaps,
                items: current, now: now, calendar: calendar, lead: lead)
            {
                preps.append(prep)
            }
        }
        return preps
    }

    /// The briefing for the Today card: the earliest meeting that starts within
    /// the hour or started less than ten minutes ago.
    public static func current(
        _ items: [Item],
        clients: [Client],
        notes: [ClientNote],
        recaps: [Recap],
        now: Date,
        calendar: Calendar
    ) -> MeetingPrep? {
        if clients.isEmpty { return nil }
        let current = Recurrence.rollForward(items, now: now, calendar: calendar)
        let near = current
            .filter { item in
                guard let due = item.due else { return false }
                return due > now.addingTimeInterval(-showAfter) && due <= now.addingTimeInterval(showBefore)
            }
            .sorted { ($0.due ?? now) < ($1.due ?? now) }
        for item in near {
            if let prep = build(
                for: item, clients: clients, notes: notes, recaps: recaps,
                items: current, now: now, calendar: calendar)
            {
                return prep
            }
        }
        return nil
    }

    // MARK: - Who the title names

    static func isMeeting(_ item: Item) -> Bool {
        switch item.kind {
        case .meeting: return true
        case .reminder: return !meetingWords.isDisjoint(with: tokens(item.title))
        case .note: return false
        }
    }

    /// The one client a title names, or nil when it names nobody or could mean two.
    /// The whole saved name beats the company, which beats a first name alone.
    static func named(in title: String, among clients: [Client]) -> Client? {
        let said = ClientMatch.words(title)
        if said.isEmpty { return nil }
        var best: (client: Client, points: Int)?
        var tied = false
        for client in clients {
            guard let score = points(said, client, among: clients) else { continue }
            if let current = best, score <= current.points {
                if score == current.points { tied = true }
            } else {
                best = (client, score)
                tied = false
            }
        }
        return tied ? nil : best?.client
    }

    private static func points(_ said: [String], _ client: Client, among clients: [Client]) -> Int? {
        let name = ClientMatch.words(client.name)
        if !name.isEmpty && name.allSatisfy({ has($0, in: said) }) {
            return 100 + name.count
        }
        let company = ClientMatch.words(client.company ?? "")
        if !company.isEmpty && company.allSatisfy({ said.contains($0) }) {
            return 50 + company.count
        }
        // "Meet Anika" for Anika Shah: only when no other client shares the word.
        if let first = name.first, first.count >= firstNameLength, said.contains(first) {
            let shared = clients.contains { $0.id != client.id && ClientMatch.words($0.name).contains(first) }
            return shared ? nil : 10
        }
        return nil
    }

    /// A whole word of the title; a long word may be one slip away, a short one never
    /// ("Rao" is not "Raopura", and not "Ram").
    private static func has(_ word: String, in said: [String]) -> Bool {
        if said.contains(word) { return true }
        guard word.count >= tolerantLength else { return false }
        return said.contains { $0.count >= tolerantLength && ClientMatch.similar(word, $0) }
    }

    /// True when the recap's title names the client, or their whole name is in its
    /// summary, actions or transcript. The transcript is matched exactly: among
    /// thousands of words a near miss is too easy.
    static func mentions(_ client: Client, in recap: Recap, clients: [Client]) -> Bool {
        if named(in: recap.title, among: clients)?.id == client.id { return true }
        let name = ClientMatch.words(client.name)
        if name.isEmpty { return false }
        let written = ClientMatch.words(([recap.title] + recap.summary + recap.actions).joined(separator: " "))
        if name.allSatisfy({ has($0, in: written) }) { return true }
        // One word ("Rao") turns up in too many meetings to prove this one was his.
        guard name.count >= 2 else { return false }
        return name.allSatisfy { heard($0, in: recap.transcript) }
    }

    private static func tokens(_ text: String) -> Set<String> {
        Set(text.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted))
    }

    /// The word as a whole word of the transcript, found without copying the transcript:
    /// this runs while the Today screen draws.
    private static func heard(_ word: String, in text: String) -> Bool {
        var from = text.startIndex
        while let found = text.range(of: word, options: .caseInsensitive, range: from..<text.endIndex) {
            let before = found.lowerBound == text.startIndex ? nil : text[text.index(before: found.lowerBound)]
            let after = found.upperBound == text.endIndex ? nil : text[found.upperBound]
            let inside = { (c: Character?) in c.map { $0.isLetter || $0.isNumber } ?? false }
            if !inside(before) && !inside(after) { return true }
            from = found.upperBound
        }
        return false
    }

    // MARK: - Wording

    /// "Rao family, Lumen Foods", or "Rao family, added 3 Dec" when no company is saved.
    private static func who(_ client: Client, now: Date, calendar: Calendar) -> String {
        let company = tidy(client.company ?? "")
        if !company.isEmpty && company.lowercased() != client.name.lowercased() {
            return "\(client.name), \(company)"
        }
        return "\(client.name), added \(day(client.createdAt, now: now, calendar: calendar))"
    }

    /// The recap's first summary point, or its title when no summary was made.
    private static func point(of recap: Recap) -> String {
        recap.summary.map(tidy).first { !$0.isEmpty } ?? tidy(recap.title)
    }

    /// The recap's actions that are not ticked, in order.
    private static func unticked(_ recap: Recap) -> [String] {
        recap.actions.enumerated()
            .filter { !recap.doneActions.contains($0.offset) }
            .map { tidy($0.element) }
            .filter { !$0.isEmpty }
    }

    /// Who and when, then the one thing most worth hearing on the way in.
    private static func spoken(
        _ client: Client,
        due: Date,
        calendar: Calendar,
        action: String?,
        reminder: String?,
        note: String?,
        point: String?
    ) -> String {
        let company = tidy(client.company ?? "")
        let named = company.isEmpty || company.lowercased() == client.name.lowercased()
            ? client.name : "\(client.name), \(company),"
        let opening = "\(named) at \(Phrases.clockPhrase(due, calendar: calendar))."
        if let action { return "\(opening) Still open from last time: \(action)." }
        if let reminder { return "\(opening) Still open: \(reminder)." }
        if let note { return "\(opening) Last note: \(note)." }
        if let point { return "\(opening) Last time: \(point)." }
        return "\(opening) \(nothingOnRecord)"
    }

    /// "today", "yesterday", "tomorrow", "12 Dec", or "12 Dec 2025" in another year.
    static func day(_ date: Date, now: Date, calendar: Calendar) -> String {
        let from = calendar.startOfDay(for: now)
        let to = calendar.startOfDay(for: date)
        switch calendar.dateComponents([.day], from: from, to: to).day ?? 0 {
        case 0: return "today"
        case -1: return "yesterday"
        case 1: return "tomorrow"
        default: break
        }
        let month = calendar.component(.month, from: date)
        let name = monthNames.indices.contains(month - 1) ? monthNames[month - 1] : ""
        let text = "\(calendar.component(.day, from: date)) \(name)"
        let year = calendar.component(.year, from: date)
        return year == calendar.component(.year, from: now) ? text : "\(text) \(year)"
    }

    /// "4:00 PM", as the screens write a time.
    static func clock(_ date: Date, calendar: Calendar) -> String {
        let hour = calendar.component(.hour, from: date)
        let minute = calendar.component(.minute, from: date)
        let hour12 = hour % 12 == 0 ? 12 : hour % 12
        return "\(hour12):\(minute < 10 ? "0" : "")\(minute) \(hour < 12 ? "AM" : "PM")"
    }

    /// One line, single spaces, no punctuation at the edges.
    private static func tidy(_ text: String) -> String {
        let line = text
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return ClientCommand.trimmed(line)
    }

    /// Cut at a word with "…" when longer than a notification line.
    static func clip(_ text: String) -> String {
        if text.count <= lineLength { return text }
        var kept = text.prefix(lineLength - 1)
        if let space = kept.lastIndex(of: " ") { kept = kept[..<space] }
        return ClientCommand.trimmed(String(kept)) + "\u{2026}"
    }
}
