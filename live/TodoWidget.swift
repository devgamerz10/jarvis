// "To do": the checklist for today. Open tasks first, the closest deadline on top
// (so overdue ones lead), then the ones ticked today, struck through. The ring on
// an open row ticks it without opening the app.

import AppIntents
import JarvisCore
import SwiftUI
import WidgetKit

/// The app has the real intent under the same name and iOS runs that one, in the
/// app (app/Widgets/WidgetIntents.swift). This copy only lets the widget name it.
struct TickTaskIntent: LiveActivityIntent {
  static let title: LocalizedStringResource = "Tick a task"
  static let isDiscoverable = false
  static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

  @Parameter(title: "Task")
  var taskID: String

  init() {}

  init(taskID: String) {
    self.taskID = taskID
  }

  func perform() async throws -> some IntentResult { .result() }
}

struct TodoWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "JarvisTodo", provider: JarvisProvider()) { entry in
      TodoWidgetView(entry: entry)
        .widgetURL(WidgetLook.link("today"))
        .jarvisBackdrop()
    }
    .configurationDisplayName("To do")
    .description("Today's checklist: what is left and what is done. Tick a task right here.")
    .supportedFamilies([.systemMedium, .systemLarge])
  }
}

private struct TodoWidgetView: View {
  let entry: JarvisEntry
  @Environment(\.widgetFamily) private var family

  private var large: Bool { family == .systemLarge }

  var body: some View {
    switch entry.state {
    case .unshared:
      WidgetMessage(text: "Tap to see your list in Jarvis")
    case .waiting:
      WidgetMessage(text: "Open Jarvis once", detail: "Your checklist will show here.")
    case .ready:
      if entry.day.open.isEmpty && entry.day.done.isEmpty {
        WidgetMessage(mood: .happy, text: "All done for today", detail: "Nothing is waiting for you.")
      } else {
        TodoList(day: entry.day, now: entry.date, capacity: large ? 8 : 4, rowHeight: large ? 33 : 24)
      }
    }
  }
}

private struct TodoList: View {
  let day: WidgetDay
  let now: Date
  /// How many lines fit under the header.
  let capacity: Int
  let rowHeight: CGFloat

  /// Open first, done last.
  private var all: [Item] { day.open + day.done }

  var body: some View {
    // "All done" and "+N more" each take one line.
    let banner = day.open.isEmpty
    let room = capacity - (banner ? 1 : 0)
    let cut = all.count > room
    let shown = Array(all.prefix(cut ? room - 1 : room))
    let hidden = all.count - shown.count
    VStack(alignment: .leading, spacing: 0) {
      WidgetHeader(title: "To do", note: day.counts)
        .padding(.bottom, 6)
      if banner {
        AllDoneLine()
          .frame(height: rowHeight)
      }
      ForEach(shown) { item in
        TodoLine(item: item, overdue: day.isOverdue(item, now: now), now: now)
          .frame(height: rowHeight)
      }
      if hidden > 0 {
        Text("+\(hidden) more")
          .font(.system(.caption, design: .rounded).weight(.medium))
          .monospacedDigit()
          .foregroundStyle(WidgetLook.muted)
          .lineLimit(1)
          .padding(.leading, TodoLine.boxWidth + TodoLine.gap)
          .frame(height: rowHeight)
      }
      Spacer(minLength: 0)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }
}

private struct AllDoneLine: View {
  var body: some View {
    HStack(spacing: TodoLine.gap) {
      WidgetMascot(mood: .happy, size: 20)
        .frame(width: TodoLine.boxWidth, alignment: .leading)
      Text("All done for today")
        .font(.system(.subheadline, design: .rounded).weight(.semibold))
        .foregroundStyle(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
      Spacer(minLength: 0)
    }
  }
}

private struct TodoLine: View {
  let item: Item
  let overdue: Bool
  let now: Date

  static let boxWidth: CGFloat = 24
  static let gap: CGFloat = 8
  private static let ring: CGFloat = 19

  private var isDone: Bool { item.doneAt != nil }

  var body: some View {
    HStack(spacing: TodoLine.gap) {
      box
      Text(item.title)
        .font(.system(.subheadline, design: .rounded).weight(isDone ? .regular : .medium))
        .strikethrough(isDone, color: WidgetLook.muted)
        .foregroundStyle(isDone ? WidgetLook.muted : Color.white)
        .lineLimit(1)
        .privacySensitive()
        .accessibilityLabel(spoken)
      Spacer(minLength: 4)
      if !isDone, let due = item.due {
        HStack(spacing: 3) {
          if overdue {
            Image(systemName: "exclamationmark.circle.fill")
              .font(.system(size: 10, weight: .bold))
          }
          Text(WidgetLook.brief(due, now: now))
            .font(.system(.caption, design: .rounded).weight(.medium))
            .monospacedDigit()
            .lineLimit(1)
        }
        .foregroundStyle(overdue ? WidgetLook.warning : WidgetLook.muted)
        .layoutPriority(1)
        .accessibilityHidden(true)
      }
    }
    .opacity(isDone ? 0.6 : 1)
  }

  @ViewBuilder
  private var box: some View {
    if isDone {
      Image(systemName: "checkmark.circle.fill")
        .font(.system(size: TodoLine.ring, weight: .semibold))
        .foregroundStyle(WidgetLook.good)
        .frame(width: TodoLine.boxWidth, alignment: .leading)
        .accessibilityHidden(true)
    } else {
      Button(intent: TickTaskIntent(taskID: item.id.uuidString)) {
        Circle()
          .strokeBorder(overdue ? WidgetLook.warning : WidgetLook.soft, lineWidth: 2)
          .frame(width: TodoLine.ring, height: TodoLine.ring)
          .frame(width: TodoLine.boxWidth, alignment: .leading)
          .frame(maxHeight: .infinity)
          .contentShape(Rectangle())
          .widgetAccentable()
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Mark \(item.title) done")
    }
  }

  private var spoken: String {
    if isDone { return item.title + ", done" }
    guard let due = item.due else { return item.title }
    return item.title + ", " + (overdue ? "overdue since " : "") + WidgetLook.when(due, now: now)
  }
}
