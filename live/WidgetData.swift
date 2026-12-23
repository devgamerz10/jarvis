// What the widgets know: the day worked out from the app's shared file, and one
// timeline with an entry at every moment the picture changes, so "next" moves on
// without the app.

import Foundation
import JarvisCore
import WidgetKit

/// Whether the app's file could be read.
enum FeedState {
  /// This copy of Jarvis was signed without a shared folder.
  case unshared
  /// The folder is there; the app has not written yet.
  case waiting
  case ready
}

/// The checklist for one moment.
struct WidgetDay {
  /// Open for today, most urgent first: by time (so overdue first), then those with no time.
  var open: [Item] = []
  /// Ticked today, latest first.
  var done: [Item] = []
  /// The next meeting or reminder still ahead, on any day.
  var next: Item?
  /// Everything with a time today, open or done, for the ruler of the day.
  var today: [Item] = []
  /// When the open ones are due, earliest first.
  var dues: [Date] = []

  init() {}

  init(items: [Item], now: Date, calendar: Calendar) {
    // A repeating item shows at its current occurrence, as in the app.
    let current = Recurrence.rollForward(items, now: now, calendar: calendar)
    let tasks = current.filter { $0.kind != .note }
    done = tasks
      .filter { item in
        guard let doneAt = item.doneAt else { return false }
        return calendar.isDate(doneAt, inSameDayAs: now)
      }
      .sorted { ($0.doneAt ?? now) > ($1.doneAt ?? now) }
    let stillOpen = tasks.filter { $0.doneAt == nil }
    let timed = stillOpen
      .filter { $0.due != nil }
      .sorted { ($0.due ?? now) < ($1.due ?? now) }
    let untimed = stillOpen
      .filter { $0.due == nil }
      .sorted { $0.createdAt < $1.createdAt }
    let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
    open = timed.filter { ($0.due ?? now) < tomorrow } + untimed
    next = timed.first { ($0.due ?? now) >= now }
    today = tasks.filter { item in
      guard let due = item.due else { return false }
      return calendar.isDate(due, inSameDayAs: now)
    }
    dues = timed.compactMap { $0.due }
  }

  func isOverdue(_ item: Item, now: Date) -> Bool {
    guard let due = item.due else { return false }
    return item.doneAt == nil && due < now
  }
}

/// Spent and received in one month.
struct WidgetMonth {
  var spentPaise = 0
  var receivedPaise = 0
  /// Spent on each day, from the first of the month to today.
  var daily: [Int] = []

  init() {}

  init(money: [WidgetSnapshot.Money], now: Date, calendar: Calendar) {
    daily = Array(repeating: 0, count: calendar.component(.day, from: now))
    for entry in money where calendar.isDate(entry.date, equalTo: now, toGranularity: .month) {
      if entry.isIncome {
        receivedPaise += entry.paise
      } else {
        spentPaise += entry.paise
        let index = calendar.component(.day, from: entry.date) - 1
        if daily.indices.contains(index) { daily[index] += entry.paise }
      }
    }
  }
}

struct JarvisEntry: TimelineEntry {
  let date: Date
  let state: FeedState
  let day: WidgetDay
  let month: WidgetMonth

  init(date: Date, snapshot: WidgetSnapshot?, calendar: Calendar = .current) {
    self.date = date
    if let snapshot {
      state = .ready
      day = WidgetDay(items: snapshot.items, now: date, calendar: calendar)
      month = WidgetMonth(money: snapshot.money, now: date, calendar: calendar)
    } else {
      state = WidgetShare.isAvailable ? .waiting : .unshared
      day = WidgetDay()
      month = WidgetMonth()
    }
  }

