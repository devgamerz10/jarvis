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

    /// `due` minus `leadMinutes`; nil when there is no `due`.
    public var alertAt: Date? {
        guard let due else { return nil }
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
        createdAt: Date
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.due = due
        self.leadMinutes = leadMinutes
        self.repeatRule = repeatRule
        self.doneAt = doneAt
        self.createdAt = createdAt
    }
}
