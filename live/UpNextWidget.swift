// "Up next" on the Lock Screen: the next meeting or reminder, its title and time.

import JarvisCore
import SwiftUI
import WidgetKit

struct UpNextWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "JarvisUpNext", provider: JarvisProvider()) { entry in
      UpNextView(entry: entry)
        .widgetURL(WidgetLook.link("today"))
        .containerBackground(for: .widget) { Color.clear }
    }
    .configurationDisplayName("Up next")
    .description("Your next meeting or reminder, with its time.")
    .supportedFamilies([.accessoryRectangular, .accessoryInline])
  }
}

private struct UpNextView: View {
  let entry: JarvisEntry
  @Environment(\.widgetFamily) private var family

  /// What to say when there is no next item.
  private var quiet: String {
    switch entry.state {
    case .unshared: return "Open Jarvis"
    case .waiting: return "Open Jarvis once"
    case .ready: return entry.day.open.isEmpty ? "Nothing left today" : "Nothing more coming up"
    }
  }

  var body: some View {
    switch family {
    case .accessoryInline: inline
    default: card
    }
  }

  @ViewBuilder
  private var inline: some View {
    if let next = entry.day.next, let due = next.due {
      Label(WidgetLook.when(due, now: entry.date) + "  " + next.title, systemImage: WidgetLook.symbol(next))
        .privacySensitive()
    } else {
      Label(quiet, systemImage: "checkmark.circle")
    }
  }

  private var card: some View {
    VStack(alignment: .leading, spacing: 1) {
      Label("Up next", systemImage: entry.day.next.map { WidgetLook.symbol($0) } ?? "checkmark.circle")
        .font(.system(.caption2, design: .rounded).weight(.bold))
        .widgetAccentable()
        .lineLimit(1)
      if let next = entry.day.next, let due = next.due {
        Text(next.title)
          .font(.system(.headline, design: .rounded))
          .lineLimit(1)
          .minimumScaleFactor(0.8)
          .privacySensitive()
        Text(WidgetLook.when(due, now: entry.date))
          .font(.system(.subheadline, design: .rounded).weight(.medium))
          .monospacedDigit()
          .opacity(0.75)
          .lineLimit(1)
          .minimumScaleFactor(0.8)
      } else {
        Text(quiet)
          .font(.system(.headline, design: .rounded))
          .lineLimit(2)
          .minimumScaleFactor(0.8)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }
}
