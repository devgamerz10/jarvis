// "Today": what is next, then the most urgent open tasks, and how many are left.
// The medium size adds the microphone.

import JarvisCore
import SwiftUI
import WidgetKit

struct TodayWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "JarvisToday", provider: JarvisProvider()) { entry in
      TodayWidgetView(entry: entry)
        .widgetURL(WidgetLook.link("today"))
        .jarvisBackdrop()
    }
    .configurationDisplayName("Today")
    .description("What is next, your open tasks and how many are left.")
    .supportedFamilies([.systemSmall, .systemMedium])
  }
}

private struct TodayWidgetView: View {
  let entry: JarvisEntry
  @Environment(\.widgetFamily) private var family

  private var wide: Bool { family == .systemMedium }

  var body: some View {
    HStack(alignment: .center, spacing: 14) {
      content
      if wide {
        VStack(spacing: 6) {
          MicButton(size: 56)
          Text("Speak")
            .font(.system(.caption2, design: .rounded).weight(.semibold))
            .foregroundStyle(WidgetLook.muted)
            .lineLimit(1)
            .accessibilityHidden(true)
        }
      }
    }
  }

  @ViewBuilder
  private var content: some View {
    switch entry.state {
    case .unshared:
      WidgetMessage(text: "Tap to see today in Jarvis")
    case .waiting:
      WidgetMessage(text: "Open Jarvis once", detail: "Your day will show here.")
    case .ready:
      if entry.day.open.isEmpty && entry.day.next == nil {
        WidgetMessage(
          mood: .happy, text: "Nothing left today",
          detail: entry.day.done.isEmpty ? "" : "\(entry.day.done.count) done")
      } else {
        TodayList(day: entry.day, now: entry.date, rows: wide ? 3 : 2, wide: wide)
      }
    }
  }
}

private struct TodayList: View {
  let day: WidgetDay
  let now: Date
  let rows: Int
  let wide: Bool

  /// The open tasks under the headline: the same order, without the headline itself.
  private var rest: [Item] {
    day.open.filter { $0.id != day.next?.id }
  }

  private var shownCount: Int { min(rest.count, rows) }

  var body: some View {
    let shown = Array(rest.prefix(rows))
    VStack(alignment: .leading, spacing: 0) {
      WidgetHeader(title: "Today", note: day.open.isEmpty ? "" : "\(day.open.count) left")
        .padding(.bottom, 6)
      headline
      if !shown.isEmpty {
        Rectangle()
          .fill(WidgetLook.line)
          .frame(height: 1)
          .padding(.vertical, 7)
        VStack(alignment: .leading, spacing: 4) {
          ForEach(shown) { item in
            TodayRow(item: item, overdue: day.isOverdue(item, now: now), now: now)
          }
        }
      }
      Spacer(minLength: 0)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  @ViewBuilder
  private var headline: some View {
    if let next = day.next, let due = next.due {
      Group {
        if wide {
          // One line, so three tasks fit underneath.
          HStack(alignment: .firstTextBaseline, spacing: 8) {
            title(next, lines: 1)
            Spacer(minLength: 4)
            time(next, due)
              .layoutPriority(1)
          }
        } else {
          VStack(alignment: .leading, spacing: 1) {
            time(next, due)
            title(next, lines: shownCount >= 2 ? 1 : 2)
          }
        }
      }
      .accessibilityElement(children: .combine)
      .accessibilityLabel("Next, \(next.title), \(WidgetLook.when(due, now: now))")
    } else {
      Text("Nothing more coming up")
        .font(.system(.subheadline, design: .rounded).weight(.semibold))
        .foregroundStyle(WidgetLook.soft)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
  }

  private func time(_ next: Item, _ due: Date) -> some View {
    Label(WidgetLook.when(due, now: now), systemImage: WidgetLook.symbol(next))
      .font(.system(.caption, design: .rounded).weight(.semibold))
      .monospacedDigit()
      .foregroundStyle(WidgetLook.soft)
      .lineLimit(1)
      .minimumScaleFactor(0.8)
  }

  private func title(_ next: Item, lines: Int) -> some View {
    Text(next.title)
      .font(.system(.headline, design: .rounded))
      .foregroundStyle(.white)
      .lineLimit(lines)
      .minimumScaleFactor(0.85)
      .privacySensitive()
  }
}

private struct TodayRow: View {
  let item: Item
  let overdue: Bool
  let now: Date

  var body: some View {
    HStack(spacing: 7) {
      Circle()
        .strokeBorder(overdue ? WidgetLook.warning : WidgetLook.muted, lineWidth: 1.5)
        .frame(width: 10, height: 10)
      Text(item.title)
        .font(.system(.footnote, design: .rounded))
        .foregroundStyle(.white)
        .lineLimit(1)
        .privacySensitive()
      Spacer(minLength: 4)
      if let due = item.due {
        Text(WidgetLook.brief(due, now: now))
          .font(.system(.caption2, design: .rounded).weight(.medium))
          .monospacedDigit()
          .foregroundStyle(overdue ? WidgetLook.warning : WidgetLook.muted)
          .lineLimit(1)
          .layoutPriority(1)
      }
    }
    .accessibilityElement(children: .combine)
    .accessibilityLabel(label)
  }

  private var label: String {
    guard let due = item.due else { return item.title }
    return item.title + ", " + (overdue ? "overdue since " : "") + WidgetLook.when(due, now: now)
  }
}
