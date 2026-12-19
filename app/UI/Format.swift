// Dates and times as the screens show them: a 12-hour clock ("1:15 PM") and
// plain day words ("today", "yesterday", "Fri 18 Dec").

import Foundation
import JarvisCore

// Not tied to the main actor: DateFormatter is safe to read from any thread once set up.
enum Format {
  private static let clock: DateFormatter = make("h:mm a")
  private static let shortDay: DateFormatter = make("EEE d MMM")
  private static let longDay: DateFormatter = make("EEEE d MMMM")

  private static func make(_ pattern: String) -> DateFormatter {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = pattern
    // Follows the phone when it changes time zone, without a restart.
    formatter.timeZone = .autoupdatingCurrent
    return formatter
  }

  /// "1:15 PM", whatever the iPhone's own clock setting is.
  static func time(_ date: Date) -> String {
    clock.string(from: date)
  }

  /// "Tuesday 15 December"
  static func longDate(_ date: Date) -> String {
    longDay.string(from: date)
  }

  /// "today", "tomorrow", "yesterday", otherwise "Fri 18 Dec".
  static func day(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
    let start = calendar.startOfDay(for: now)
    let target = calendar.startOfDay(for: date)
    let days = calendar.dateComponents([.day], from: start, to: target).day ?? 0
    switch days {
    case 0: return "today"
    case 1: return "tomorrow"
    case -1: return "yesterday"
    default: return shortDay.string(from: date)
    }
  }

  /// "Today 1:15 PM"
  static func dayTime(_ date: Date, now: Date) -> String {
    capitalized(day(date, now: now)) + " " + time(date)
  }

  /// "in 40 minutes", "at 4:00 PM", "tomorrow at 9:00 AM", "Fri 18 Dec at 9:00 AM".
  static func relative(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
    let minutes = Int((date.timeIntervalSince(now) / 60).rounded(.up))
    if minutes <= 0 { return "now" }
    if minutes < 60 {
      return minutes == 1 ? "in 1 minute" : "in \(minutes) minutes"
    }
    if calendar.isDate(date, inSameDayAs: now) {
      return "at " + time(date)
    }
    return day(date, now: now, calendar: calendar) + " at " + time(date)
  }

  static func capitalized(_ text: String) -> String {
    guard let first = text.first else { return text }
    return String(first).uppercased() + text.dropFirst()
  }

  /// "3 meetings", "1 reminder"
  static func count(_ n: Int, _ noun: String) -> String {
    "\(n) \(noun)\(n == 1 ? "" : "s")"
  }

  /// "Meeting, alert at 10:50" / "Reminder, every weekday" / "Meeting, Fri 18 Dec, alert at 08:50".
  static func detail(of item: Item, now: Date) -> String {
    var parts: [String] = []
    switch item.kind {
    case .meeting: parts.append("Meeting")
    case .reminder: parts.append("Reminder")
    case .note: parts.append("Note")
    }
    if let due = item.due, !Calendar.current.isDate(due, inSameDayAs: now) {
      parts.append(day(due, now: now))
    }
    if let rule = item.repeatRule {
      parts.append(repeatWords(rule))
    }
    if item.kind == .meeting, item.leadMinutes > 0, let alertAt = item.alertAt {
      parts.append("alert at " + time(alertAt))
    }
    return parts.joined(separator: ", ")
  }

  static func repeatWords(_ rule: RepeatRule) -> String {
    switch rule {
    case .daily:
      return "every day"
    case .weekdays:
      return "every weekday"
    case .weekly(let weekday):
      let names = Calendar.current.weekdaySymbols
      let name = names.indices.contains(weekday - 1) ? names[weekday - 1] : "week"
      return "every \(name)"
    case .monthly(let day):
      return "every month on day \(day)"
    }
  }
}
