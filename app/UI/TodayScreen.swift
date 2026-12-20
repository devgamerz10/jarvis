// Today: the mascot beside the date, the next item as the headline, the day as
// a track, the next three items, the "Needs you" card for overdue items, the
// items done today as ticked rows, and the way to History.
// The rows are a to-do list: tap the round box to tick a task, tap the tick to
// undo it. Rows also swipe to mark done, snooze or delete, and tap to edit.

import JarvisCore
import SwiftUI

struct TodayScreen: View {
  @ObservedObject var store: ItemStore
  @ObservedObject var listener: Listener
  let speaker: Speaker
  let conversation: Conversation
  @ObservedObject var clients: ClientStore
  @ObservedObject var recaps: RecapStore

  @State private var briefed: Client?
  @State private var editing: Item?
  @State private var showHistory = false
  @State private var pendingDelete: Item?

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
    // An alert in the middle of the screen: a full swipe must not delete at once.
    .alert("Delete this item?", isPresented: deleteAsked, presenting: pendingDelete) { item in
      Button("Delete", role: .destructive) { store.remove(item.id) }
      Button("Cancel", role: .cancel) {}
    } message: { item in
      Text("\u{201C}\(Format.capitalized(item.title))\u{201D} cannot be brought back.")
    }
  }

  private func content(_ summary: DaySummary) -> some View {
    List {
      TodayHeader(now: summary.now, mood: mood(summary), isBluetooth: listener.isBluetooth)
        .padding(.top, Theme.Space.x12)
        .bareRow(below: Theme.Space.x14)
      if let prep = Prep.current(
        store.items, clients: clients.clients, notes: clients.notes, recaps: recaps.recaps,
        now: summary.now, calendar: .current)
      {
        PrepCard(
          prep: prep, now: summary.now,
          onHear: { conversation.speakBrief(prep.spoken) },
          onOpenClient: { briefed = prep.client }
        )
        .bareRow(below: Theme.Space.x14)
      }
      Headline(next: summary.next, now: summary.now)
        .bareRow(below: Theme.Space.x14)
      DayCard(summary: summary, onBrief: { brief(summary.now) })
        .bareRow(below: Theme.Space.x14)
      // The closest deadline is always on top, and a missed one is closest of all.
      needsYou(summary)
      upcoming(summary)
      doneToday(summary)
      historyButton
    }
    .bareList()
    .sheet(isPresented: $showHistory) {
      HistoryScreen(store: store)
    }
    .sheet(item: $briefed) { client in
      NavigationStack {
        ClientBriefScreen(store: clients, clientID: client.id, speak: { conversation.speakBrief($0) })
      }
    }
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
      let count = summary.upcoming.count + 1
      Text("To do, \(summary.upcoming.count)")
        .textRole(.status)
        .foregroundStyle(Theme.soft)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, Theme.Space.x12)
        .padding(.bottom, Theme.Space.x8)
        .padding(.horizontal, Theme.Space.x18)
        .accessibilityAddTraits(.isHeader)
        .cardRow(.first)
      ForEach(Array(summary.upcoming.enumerated()), id: \.element.id) { index, item in
        TodoRow(title: item.title, onCheck: { store.markDone(item.id) }, onOpen: { editing = item }) { struck in
          ItemRow(item: item, now: summary.now, struck: struck)
        }
        .cardRow(CardPart.of(index: index + 1, count: count))
        .swipeActions(edge: .leading, allowsFullSwipe: true) { doneAndSnooze(item) }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) { delete(item) }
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
        TodoRow(title: item.title, onCheck: { store.markDone(item.id) }, onOpen: { editing = item }) { struck in
          OverdueRow(item: item, now: summary.now, struck: struck)
        }
        .cardRow(CardPart.of(index: index + 1, count: count))
        .swipeActions(edge: .leading, allowsFullSwipe: true) { doneAndSnooze(item) }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) { delete(item) }
        .accessibilityHint("Opens the editor. Swipe for done, snooze or delete.")
      }
    }
  }

  /// Items done today stay on Today for the rest of the day as ticked rows.
  @ViewBuilder
  private func doneToday(_ summary: DaySummary) -> some View {
    if !summary.doneToday.isEmpty {
      let count = summary.doneToday.count + 1
      Text("Done today, \(summary.doneToday.count)")
        .textRole(.status)
        .foregroundStyle(Theme.soft)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, Theme.Space.x12)
        .padding(.bottom, Theme.Space.x8)
        .padding(.horizontal, Theme.Space.x18)
        .accessibilityAddTraits(.isHeader)
        .cardRow(.first)
      ForEach(Array(summary.doneToday.enumerated()), id: \.element.id) { index, item in
        HStack(spacing: 0) {
          Button {
            TickCue.undone()
            var open = item
            open.doneAt = nil
            withAnimation(Theme.Motion.present) { store.update(open) }
          } label: {
            CheckCircle(checked: true)
          }
          .buttonStyle(PressStyle())
          .padding(.leading, Theme.Space.x6)
          .accessibilityLabel("Mark not done: \(item.title)")
          Button { editing = item } label: {
            DoneRow(item: item, now: summary.now)
          }
          .buttonStyle(PressStyle())
        }
        .cardRow(CardPart.of(index: index + 1, count: count))
        .swipeActions(edge: .trailing, allowsFullSwipe: false) { delete(item) }
        .accessibilityHint("Opens the editor. Swipe to delete.")
      }
    }
  }

  private var historyButton: some View {
    Button { showHistory = true } label: {
      HStack(spacing: Theme.Space.x10) {
        Image(systemName: "clock.arrow.circlepath")
          .font(.system(size: Theme.Size.controlIcon, weight: .medium))
          .foregroundStyle(Theme.soft)
          .accessibilityHidden(true)
        Text("History, done in the last 7 days")
          .textRole(.button)
          .foregroundStyle(Theme.text)
        Spacer(minLength: 0)
        Image(systemName: "chevron.right")
          .font(.system(size: Theme.Size.controlIcon, weight: .medium))
          .foregroundStyle(Theme.muted)
          .accessibilityHidden(true)
      }
      .padding(.horizontal, Theme.Space.x18)
      .frame(minHeight: Theme.Size.control)
      .glassPanel()
      .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
    }
    .buttonStyle(PressStyle())
    .bareRow(below: Theme.Space.x14)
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

  /// No destructive role: the row must stay until the delete is confirmed.
  private func delete(_ item: Item) -> some View {
    Button { pendingDelete = item } label: {
      Label("Delete", systemImage: "trash")
    }
    .tint(.red)
  }

  // MARK: Helpers

  private var deleteAsked: Binding<Bool> {
    Binding(
      get: { pendingDelete != nil },
      set: { if !$0 { pendingDelete = nil } })
  }

  private func mood(_ summary: DaySummary) -> MascotMood {
    if !summary.overdue.isEmpty { return .oops }
    if !listener.isBluetooth { return .sleep }
    return .calm
  }

  /// Speaks the brief and then releases the audio session; ignored while a
  /// conversation is running.
  private func brief(_ now: Date) {
    let text = Phrases.spokenBrief(store.items, now: now, calendar: .current)
    conversation.speakBrief(text)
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
        .lineLimit(1)
        .minimumScaleFactor(0.75)
      Spacer(minLength: Theme.Space.x8)
      GlassChip(text: isBluetooth ? "Glasses on" : "Glasses off")
        .fixedSize()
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
