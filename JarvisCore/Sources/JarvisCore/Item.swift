import Foundation

public enum ItemKind: String, Codable, Sendable {
    case reminder, meeting, note
}

public struct Item: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var kind: ItemKind
    public var title: String
    public var due: Date?            // nil for notes
    public var leadMinutes: Int      // 0 for reminders, 10 by default for meetings
    public var repeatRule: RepeatRule?
    public var doneAt: Date?
    public var createdAt: Date
    /// A snoozed alert for the current occurrence. `due` is never moved by a snooze.
    /// Absent in files written before snoozing existed; decodes as nil.
    public var snoozedUntil: Date?

    /// When the current occurrence alerts: the snooze time if snoozed, otherwise
    /// `due` minus `leadMinutes`; nil when there is no `due`.
    public var alertAt: Date? {
        guard let due else { return nil }
        if let snoozedUntil { return snoozedUntil }
        return due.addingTimeInterval(-Double(leadMinutes) * 60)
    }

    public init(
        id: UUID = UUID(),
        kind: ItemKind,
        title: String,
        due: Date?,
        leadMinutes: Int = 0,
        repeatRule: RepeatRule? = nil,
        doneAt: Date? = nil,
        createdAt: Date,
        snoozedUntil: Date? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.due = due
        self.leadMinutes = leadMinutes
        self.repeatRule = repeatRule
        self.doneAt = doneAt
        self.createdAt = createdAt
        self.snoozedUntil = snoozedUntil
    }
}

/// One change to the saved items, remembered so "cancel that" can undo it.
public enum ItemChange: Equatable, Sendable {
    case saved(Item)              // a new item was added
    case updated(previous: Item)  // an item was changed; this is how it was before
    case removed(Item)            // an item was deleted
    case moved(previous: [Item])  // several items moved at once; how they were before

    /// `items` with this change undone.
    public func reverted(in items: [Item]) -> [Item] {
        switch self {
        case .saved(let item):
            return items.filter { $0.id != item.id }
        case .updated(let previous):
            var next = items
            if let index = next.firstIndex(where: { $0.id == previous.id }) {
                next[index] = previous
            } else {
                next.append(previous)
            }
            return next
        case .removed(let item):
            if items.contains(where: { $0.id == item.id }) { return items }
            return items + [item]
        case .moved(let previous):
            return items.map { item in previous.first { $0.id == item.id } ?? item }
        }
    }
}
