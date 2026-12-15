import Foundation

public struct PlannedAlert: Equatable, Sendable {
    public var id: String        // "<item uuid>-<attempt>"
    public var itemID: UUID
    public var fireAt: Date
    public var text: String      // Phrases.alert(for:)
    public var attempt: Int      // 0 is the alert itself, 1...3 are repeats

    public init(id: String, itemID: UUID, fireAt: Date, text: String, attempt: Int) {
        self.id = id
        self.itemID = itemID
        self.fireAt = fireAt
        self.text = text
        self.attempt = attempt
    }
}

public enum AlertPlan: Sendable {
    public static let repeatMinutes = 5
    public static let repeats = 3

    /// Upper bound on how many occurrences are stepped over for a long-stale repeating item.
    private static let maxSteps = 1000

    public static func pending(
        for items: [Item],
        now: Date,
        calendar: Calendar,
        limit: Int = 64
    ) -> (alerts: [PlannedAlert], dropped: Int) {
        var all: [PlannedAlert] = []
        // Items whose attempt 0 is still in the future, with the id of that alert.
        var futureFirstIDs: [UUID: String] = [:]

        for item in items {
            guard item.doneAt == nil, let alertAt = item.alertAt else { continue }
            guard let first = firstAlertTime(for: item, alertAt: alertAt, now: now, calendar: calendar) else { continue }

            var planned: [PlannedAlert] = []
            for attempt in 0...repeats {
                let fireAt = first.addingTimeInterval(Double(attempt * repeatMinutes) * 60)
                if fireAt <= now { continue }   // exactly now counts as past
                planned.append(PlannedAlert(
                    id: "\(item.id.uuidString)-\(attempt)",
                    itemID: item.id,
                    fireAt: fireAt,
                    text: Phrases.alert(for: item),
                    attempt: attempt
                ))
            }
            if planned.isEmpty { continue }
            if first > now {
                futureFirstIDs[item.id] = "\(item.id.uuidString)-0"
            }
            all.append(contentsOf: planned)
        }

        all.sort { a, b in
            if a.fireAt != b.fireAt { return a.fireAt < b.fireAt }
            if a.attempt != b.attempt { return a.attempt < b.attempt }
            return a.id < b.id
        }

        let keepCount = max(0, limit)
        var kept = Array(all.prefix(keepCount))

        let keptIDs = Set(kept.map { $0.id })
        // A repeat is useless if its own attempt 0 was cut. Repeats of an alert that
        // already fired have no future attempt 0, so they stay.
        kept = kept.filter { alert in
            if alert.attempt == 0 { return true }
            guard let firstID = futureFirstIDs[alert.itemID] else { return true }
            return keptIDs.contains(firstID)
        }

        // An item with a future attempt 0 that is absent from `kept` lost it to the limit.
        let keptFirstIDs = Set(kept.filter { $0.attempt == 0 }.map { $0.itemID })
        let dropped = futureFirstIDs.keys.filter { !keptFirstIDs.contains($0) }.count

        return (kept, dropped)
    }

    /// The time of attempt 0, or nil when the item has nothing left to plan.
    private static func firstAlertTime(for item: Item, alertAt: Date, now: Date, calendar: Calendar) -> Date? {
        let span = Double(repeats * repeatMinutes) * 60
        // Still has (or may have) a future attempt: use it as it is.
        if alertAt.addingTimeInterval(span) > now {
            return alertAt
        }
        // Everything already past: a one-off plans nothing.
        guard let rule = item.repeatRule, var due = item.due else { return nil }

        let lead = Double(item.leadMinutes) * 60
        for _ in 0..<maxSteps {
            let next = rule.next(after: due, calendar: calendar)
            if next <= due { return nil }   // rule could not advance
            due = next
            let candidate = due.addingTimeInterval(-lead)
            if candidate.addingTimeInterval(span) > now {
                return candidate
            }
        }
        return nil
    }
}
