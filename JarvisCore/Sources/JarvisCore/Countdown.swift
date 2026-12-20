import Foundation

/// How long is left until something is due, in the few words a widget has room for.
public enum Countdown {
    private static let minute: TimeInterval = 60
    private static let hour: TimeInterval = 60 * 60

    /// "in 25 min", "in 1 h 20 min", "in 5 h", "Tomorrow". Late: "10 min late",
    /// "2 h late", "Yesterday", "3 days late". Nil when it is further ahead than tomorrow.
    public static func words(to due: Date, now: Date, calendar: Calendar) -> String? {
        let gap = due.timeIntervalSince(now)
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: due)).day ?? 0
        if gap < 0 {
            if days == -1 && -gap >= 3 * hour { return "Yesterday" }
            if days < -1 { return "\(-days) days late" }
            let minutes = Int(-gap / minute)
            if minutes < 1 { return "now" }
            return minutes < 60 ? "\(minutes) min late" : "\(minutes / 60) h late"
        }
        // A minute that has begun still counts: 24 min 10 s is "in 25 min".
        let minutes = Int((gap / minute).rounded(.up))
        if minutes < 1 { return "now" }
        if minutes < 60 { return "in \(minutes) min" }
        if minutes < 180 {
            let rest = minutes % 60
            return rest == 0 ? "in \(minutes / 60) h" : "in \(minutes / 60) h \(rest) min"
        }
        if days == 0 { return "in \(minutes / 60) h" }
        return days == 1 ? "Tomorrow" : nil
    }

    /// How many of a ruler's ticks are lit: all with an hour or more left, none once due.
    public static func ticks(of total: Int, to due: Date, now: Date) -> Int {
        let share = due.timeIntervalSince(now) / hour
        return min(total, max(0, Int((share * Double(total)).rounded(.up))))
    }

    /// The moments to draw a widget again so the words stay right: every five minutes for
    /// two hours, every half hour up to eight, and each of the last ten minutes before the
    /// next two things due.
    public static func moments(dues: [Date], now: Date) -> [Date] {
        var moments: Set<Date> = []
        func add(every step: TimeInterval, until end: TimeInterval) {
            var next = (now.timeIntervalSinceReferenceDate / step).rounded(.down) * step + step
            while next <= now.timeIntervalSinceReferenceDate + end {
                moments.insert(Date(timeIntervalSinceReferenceDate: next))
                next += step
            }
        }
        add(every: 5 * minute, until: 2 * hour)
        add(every: 30 * minute, until: 8 * hour)
        let soon = dues.filter { $0 > now && $0 < now.addingTimeInterval(8 * hour) }.sorted()
        for due in soon.prefix(2) {
            for left in 1...10 {
                let moment = due.addingTimeInterval(-Double(left) * minute)
                if moment > now { moments.insert(moment) }
            }
        }
        return moments.sorted()
    }
}

/// The stretch of the day a ruler shows: 8 AM to 8 PM, longer when something falls outside.
public struct DaySpan: Equatable, Sendable {
    public struct Mark: Equatable, Sendable {
        public let hour: Int
        public let label: String
    }

    public let from: Int
    public let to: Int

    /// `hours` are times of day as hours, 13.5 for half past one.
    public init(hours: [Double]) {
        let first = hours.min() ?? 8
        let last = hours.max() ?? 20
        from = first >= 8 ? 8 : (first >= 4 ? 4 : 0)
        to = last <= 20 ? 20 : 24
    }

    /// Where a time falls, 0 at the start and 1 at the end.
    public func place(_ hour: Double) -> Double {
        min(1, max(0, (hour - Double(from)) / Double(to - from)))
    }

    /// "8 AM", "12", "4", "8 PM": the ends say which half of the day they are in.
    public var marks: [Mark] {
        stride(from: from, through: to, by: 4).map { hour in
            let clock = hour % 12 == 0 ? 12 : hour % 12
            let half = hour % 24 < 12 ? " AM" : " PM"
            return Mark(hour: hour, label: "\(clock)" + (hour == from || hour == to ? half : ""))
        }
    }
}
