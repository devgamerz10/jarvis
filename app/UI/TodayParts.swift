// Pieces of the Today screen: the day track card and the item rows.

import JarvisCore
import SwiftUI

/// What Today shows, worked out once per minute from the saved items.
struct DaySummary {
  let now: Date
  let today: [Item]       // undone meetings and reminders due today, by time
  let upcoming: [Item]    // everything still to come today, or the next three when today has fewer
  let overdue: [Item]     // undone and past due, oldest first
  let next: Item?
  let doneToday: [Item]   // meetings and reminders marked done today, latest first

  init(items: [Item], now: Date, calendar: Calendar = .current) {
    self.now = now
    // A repeating item shows at its current occurrence, never as overdue forever.
    let current = Recurrence.rollForward(items, now: now, calendar: calendar)
    doneToday = current
      .filter { item in
        guard item.kind != .note, let doneAt = item.doneAt else { return false }
        return calendar.isDate(doneAt, inSameDayAs: now)
      }
      .sorted { ($0.doneAt ?? now) > ($1.doneAt ?? now) }
    let open = current
      .filter { $0.kind != .note && $0.doneAt == nil && $0.due != nil }
      .sorted { ($0.due ?? now) < ($1.due ?? now) }
    today = open.filter { calendar.isDate($0.due ?? now, inSameDayAs: now) }
    let future = open.filter { ($0.due ?? now) >= now }
    let restOfToday = future.filter { calendar.isDate($0.due ?? now, inSameDayAs: now) }
    upcoming = restOfToday.count >= 3 ? restOfToday : Array(future.prefix(3))
    overdue = open.filter { ($0.due ?? now) < now }
    next = future.first
  }

  /// "3 meetings, 5 reminders, 2 overdue"
  var counts: String {
    let meetings = today.filter { $0.kind == .meeting }.count
    let reminders = today.filter { $0.kind == .reminder }.count
    var parts = [Format.count(meetings, "meeting"), Format.count(reminders, "reminder")]
    if !overdue.isEmpty { parts.append("\(overdue.count) overdue") }
    return parts.joined(separator: ", ")
  }
}

/// "Your day": the counts, the morning brief button and the 08:00 to 22:00 track.
struct DayCard: View {
  let summary: DaySummary
  let onBrief: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: Theme.Space.x12) {
      HStack(alignment: .center, spacing: Theme.Space.x12) {
        VStack(alignment: .leading, spacing: Theme.Space.x4) {
          Text("Your day")
            .textRole(.meta)
            .foregroundStyle(Theme.soft)
          Text(summary.counts)
            .textRole(.meta)
            .foregroundStyle(Theme.soft)
        }
        Spacer(minLength: 0)
        Button(action: onBrief) {
          Image(systemName: "speaker.wave.2.fill")
            .font(.system(size: Theme.Size.controlIcon, weight: .medium))
            .foregroundStyle(Theme.text)
            .frame(width: Theme.Size.touch, height: Theme.Size.touch)
            .background(Circle().fill(Theme.Glass.flat))
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("Hear the morning brief")
      }
      DayTrack(summary: summary)
      HStack {
        Text("8 AM")
        Spacer(minLength: Theme.Space.x8)
        Text("\(Format.time(summary.now)) now")
        Spacer(minLength: Theme.Space.x8)
        Text("10 PM")
      }
      .textRole(.meta)
      .foregroundStyle(Theme.muted)
      .accessibilityHidden(true)
    }
    .padding(.vertical, Theme.Space.x16)
    .padding(.horizontal, Theme.Space.x18)
    .glassPanel()
  }
}

/// The day from 08:00 to 22:00: filled up to now, a dot per item.
struct DayTrack: View {
  let summary: DaySummary

  private static let startHour = 8.0
  private static let endHour = 22.0

  private func fraction(_ date: Date) -> CGFloat {
    let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
    let hours = Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60
    let f = (hours - Self.startHour) / (Self.endHour - Self.startHour)
    return CGFloat(min(max(f, 0), 1))
  }

  var body: some View {
    GeometryReader { geo in
      let width = geo.size.width
      let nowX = width * fraction(summary.now)
      ZStack(alignment: .leading) {
        Capsule().fill(Theme.Glass.track)
          .frame(height: Theme.Size.trackBar)
        Capsule().fill(Theme.accent)
          .frame(width: nowX, height: Theme.Size.trackBar)
        Circle().fill(Theme.accent)
          .frame(width: Theme.Size.nowDot, height: Theme.Size.nowDot)
          .offset(x: nowX - Theme.Size.nowDot / 2)
        ForEach(summary.today) { item in
          dot(for: item)
            .offset(x: width * fraction(item.due ?? summary.now) - dotSize(item) / 2)
        }
      }
      .frame(width: width, height: geo.size.height)
    }
    .frame(height: Theme.Size.track)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Day from 8 am to 10 pm with \(Format.count(summary.today.count, "item"))")
  }

