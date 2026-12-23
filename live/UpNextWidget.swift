// "Up next": the next meeting or reminder. Small on the Home Screen; on the Lock
// Screen how long is left, the title and a ruler running down.

import JarvisCore
import SwiftUI
import WidgetKit

struct UpNextWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "JarvisUpNext", provider: JarvisProvider()) { entry in
      UpNextView(entry: entry)
        .widgetURL(WidgetLook.link("today"))
    }
    .configurationDisplayName("Up next")
    .description("Your next meeting or reminder, and how long is left.")
    .supportedFamilies([.systemSmall, .accessoryRectangular, .accessoryInline])
    .contentMarginsDisabled()
  }
}

private struct UpNextView: View {
  let entry: JarvisEntry
  @Environment(\.widgetFamily) private var family

  /// What to say when there is no next item.
  private var quiet: String {
    if entry.state != .ready { return "Open Jarvis once" }
    return entry.day.open.isEmpty ? "All clear" : "Nothing more coming up"
  }

  var body: some View {
    switch family {
    case .accessoryInline:
      inline
        .containerBackground(for: .widget) { Color.clear }
    case .accessoryRectangular:
      card
        .containerBackground(for: .widget) { Color.clear }
    default:
      UpNextSmall(entry: entry, quiet: quiet)
        .jarvisBackdrop(entry.state == .ready ? WidgetLook.pale : WidgetLook.ink)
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
    VStack(alignment: .leading, spacing: 3) {
      if let next = entry.day.next, let due = next.due {
        Text(WidgetLook.countdown(due, now: entry.date))
          .font(.system(size: 20, weight: .bold))
          .fontWidth(.expanded)
          .monospacedDigit()
          .minimumScaleFactor(0.6)
          .rolls(due.timeIntervalSince(entry.date))
          .widgetAccentable()
        Text(next.title)
          .font(.system(size: 14, weight: .semibold))
          .privacySensitive()
        TickRuler(total: 26, lit: Countdown.ticks(of: 26, to: due, now: entry.date), height: 7, colour: .white)
      } else {
        Text(quiet)
          .font(.system(size: 18, weight: .bold))
          .fontWidth(.expanded)
          .minimumScaleFactor(0.6)
      }
    }
    .lineLimit(1)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }
}

private struct UpNextSmall: View {
  let entry: JarvisEntry
  let quiet: String
  @Environment(\.widgetRenderingMode) private var mode
  @Environment(\.showsWidgetContainerBackground) private var hasGround

  /// Dark words belong to the pale ground; StandBy and tinted icons take it away.
  private var onPale: Bool { mode == .fullColor && hasGround }
  private var ink: Color { onPale ? WidgetLook.dark : .white }

  var body: some View {
    if entry.state != .ready {
      WidgetMessage(text: "Open Jarvis once", detail: "What is next will show here.")
    } else if let next = entry.day.next, let due = next.due {
      coming(next, due)
    } else {
      asleep
    }
  }

  private func coming(_ next: Item, _ due: Date) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(alignment: .firstTextBaseline, spacing: 3) {
        Text(WidgetLook.shortClock(due))
          .font(.system(size: 34, weight: .bold))
          .fontWidth(.expanded)
          .monospacedDigit()
          .rolls(due)
        Text(WidgetLook.half(due))
          .font(.system(size: 13, weight: .bold))
      }
      .lineLimit(1)
      .minimumScaleFactor(0.5)
      Text(next.title)
        .font(.system(size: 15, weight: .semibold))
        .lineLimit(2)
        .minimumScaleFactor(0.85)
        .padding(.top, 5)
        .privacySensitive()
        .id(next.id)
        .transition(WidgetMotion.row)
      Spacer(minLength: 4)
      Text(WidgetLook.countdown(due, now: entry.date))
        .font(.system(size: 13, weight: .semibold))
        .monospacedDigit()
        .foregroundStyle(onPale ? WidgetLook.deep : WidgetLook.pale)
        .lineLimit(1)
        .rolls(due.timeIntervalSince(entry.date))
        .padding(.bottom, 6)
      TickRuler(
        total: 20, lit: Countdown.ticks(of: 20, to: due, now: entry.date), height: 10,
        colour: onPale ? WidgetLook.sphere : .white)
    }
    .foregroundStyle(ink)
    .padding(16)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .animation(WidgetMotion.move, value: next.id)
    .accessibilityElement(children: .combine)
  }

  private var asleep: some View {
    ZStack(alignment: .bottom) {
      Color.clear
      Bust(mood: .sleep, size: 128)
        .offset(y: 18)
      Text(quiet)
        .font(.system(size: 19, weight: .bold))
        .fontWidth(.expanded)
        .lineLimit(2)
        .minimumScaleFactor(0.6)
        .foregroundStyle(ink)
        .padding(.horizontal, 16)
        .padding(.top, 13)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
  }
}
