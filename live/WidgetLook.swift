// What every Jarvis widget shares: the colours, the time words, the backdrop,
// the mascot and the round microphone button.

import AppIntents
import JarvisCore
import SwiftUI
import WidgetKit

enum WidgetLook {
  static let ground = Color(red: 21 / 255, green: 23 / 255, blue: 27 / 255)
  static let groundTop = Color(red: 30 / 255, green: 34 / 255, blue: 46 / 255)
  static let blue = Color(red: 64 / 255, green: 156 / 255, blue: 1)
  static let blueDeep = Color(red: 10 / 255, green: 100 / 255, blue: 230 / 255)
  static let sphere = Color(red: 47 / 255, green: 75 / 255, blue: 1)
  static let soft = Color(red: 213 / 255, green: 219 / 255, blue: 250 / 255)
  static let muted = Color(red: 174 / 255, green: 184 / 255, blue: 232 / 255)
  static let warning = Color(red: 1, green: 208 / 255, blue: 138 / 255)
  static let good = Color(red: 143 / 255, green: 227 / 255, blue: 181 / 255)
  static let line = Color.white.opacity(0.12)

  static func link(_ host: String) -> URL {
    URL(string: WidgetShare.scheme + "://" + host) ?? URL(fileURLWithPath: "/")
  }

  // MARK: Words

  private static func formatter(_ pattern: String) -> DateFormatter {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = pattern
    formatter.timeZone = .autoupdatingCurrent
    return formatter
  }

  /// "1:15 PM", as the app writes a time.
  static func clock(_ date: Date) -> String {
    formatter("h:mm a").string(from: date)
  }

  /// "December"
  static func month(_ date: Date) -> String {
    formatter("MMMM").string(from: date)
  }

  /// "Today", "Tomorrow", "Yesterday", otherwise "Fri 18 Dec".
  static func day(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
    let from = calendar.startOfDay(for: now)
    let to = calendar.startOfDay(for: date)
    let days = calendar.dateComponents([.day], from: from, to: to).day ?? 0
    switch days {
    case 0: return "Today"
    case 1: return "Tomorrow"
    case -1: return "Yesterday"
    default: return formatter("EEE d MMM").string(from: date)
    }
  }

  /// "4:00 PM" for today, "Tomorrow 9:00 AM" for any other day.
  static func when(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
    if calendar.isDate(date, inSameDayAs: now) { return clock(date) }
    return day(date, now: now, calendar: calendar) + " " + clock(date)
  }

  /// Short, for the end of a row: "4:00 PM" for today, otherwise only the day.
  static func brief(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
    if calendar.isDate(date, inSameDayAs: now) { return clock(date) }
    return day(date, now: now, calendar: calendar)
  }

  /// "₹1,25,000": whole rupees with Indian grouping.
  static func rupees(_ paise: Int) -> String {
    let whole = UInt(max(0, paise)) / 100
    return "\u{20B9}" + MoneyPhrases.grouped(whole)
  }

  static func symbol(_ item: Item) -> String {
    item.kind == .meeting ? "person.2.fill" : "bell.fill"
  }
}

// MARK: - Backdrop

/// Charcoal with a little blue light from the top corner, as in the app.
struct WidgetBackdrop: View {
  var body: some View {
    ZStack {
      LinearGradient(
        colors: [WidgetLook.groundTop, WidgetLook.ground],
        startPoint: .topLeading, endPoint: .bottomTrailing)
      RadialGradient(
        colors: [WidgetLook.sphere.opacity(0.34), WidgetLook.sphere.opacity(0)],
        center: .topLeading, startRadius: 0, endRadius: 190)
    }
  }
}

extension View {
  /// The dark backdrop on the Home Screen; iOS removes it where it does not belong.
  /// The layouts are measured for text up to the standard size, so larger settings stop there.
  func jarvisBackdrop() -> some View {
    dynamicTypeSize(...DynamicTypeSize.large)
      .containerBackground(for: .widget) { WidgetBackdrop() }
  }
}

// MARK: - Mascot

struct WidgetMascot: View {
  enum Mood: String {
    case calm = "Calm"
    case happy = "Happy"
    case think = "Think"
  }

  var mood: Mood = .calm
  let size: CGFloat

  var body: some View {
    Image((size > 30 ? "Face" : "Tiny") + mood.rawValue)
      .resizable()
      .widgetAccentedRenderingMode(.desaturated)
      .scaledToFill()
      .frame(width: size, height: size)
      .background(WidgetLook.sphere)
      .clipShape(Circle())
      .accessibilityHidden(true)
  }
}

// MARK: - Header

/// The small title at the top of a widget, with an optional note on the right.
struct WidgetHeader: View {
  let title: String
  var note: String = ""

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 6) {
      Text(title)
        .font(.system(.footnote, design: .rounded).weight(.bold))
        .foregroundStyle(WidgetLook.blue)
        .widgetAccentable()
        .lineLimit(1)
      Spacer(minLength: 4)
      if !note.isEmpty {
        Text(note)
          .font(.system(.caption, design: .rounded).weight(.medium))
          .monospacedDigit()
          .foregroundStyle(WidgetLook.muted)
          .lineLimit(1)
          .minimumScaleFactor(0.75)
      }
    }
  }
}

// MARK: - Message

/// A widget with nothing to list: the mascot and one sentence.
struct WidgetMessage: View {
  var mood: WidgetMascot.Mood = .calm
  let text: String
  var detail: String = ""
  var mascot: CGFloat = 40

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      WidgetMascot(mood: mood, size: mascot)
      VStack(alignment: .leading, spacing: 2) {
        Text(text)
          .font(.system(.subheadline, design: .rounded).weight(.semibold))
          .foregroundStyle(.white)
          .lineLimit(2)
          .minimumScaleFactor(0.8)
        if !detail.isEmpty {
          Text(detail)
            .font(.system(.caption, design: .rounded))
            .foregroundStyle(WidgetLook.muted)
            .lineLimit(2)
            .minimumScaleFactor(0.8)
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }
}

// MARK: - Microphone

/// The round blue microphone: starts Jarvis listening, the same as the Action Button.
struct MicButton: View {
  let size: CGFloat
  @Environment(\.widgetRenderingMode) private var mode

  var body: some View {
    Button(intent: StartIntent()) {
      MicDisc(size: size, flat: mode != .fullColor)
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Talk to Jarvis")
  }
}

/// The disc itself. Tinted and Lock Screen widgets have one colour, so there the
/// disc is a pale wash and the microphone stays solid.
struct MicDisc: View {
  let size: CGFloat
  let flat: Bool

  private var fill: AnyShapeStyle {
    if flat { return AnyShapeStyle(Color.white.opacity(0.2)) }
    return AnyShapeStyle(
      LinearGradient(
        colors: [WidgetLook.blue, WidgetLook.blueDeep], startPoint: .top, endPoint: .bottom))
  }

  var body: some View {
    ZStack {
      Circle().fill(fill)
      Circle().strokeBorder(Color.white.opacity(0.3), lineWidth: 1)
      Image(systemName: "mic.fill")
        .font(.system(size: size * 0.42, weight: .semibold))
        .foregroundStyle(.white)
        .widgetAccentable()
    }
    .frame(width: size, height: size)
  }
}