  private func dotSize(_ item: Item) -> CGFloat {
    if (item.due ?? summary.now) < summary.now { return Theme.Size.pastDot }
    if item.id == summary.next?.id { return Theme.Size.nextDot }
    return Theme.Size.itemDot
  }

  private func dot(for item: Item) -> some View {
    let past = (item.due ?? summary.now) < summary.now
    let color: Color = past ? Theme.Blue.trackPast : (item.id == summary.next?.id ? Theme.text : Theme.soft)
    let size = dotSize(item)
    return Circle().fill(color).frame(width: size, height: size)
  }
}

/// The heading of a list card: what it holds on the left, how many on the right.
struct CardHeader: View {
  let title: String
  let detail: String

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: Theme.Space.x8) {
      Text(title)
        .textRole(.cardTitle)
        .foregroundStyle(Theme.text)
      Spacer(minLength: 0)
      Text(detail)
        .textRole(.status)
        .foregroundStyle(Theme.muted)
        .contentTransition(.numericText())
    }
    .padding(.top, Theme.Space.x16)
    .padding(.bottom, Theme.Space.x4)
    .padding(.horizontal, Theme.Space.x18)
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isHeader)
  }
}

/// A row of the next items: title and one line of detail, the time at the right edge.
struct ItemRow: View {
  let item: Item
  let now: Date
  var struck = false

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: Theme.Space.x12) {
      VStack(alignment: .leading, spacing: Theme.Space.x4) {
        Text(Format.capitalized(item.title))
          .textRole(.rowTitle)
          .strikethrough(struck, color: Theme.muted)
          .foregroundStyle(struck ? Theme.soft : Theme.text)
          .lineLimit(2)
        Text(Format.detail(of: item, now: now))
          .textRole(.meta)
          .foregroundStyle(Theme.muted)
      }
      Spacer(minLength: 0)
      Text(item.due.map { Format.time($0) } ?? "")
        .textRole(.time)
        .foregroundStyle(struck ? Theme.muted : Theme.soft)
        .fixedSize()
    }
    .padding(.vertical, Theme.Space.x12)
    .padding(.leading, TodoLayout.gap)
    .padding(.trailing, Theme.Space.x18)
    .contentShape(Rectangle())
  }
}

/// A done item: a tick, the title struck through, and when it was done.
struct DoneRow: View {
  let item: Item
  let now: Date
  /// Less on Today, where the box stands before it.
  var leading: CGFloat = Theme.Space.x18

  var body: some View {
    HStack(alignment: .center, spacing: Theme.Space.x12) {
      VStack(alignment: .leading, spacing: Theme.Space.x4) {
        Text(Format.capitalized(item.title))
          .textRole(.rowTitle)
          .strikethrough(true, color: Theme.muted)
          .foregroundStyle(Theme.soft)
          .lineLimit(2)
        Text("Done " + Format.day(item.doneAt ?? now, now: now) + " " + Format.time(item.doneAt ?? now))
          .textRole(.meta)
          .foregroundStyle(Theme.muted)
      }
      Spacer(minLength: 0)
    }
    .padding(.vertical, Theme.Space.x12)
    .padding(.leading, leading)
    .padding(.trailing, Theme.Space.x18)
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
    .accessibilityLabel("Done: \(item.title)")
  }
}

/// A row of the "Needs you" card: title, when it was due, and the word Overdue.
struct OverdueRow: View {
  let item: Item
  let now: Date
  var struck = false

  var body: some View {
    HStack(alignment: .center, spacing: Theme.Space.x12) {
      VStack(alignment: .leading, spacing: Theme.Space.x4) {
        Text(Format.capitalized(item.title))
          .textRole(.rowTitle)
          .strikethrough(struck, color: Theme.muted)
          .foregroundStyle(struck ? Theme.soft : Theme.text)
          .lineLimit(2)
        Text("Due " + Format.day(item.due ?? now, now: now) + " " + Format.time(item.due ?? now))
          .textRole(.meta)
          .foregroundStyle(Theme.muted)
      }
      Spacer(minLength: 0)
      Text("Overdue")
        .textRole(.status)
        .foregroundStyle(Theme.warning)
        .fixedSize()
    }
    .padding(.vertical, Theme.Space.x12)
    .padding(.leading, TodoLayout.gap)
    .padding(.trailing, Theme.Space.x18)
    .contentShape(Rectangle())
  }
}
