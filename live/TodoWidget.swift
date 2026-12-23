// "To do": the closest deadline in a blue panel with the mascot (amber when it is
// late), then the rest of today, then what was ticked. A ring ticks a task without
// opening the app. On the Lock Screen, how many are left.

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

  /// The due time the widget showed, in seconds; 0 for none.
  @Parameter(title: "Due")
  var due: Double

  init() {}

  init(taskID: String, due: Double) {
    self.taskID = taskID
    self.due = due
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
    .description("Your closest deadline, then the rest of today. Tick a task right here.")
    .supportedFamilies([.systemMedium, .systemLarge, .accessoryCircular])
    .contentMarginsDisabled()
  }
}

private struct TodoWidgetView: View {
  let entry: JarvisEntry
  @Environment(\.widgetFamily) private var family

  var body: some View {
    if family == .accessoryCircular {
      TodoRing(left: entry.day.open.count, done: entry.day.done.count)
    } else {
      switch entry.state {
      case .unshared, .waiting:
        WidgetMessage(text: "Open Jarvis once", detail: "Your list will show here.")
      case .ready:
        if family == .systemLarge {
          TodoLarge(day: entry.day, now: entry.date)
        } else {
          TodoMedium(day: entry.day, now: entry.date)
        }
      }
    }
  }
}

// MARK: - Large

private struct TodoLarge: View {
  let day: WidgetDay
  let now: Date
  private static let rows = 4

  /// Everything but the one in the blue panel: open first, done last.
  private var rest: [Item] {
    let others = Array(day.open.dropFirst()) + day.done
    return Array(others.prefix(Self.rows))
  }

  var body: some View {
    VStack(spacing: 0) {
      TodoHero(day: day, now: now)
        .frame(height: 158)
      VStack(spacing: 0) {
        ForEach(rest) { item in
          TodoRow(item: item, overdue: day.isOverdue(item, now: now), now: now)
            .frame(maxHeight: 38)
            .transition(WidgetMotion.row)
        }
        Spacer(minLength: 0)
        HStack {
          Text("\(day.open.count) left today")
            .rolls(day.open.count)
            .foregroundStyle(WidgetLook.muted)
          Spacer()
          if !day.done.isEmpty {
            Text("\(day.done.count) done")
              .rolls(day.done.count)
              .foregroundStyle(WidgetLook.good)
          }
        }
        .font(.system(size: 13, weight: .medium))
        .monospacedDigit()
        .lineLimit(1)
      }
      .padding(.horizontal, 18)
      .padding(.top, 6)
      .padding(.bottom, 14)
      .animation(WidgetMotion.move, value: rest)
    }
  }
}

/// The panel at the top: the closest deadline, how long is left, and the mascot.
private struct TodoHero: View {
  let day: WidgetDay
  let now: Date

  private var first: Item? { day.open.first }
  private var late: Bool { first.map { day.isOverdue($0, now: now) } ?? false }
  private var ink: Color { late ? WidgetLook.dark : .white }

  private var headline: String {
    guard let first else { return "All clear" }
    guard let due = first.due else { return "Any time" }
    return WidgetLook.countdown(due, now: now)
  }

  private var mood: Bust.Mood {
    if first == nil { return .sleep }
    return late ? .oops : .calm
  }

