import Foundation

public struct PlannedAlert: Equatable, Sendable {
    public var id: String        // "<item uuid>-<attempt>"; "<item uuid>-n<k>" for a later occurrence
    public var itemID: UUID
    public var fireAt: Date
    public var text: String      // Phrases.alert(for:)
    public var attempt: Int      // 0 is the alert itself, 1...3 are repeats
    public var occurrence: Int   // 0 is the current occurrence; 1...7 are later ones of a repeating item

    public init(id: String, itemID: UUID, fireAt: Date, text: String, attempt: Int, occurrence: Int = 0) {
        self.id = id
        self.itemID = itemID
        self.fireAt = fireAt
        self.text = text
        self.attempt = attempt
        self.occurrence = occurrence
    }
}

/// The alerts to hand to iOS, and the items that lost their alert to the limit.
public struct AlertPlanResult: Equatable, Sendable {
    public var alerts: [PlannedAlert]
    /// Items whose next alert did not fit in the limit: they are saved without an alert.
    public var droppedItemIDs: Set<UUID>

    public init(alerts: [PlannedAlert], droppedItemIDs: Set<UUID>) {
        self.alerts = alerts
        self.droppedItemIDs = droppedItemIDs
    }
}

public enum AlertPlan: Sendable {
    public static let repeatMinutes = 5
    public static let repeats = 3
    /// A repeating item also gets the alert itself (attempt 0 only) of this many later
    /// occurrences, so reminders keep firing while Jarvis stays closed.
    public static let occurrencesAhead = 7

    /// Upper bound on how many occurrences are stepped over for a long-stale repeating item.
    private static let maxSteps = 1000

    public static func pending(
        for items: [Item],
        now: Date,
        calendar: Calendar,
        limit: Int = 64
    ) -> (alerts: [PlannedAlert], dropped: Int) {
        let result = plan(for: items, now: now, calendar: calendar, limit: limit)
        return (result.alerts, result.droppedItemIDs.count)
    }

    /// Every future alert, nearest first, cut to `limit`.
    public static func plan(
        for items: [Item],
        now: Date,
        calendar: Calendar,
        limit: Int = 64
    ) -> AlertPlanResult {
        var all: [PlannedAlert] = []
        // Items whose attempt 0 is still in the future, with the id of that alert.
        var futureFirstIDs: [UUID: String] = [:]

        for item in items {
            guard item.doneAt == nil, let alertAt = item.alertAt else { continue }
            guard let first = firstOccurrence(for: item, alertAt: alertAt, now: now, calendar: calendar) else {
                continue
            }
            let text = Phrases.alert(for: item)

            var planned: [PlannedAlert] = []
            for attempt in 0...repeats {
                let fireAt = first.alert.addingTimeInterval(Double(attempt * repeatMinutes) * 60)
                if fireAt <= now { continue }   // exactly now counts as past
                planned.append(PlannedAlert(
                    id: "\(item.id.uuidString)-\(attempt)",
                    itemID: item.id,
                    fireAt: fireAt,
                    text: text,
                    attempt: attempt
                ))
            }

            if let rule = item.repeatRule, occurrencesAhead > 0 {
                let lead = Double(item.leadMinutes) * 60
                var due = first.due
                for occurrence in 1...occurrencesAhead {
                    let next = rule.next(after: due, calendar: calendar)
                    if next <= due { break }   // rule could not advance
                    due = next
                    let fireAt = due.addingTimeInterval(-lead)
                    if fireAt <= now || fireAt <= first.alert { continue }
                    planned.append(PlannedAlert(
                        id: "\(item.id.uuidString)-n\(occurrence)",
                        itemID: item.id,
                        fireAt: fireAt,
                        text: text,
                        attempt: 0,
                        occurrence: occurrence
                    ))
                }
            }

            if planned.isEmpty { continue }
            if first.alert > now {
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
        // A repeat or a later occurrence is useless if the item's own attempt 0 was cut.
        // Repeats of an alert that already fired have no future attempt 0, so they stay.
        kept = kept.filter { alert in
            if alert.attempt == 0 && alert.occurrence == 0 { return true }
            guard let firstID = futureFirstIDs[alert.itemID] else { return true }
            return keptIDs.contains(firstID)
        }

        // An item with a future attempt 0 that is absent from `kept` lost it to the limit.
        let dropped = Set(futureFirstIDs.filter { !keptIDs.contains($0.value) }.map { $0.key })

        return AlertPlanResult(alerts: kept, droppedItemIDs: dropped)
    }

    /// The current occurrence's `due` and the time of its attempt 0, or nil when the item
    /// has nothing left to plan.
    private static func firstOccurrence(
        for item: Item,
        alertAt: Date,
        now: Date,
        calendar: Calendar
    ) -> (due: Date, alert: Date)? {
        guard let start = item.due else { return nil }
        let span = Double(repeats * repeatMinutes) * 60
        // Still has (or may have) a future attempt: use it as it is (a snooze included).
        if alertAt.addingTimeInterval(span) > now {
            return (start, alertAt)
        }
        // Everything already past: a one-off plans nothing.
        guard let rule = item.repeatRule else { return nil }

        var due = start
        let lead = Double(item.leadMinutes) * 60
        for _ in 0..<maxSteps {
            let next = rule.next(after: due, calendar: calendar)
            if next <= due { return nil }   // rule could not advance
            due = next
            let candidate = due.addingTimeInterval(-lead)
            if candidate.addingTimeInterval(span) > now {
                return (due, candidate)
            }
        }
        return nil
    }
}
