// Today: the mascot beside the date, the next item as the headline, the day as
// a track, the next three items and the "Needs you" card for overdue items.
// Rows swipe to mark done, snooze or delete, and tap to edit.

import JarvisCore
import SwiftUI

struct TodayScreen: View {
  @ObservedObject var store: ItemStore
  @ObservedObject var listener: Listener
  let speaker: Speaker

  @State private var editing: Item?

  var body: some View {
    TimelineView(.everyMinute) { context in
      content(DaySummary(items: store.items, now: context.date))
    }
    .background(Backdrop(layout: .today))
    .sheet(item: $editing) { item in
      ItemEditor(
        item: item,
        onSave: { store.update($0) },
        onDelete: { store.remove(item.id) })
    }
  }

  private func content(_ summary: DaySummary) -> some View {
    List {
      TodayHeader(now: summary.now, mood: mood(summary), isBluetooth: listener.isBluetooth)
        .padding(.top, Theme.Space.x12)
        .bareRow(below: Theme.Space.x14)
      Headline(next: summary.next, now: summary.now)
        .bareRow(below: Theme.Space.x14)
      DayCard(summary: summary, onBrief: { brief(summary.now) })
        .bareRow(below: Theme.Space.x14)
      upcoming(summary)
      needsYou(summary)
    }
    .bareList()
  }

  // MARK: Sections

  @ViewBuilder
  private func upcoming(_ summary: DaySummary) -> some View {
    if summary.upcoming.isEmpty {
      Text("Nothing coming up. Press the talk button and say something like \u{201C}remind me to send the proposal at 4 pm\u{201D}.")
        .textRole(.body)
        .foregroundStyle(Theme.soft)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Theme.Space.x16)
        .padding(.horizontal, Theme.Space.x18)
        .glassPanel()
        .bareRow(below: Theme.Space.x14)
    } else {
      ForEach(Array(summary.upcoming.enumerated()), id: \.element.id) { index, item in
        Button { editing = item } label: {
          ItemRow(item: item, now: summary.now)
        }
        .buttonStyle(PressStyle())
        .cardRow(CardPart.of(index: index, count: summary.upcoming.count))
        .swipeActions(edge: .leading, allowsFullSwipe: true) { doneAndSnooze(item) }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) { delete(item) }
        .accessibilityHint("Opens the editor. Swipe for done, snooze or delete.")
      }
    }
  }

  @ViewBuilder
  private func needsYou(_ summary: DaySummary) -> some View {
    if !summary.overdue.isEmpty {
      let count = summary.overdue.count + 1
      Text("Needs you, \(summary.overdue.count) overdue")
        .textRole(.status)
        .foregroundStyle(Theme.soft)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, Theme.Space.x12)
        .padding(.bottom, Theme.Space.x8)
        .padding(.horizontal, Theme.Space.x18)
        .accessibilityAddTraits(.isHeader)
        .cardRow(.first)
      ForEach(Array(summary.overdue.enumerated()), id: \.element.id) { index, item in
        Button { editing = item } label: {
          OverdueRow(item: item, now: summary.now)
        }
        .buttonStyle(PressStyle())
        .cardRow(CardPart.of(index: index + 1, count: count))
        .swipeActions(edge: .leading, allowsFullSwipe: true) { doneAndSnooze(item) }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) { delete(item) }
        .accessibilityHint("Opens the editor. Swipe for done, snooze or delete.")
      }
    }
  }

  // MARK: Swipe actions

  @ViewBuilder
  private func doneAndSnooze(_ item: Item) -> some View {
    Button { store.markDone(item.id) } label: {
      Label("Done", systemImage: "checkmark")
    }
    .tint(Theme.good)
    Button { store.snooze(item.id, minutes: 10) } label: {
      Label("Snooze 10 min", systemImage: "zzz")
    }
    .tint(Theme.Blue.mid)
  }

  private func delete(_ item: Item) -> some View {
    Button(role: .destructive) { store.remove(item.id) } label: {
      Label("Delete", systemImage: "trash")
    }
  }

  // MARK: Helpers

  private func mood(_ summary: DaySummary) -> MascotMood {
    if !summary.overdue.isEmpty { return .oops }
    if !listener.isBluetooth { return .sleep }
    return .calm
  }

  private func brief(_ now: Date) {
    let text = Phrases.morningBrief(store.items, now: now, calendar: .current)
    let speaker = self.speaker
    Task { await speaker.say(text) }
  }
}

/// The mascot beside the date, and whether the glasses are connected.
private struct TodayHeader: View {
  let now: Date
  let mood: MascotMood
  let isBluetooth: Bool

  var body: some View {
    HStack(spacing: Theme.Space.x10) {
      MascotView(mood: mood)
      Text(Format.longDate(now))
        .textRole(.label)
        .foregroundStyle(Theme.soft)
      Spacer(minLength: Theme.Space.x8)
      GlassChip(text: isBluetooth ? "Glasses connected" : "Glasses not connected")
    }
  }
}

/// "Rao family review in 40 minutes." with the time in the accent colour.
private struct Headline: View {
  let next: Item?
  let now: Date

  var body: some View {
    Group {
      if let next, let due = next.due {
        let title = Text(verbatim: Format.capitalized(next.title) + " ")
        let when = Text(verbatim: Format.relative(due, now: now)).foregroundStyle(Theme.accent)
        Text("\(title)\(when).")
      } else {
        Text("Nothing planned yet.")
      }
    }
    .textRole(.display)
    .foregroundStyle(Theme.text)
    .frame(maxWidth: .infinity, alignment: .leading)
    .fixedSize(horizontal: false, vertical: true)
    .accessibilityAddTraits(.isHeader)
  }
}