  var body: some View {
    ZStack(alignment: .bottomTrailing) {
      WidgetPanel(colour: late ? WidgetLook.warning : WidgetLook.sphere)
      Bust(mood: mood, size: 136)
        .offset(x: 14, y: 22)
      words
    }
    .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 24, bottomTrailingRadius: 24))
    .animation(WidgetMotion.move, value: first)
    .animation(WidgetMotion.move, value: late)
  }

  private var words: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(headline)
        .font(.system(size: 30, weight: .bold))
        .fontWidth(.expanded)
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .rolls(headline)
      if let first {
        HStack(spacing: 0) {
          TickRing(item: first, colour: ink, size: 24)
          Text(first.title)
            .font(.system(size: 16, weight: .semibold))
            .lineLimit(2)
            .minimumScaleFactor(0.85)
            .privacySensitive()
        }
        .frame(height: 44)
        .padding(.top, 4)
        .id(first.id)
        .transition(WidgetMotion.row)
      } else {
        Text(coming)
          .font(.system(size: 15, weight: .semibold))
          .lineLimit(2)
          .padding(.top, 10)
          .privacySensitive()
      }
      Spacer(minLength: 4)
      if let due = first?.due {
        if late {
          Text("Was due " + WidgetLook.when(due, now: now))
            .font(.system(size: 13, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        } else {
          TickRuler(total: 30, lit: Countdown.ticks(of: 30, to: due, now: now), height: 12, colour: .white)
        }
      }
    }
    .foregroundStyle(ink)
    .padding(.vertical, 16)
    .padding(.leading, 18)
    .padding(.trailing, 118)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  private var coming: String {
    guard let next = day.next, let due = next.due else { return "Nothing is waiting for you." }
    return WidgetLook.when(due, now: now) + ", " + next.title
  }
}

// MARK: - Medium

private struct TodoMedium: View {
  let day: WidgetDay
  let now: Date

  private var late: Int { day.open.filter { day.isOverdue($0, now: now) }.count }
  private var shown: [Item] { Array((day.open + day.done).prefix(3)) }

  private var mood: Bust.Mood {
    if late > 0 { return .oops }
    return day.open.isEmpty ? .sleep : .calm
  }

  var body: some View {
    HStack(spacing: 0) {
      panel
      VStack(spacing: 0) {
        if shown.isEmpty {
          Text("Nothing left today")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        ForEach(shown) { item in
          TodoRow(item: item, overdue: day.isOverdue(item, now: now), now: now, short: true)
            .frame(maxHeight: 42)
            .transition(WidgetMotion.row)
        }
        if !shown.isEmpty { Spacer(minLength: 0) }
      }
      .animation(WidgetMotion.move, value: shown)
      .padding(.vertical, 16)
      .padding(.leading, 12)
      .padding(.trailing, 14)
    }
  }

  private var panel: some View {
    ZStack(alignment: .bottom) {
      WidgetPanel(colour: late > 0 ? WidgetLook.warning : WidgetLook.sphere)
      Bust(mood: mood, size: 112)
        .offset(y: 20)
      HStack(alignment: .firstTextBaseline, spacing: 5) {
        Text("\(late > 0 ? late : day.open.count)")
          .font(.system(size: 30, weight: .bold))
          .fontWidth(.expanded)
          .monospacedDigit()
          .rolls(late > 0 ? late : day.open.count)
        Text(late > 0 ? "late" : "left")
          .font(.system(size: 14, weight: .semibold))
      }
      .lineLimit(1)
      .minimumScaleFactor(0.6)
      .foregroundStyle(late > 0 ? WidgetLook.dark : Color.white)
      .padding(.horizontal, 14)
      .padding(.top, 10)
      .frame(width: 98)
      .frame(maxHeight: .infinity, alignment: .top)
      .accessibilityElement(children: .combine)
    }
    .frame(width: 98)
    .clipShape(UnevenRoundedRectangle(bottomTrailingRadius: 24, topTrailingRadius: 24))
    .animation(WidgetMotion.move, value: mood)
  }
}

// MARK: - Lock Screen

/// How many are left, inside a ring that fills as tasks are done.
private struct TodoRing: View {
  let left: Int
  let done: Int

  private var share: CGFloat {
    left + done == 0 ? 1 : CGFloat(done) / CGFloat(left + done)
  }