  /// A made-up day for the widget gallery and the first moment before data arrives.
  static func sample(at now: Date) -> JarvisEntry {
    let items = [
      Item(kind: .reminder, title: "Send the proposal", due: now.addingTimeInterval(25 * 60), createdAt: now),
      Item(kind: .meeting, title: "Meet the Rao family", due: now.addingTimeInterval(95 * 60), leadMinutes: 10, createdAt: now),
      Item(kind: .reminder, title: "Call the printer", due: now.addingTimeInterval(3 * 60 * 60), createdAt: now),
      Item(kind: .reminder, title: "Order samples", due: nil, createdAt: now),
      Item(kind: .reminder, title: "Pay the electricity bill", due: now.addingTimeInterval(-3 * 60 * 60),
           doneAt: now.addingTimeInterval(-60 * 60), createdAt: now),
    ]
    let spent = [240_000, 610_000, 160_000, 880_000, 400_000, 320_000, 1_040_000, 480_000, 200_000, 490_000]
    let oneDay: TimeInterval = 24 * 60 * 60
    var money: [WidgetSnapshot.Money] = []
    for (index, paise) in spent.enumerated() {
      let date = now.addingTimeInterval(-Double(index) * oneDay)
      money.append(WidgetSnapshot.Money(paise: paise, isIncome: false, date: date))
    }
    money.append(WidgetSnapshot.Money(paise: 12_500_000, isIncome: true, date: now))
    return JarvisEntry(date: now, snapshot: WidgetSnapshot(items: items, money: money))
  }
}

/// One provider for every widget: they all draw from the same file.
struct JarvisProvider: TimelineProvider {
  /// How far ahead entries are made; the timeline is asked for again after the last one.
  private static let ahead: TimeInterval = 36 * 60 * 60
  private static let mostEntries = 20
  /// Widgets that count down are asked again this often, so the minutes stay right.
  private static let refresh: TimeInterval = 2 * 60 * 60

  /// iOS draws every entry before it shows the first. Right after a change only the next
  /// half hour is made, so the change shows quickly; the rest follows with the next refresh.
  private static let justChanged: TimeInterval = 20
  private static let quickAhead: TimeInterval = 30 * 60

  /// The widget says how long is left.
  var ticking = true

  func placeholder(in context: Context) -> JarvisEntry {
    JarvisEntry.sample(at: Date())
  }

  func getSnapshot(in context: Context, completion: @escaping (JarvisEntry) -> Void) {
    let now = Date()
    let snapshot = WidgetShare.read()
    if snapshot == nil && context.isPreview {
      completion(JarvisEntry.sample(at: now))
    } else {
      completion(JarvisEntry(date: now, snapshot: snapshot))
    }
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<JarvisEntry>) -> Void) {
    let now = Date()
    let calendar = Calendar.current
    let snapshot = WidgetShare.read()
    let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
      ?? now.addingTimeInterval(24 * 60 * 60)

    var moments: [Date] = []
    if let snapshot {
      let limit = now.addingTimeInterval(JarvisProvider.ahead)
      let grace = Double(Recurrence.graceMinutes + 1) * 60
      for item in snapshot.items where item.doneAt == nil {
        guard let due = item.due else { continue }
        // Just after it is due the item is overdue and the next one moves up.
        moments.append(due.addingTimeInterval(1))
        // A repeating item moves to its next occurrence once the grace has passed.
        if item.repeatRule != nil { moments.append(due.addingTimeInterval(grace)) }
      }
      moments = moments.filter { $0 > now && $0 < limit }.sorted()
      moments = Array(moments.prefix(JarvisProvider.mostEntries))
    }
    if midnight > now { moments.append(midnight) }
    if ticking, let snapshot {
      let day = WidgetDay(items: snapshot.items, now: now, calendar: calendar)
      moments += Countdown.moments(dues: day.dues, now: now)
    }

    var dates = [now]
    for moment in moments.sorted() where moment > (dates.last ?? now) {
      dates.append(moment)
    }
    var refresh = JarvisProvider.refresh
    if ticking, let changedAt = snapshot?.changedAt, abs(now.timeIntervalSince(changedAt)) < JarvisProvider.justChanged {
      dates = dates.filter { $0 <= now.addingTimeInterval(JarvisProvider.quickAhead) }
      refresh = JarvisProvider.quickAhead
    }
    let entries = dates.map { JarvisEntry(date: $0, snapshot: snapshot, calendar: calendar) }
    let policy: TimelineReloadPolicy = ticking
      ? .after(now.addingTimeInterval(refresh)) : .atEnd
    completion(Timeline(entries: entries, policy: policy))
  }
}
