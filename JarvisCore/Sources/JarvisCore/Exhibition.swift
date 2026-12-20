import Foundation

/// One card scanned at a trade fair: a pointer to the saved scanned card, a short
/// note and, if wanted, a day to follow up. The card itself stays in the scanned
/// cards list; nothing here ever makes a client.
public struct ExhibitionEntry: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    /// The saved scanned card this entry points to.
    public var cardID: UUID
    public var note: String
    /// The day to follow up (start of that day); nil when none was chosen.
    public var followUp: Date?
    public var scannedAt: Date
    /// A copy of what the card showed, so the list still reads if the card is deleted later.
    public var name: String?
    public var company: String?
    public var phone: String?
    /// The reminder made for this entry; once set, "Remind me of all" skips it.
    public var reminderID: UUID?

    public init(
        id: UUID = UUID(),
        cardID: UUID,
        note: String = "",
        followUp: Date? = nil,
        scannedAt: Date,
        name: String? = nil,
        company: String? = nil,
        phone: String? = nil,
        reminderID: UUID? = nil
    ) {
        self.id = id
        self.cardID = cardID
        self.note = note
        self.followUp = followUp
        self.scannedAt = scannedAt
        self.name = name
        self.company = company
        self.phone = phone
        self.reminderID = reminderID
    }

    // Written by hand so a file saved before a field existed still loads.
    private enum Keys: String, CodingKey {
        case id, cardID, note, followUp, scannedAt, name, company, phone, reminderID
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        cardID = try c.decode(UUID.self, forKey: .cardID)
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        followUp = try c.decodeIfPresent(Date.self, forKey: .followUp)
        scannedAt = try c.decodeIfPresent(Date.self, forKey: .scannedAt) ?? Date(timeIntervalSince1970: 0)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        company = try c.decodeIfPresent(String.self, forKey: .company)
        phone = try c.decodeIfPresent(String.self, forKey: .phone)
        reminderID = try c.decodeIfPresent(UUID.self, forKey: .reminderID)
    }

    /// The person, else the company, else "Card".
    public var heading: String {
        if let name, !name.isEmpty { return name }
        if let company, !company.isEmpty { return company }
        return "Card"
    }
}

public struct Exhibition: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var startedAt: Date
    /// nil while the exhibition is still open.
    public var endedAt: Date?
    public var entries: [ExhibitionEntry]

    public init(
        id: UUID = UUID(),
        name: String,
        startedAt: Date,
        endedAt: Date? = nil,
        entries: [ExhibitionEntry] = []
    ) {
        self.id = id
        self.name = name
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.entries = entries
    }

    private enum Keys: String, CodingKey {
        case id, name, startedAt, endedAt, entries
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        startedAt = try c.decodeIfPresent(Date.self, forKey: .startedAt) ?? Date(timeIntervalSince1970: 0)
        endedAt = try c.decodeIfPresent(Date.self, forKey: .endedAt)
        entries = try c.decodeIfPresent([ExhibitionEntry].self, forKey: .entries) ?? []
    }
}

/// How the owner chose to follow up on one card.
public enum FollowUpChoice: Equatable, Sendable {
    case none, tomorrow, monday
    case day(Date)
}

public enum ExhibitionRules: Sendable {
    /// Reminders for follow-ups go off at this hour.
    static let reminderHour = 10

    /// "Exhibition, 20 Dec".
    public static func defaultName(now: Date, calendar: Calendar) -> String {
        "Exhibition, " + format("d MMM", now, calendar)
    }

    /// The name as typed, or the default when it is empty.
    public static func name(_ typed: String, now: Date, calendar: Calendar) -> String {
        let trimmed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? defaultName(now: now, calendar: calendar) : trimmed
    }

    /// The start of the chosen day; nil for no follow-up. "Monday" is the next Monday
    /// after today, a week on when today is one.
    public static func day(for choice: FollowUpChoice, now: Date, calendar: Calendar) -> Date? {
        let today = calendar.startOfDay(for: now)
        switch choice {
        case .none:
            return nil
        case .tomorrow:
            return calendar.date(byAdding: .day, value: 1, to: today)
        case .monday:
            let weekday = calendar.component(.weekday, from: today)  // Sunday is 1, Monday 2
            let ahead = (2 - weekday + 7) % 7
            return calendar.date(byAdding: .day, value: ahead == 0 ? 7 : ahead, to: today)
        case .day(let date):
            return calendar.startOfDay(for: date)
        }
    }

    /// Nearest follow-up day first; entries with no day last. Ties keep scan order.
    public static func ordered(_ entries: [ExhibitionEntry]) -> [ExhibitionEntry] {
        entries.sorted { a, b in
            switch (a.followUp, b.followUp) {
            case let (x?, y?):
                if x != y { return x < y }
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            case (nil, nil):
                break
            }
            return a.scannedAt < b.scannedAt
        }
    }

    /// 10:00 AM on the follow-up day, or nil when that moment has already passed.
    public static func reminderTime(for day: Date, now: Date, calendar: Calendar) -> Date? {
        let start = calendar.startOfDay(for: day)
        guard let due = calendar.date(bySettingHour: reminderHour, minute: 0, second: 0, of: start),
              due > now
        else { return nil }
        return due
    }

    /// "Follow up Mehta, Acme: wants 500 pieces".
    public static func reminderTitle(for entry: ExhibitionEntry) -> String {
        var title = "Follow up " + entry.heading
        if let company = entry.company, !company.isEmpty, entry.heading != company { title += ", " + company }
        let note = entry.note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !note.isEmpty { title += ": " + note }
        return title
    }

    /// The reminders "Remind me of all" would make: only entries with a day and no
    /// reminder yet, and only where 10:00 AM that day is still ahead.
    public static func pendingReminders(
        _ entries: [ExhibitionEntry], now: Date, calendar: Calendar
    ) -> [(entryID: UUID, title: String, due: Date)] {
        ordered(entries).compactMap { entry in
            guard entry.reminderID == nil, let day = entry.followUp,
                  let due = reminderTime(for: day, now: now, calendar: calendar)
            else { return nil }
            return (entryID: entry.id, title: reminderTitle(for: entry), due: due)
        }
    }

    /// How many entries have a day but cannot get a reminder: already set or in the past.
    public static func skippedCount(_ entries: [ExhibitionEntry], now: Date, calendar: Calendar) -> Int {
        let withDay = entries.filter { $0.followUp != nil && $0.reminderID == nil }.count
        return withDay - pendingReminders(entries, now: now, calendar: calendar).count
    }

    /// "5 people met" / "1 person met".
    public static func countWords(_ count: Int) -> String {
        count == 1 ? "1 person met" : "\(count) people met"
    }

    /// The end-of-day list as plain text for sharing.
    public static func shareText(_ exhibition: Exhibition, calendar: Calendar) -> String {
        var lines = [exhibition.name, countWords(exhibition.entries.count)]
        for (index, entry) in ordered(exhibition.entries).enumerated() {
            lines.append("")
            var head = "\(index + 1). \(entry.heading)"
            if let company = entry.company, !company.isEmpty, entry.heading != company { head += ", " + company }
            lines.append(head)
            let note = entry.note.trimmingCharacters(in: .whitespacesAndNewlines)
            if !note.isEmpty { lines.append("   " + note) }
            if let day = entry.followUp { lines.append("   Follow up: " + format("EEE d MMM", day, calendar)) }
            if let phone = entry.phone, !phone.isEmpty { lines.append("   Phone: " + phone) }
        }
        return lines.joined(separator: "\n")
    }

    private static func format(_ pattern: String, _ date: Date, _ calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }
}