  var body: some View {
    ZStack {
      AccessoryWidgetBackground()
      Circle()
        .stroke(Color.white.opacity(0.28), lineWidth: 5)
        .padding(2.5)
      Circle()
        .trim(from: 0, to: share)
        .stroke(Color.white, style: StrokeStyle(lineWidth: 5, lineCap: .round))
        .rotationEffect(.degrees(-90))
        .padding(2.5)
        .animation(WidgetMotion.move, value: share)
        .widgetAccentable()
      VStack(spacing: 0) {
        Text("\(left)")
          .font(.system(size: 22, weight: .bold))
          .fontWidth(.expanded)
          .monospacedDigit()
        Text("left")
          .font(.system(size: 11, weight: .semibold))
      }
      .lineLimit(1)
      .minimumScaleFactor(0.6)
      .padding(10)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(left) left today, \(done) done")
  }
}

// MARK: - Rows

/// The ring that ticks a task without opening the app.
private struct TickRing: View {
  let item: Item
  let colour: Color
  var size: CGFloat = 22

  var body: some View {
    // A toggle, not a button: iOS shows it ticked at once, while the app is still waking up.
    Toggle(
      isOn: false,
      intent: TickTaskIntent(taskID: item.id.uuidString, due: item.due?.timeIntervalSince1970 ?? 0)
    ) {
      Text("Mark \(item.title) done")
    }
    .toggleStyle(TickStyle(colour: colour, size: size))
  }
}

private struct TickStyle: ToggleStyle {
  let colour: Color
  let size: CGFloat
  /// Reaches into the row's own margin, so a tap beside the ring counts too.
  private static let reach: CGFloat = 12

  func makeBody(configuration: Configuration) -> some View {
    ZStack {
      Circle()
        .strokeBorder(colour, lineWidth: 2)
        .opacity(configuration.isOn ? 0 : 1)
      Image(systemName: "checkmark.circle.fill")
        .font(.system(size: size - 1, weight: .semibold))
        .foregroundStyle(colour)
        .scaleEffect(configuration.isOn ? 1 : 0.4)
        .opacity(configuration.isOn ? 1 : 0)
    }
    .animation(WidgetMotion.pop, value: configuration.isOn)
    .frame(width: size, height: size)
    .frame(width: 32, alignment: .leading)
    .padding(.leading, Self.reach)
    .frame(maxHeight: .infinity)
    .contentShape(Rectangle())
    .widgetAccentable()
    .padding(.leading, -Self.reach)
  }
}

private struct TodoRow: View {
  let item: Item
  let overdue: Bool
  let now: Date
  /// The medium size writes "10:30", without the half of the day.
  var short = false

  private var isDone: Bool { item.doneAt != nil }

  var body: some View {
    HStack(spacing: 0) {
      if isDone {
        Image(systemName: "checkmark.circle.fill")
          .font(.system(size: 21, weight: .semibold))
          .foregroundStyle(WidgetLook.good)
          .frame(width: 32, alignment: .leading)
          .accessibilityHidden(true)
      } else {
        TickRing(item: item, colour: overdue ? WidgetLook.warning : WidgetLook.pale)
      }
      Text(item.title)
        .font(.system(size: 15, weight: .medium))
        .strikethrough(isDone)
        .foregroundStyle(isDone ? WidgetLook.muted : Color.white)
        .lineLimit(1)
        .privacySensitive()
        .accessibilityLabel(spoken)
      Spacer(minLength: 8)
      if !isDone {
        Text(time)
          .font(.system(size: 13, weight: .medium))
          .monospacedDigit()
          .foregroundStyle(overdue ? WidgetLook.warning : WidgetLook.muted)
          .lineLimit(1)
          .layoutPriority(1)
          .accessibilityHidden(true)
      }
    }
    .frame(maxHeight: .infinity)
  }

  private var time: String {
    guard let due = item.due else { return "Any time" }
    if short && Calendar.current.isDate(due, inSameDayAs: now) { return WidgetLook.shortClock(due) }
    return WidgetLook.brief(due, now: now)
  }

  private var spoken: String {
    if isDone { return item.title + ", done" }
    guard let due = item.due else { return item.title }
    return item.title + ", " + (overdue ? "overdue since " : "") + WidgetLook.when(due, now: now)
  }
}
