// What every Jarvis widget shares: the colours, the time words, the backdrop,
// the mascot, the ruler of ticks and the round microphone.

import AppIntents
import JarvisCore
import SwiftUI
import WidgetKit

enum WidgetLook {
  static let ink = Color(red: 16 / 255, green: 19 / 255, blue: 31 / 255)
  static let dark = Color(red: 3 / 255, green: 11 / 255, blue: 31 / 255)
  static let deep = Color(red: 12 / 255, green: 31 / 255, blue: 181 / 255)
  static let pale = Color(red: 221 / 255, green: 227 / 255, blue: 1)
  static let bar = Color(red: 84 / 255, green: 104 / 255, blue: 242 / 255)
  static let sphere = Color(red: 47 / 255, green: 75 / 255, blue: 1)
  static let muted = Color(red: 174 / 255, green: 184 / 255, blue: 232 / 255)
  static let warning = Color(red: 1, green: 208 / 255, blue: 138 / 255)
  static let good = Color(red: 143 / 255, green: 227 / 255, blue: 181 / 255)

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

  /// "1:15", where the half of the day is written beside it or plain from the list.
  static func shortClock(_ date: Date) -> String {
    formatter("h:mm").string(from: date)
  }

  /// "PM"
  static func half(_ date: Date) -> String {
    formatter("a").string(from: date)
  }

  /// "Mon 21"
  static func dayNumber(_ date: Date) -> String {
    formatter("EEE d").string(from: date)
  }

  /// "in 25 min", "10 min late", "Tomorrow", "Fri 18 Dec".
  static func countdown(_ due: Date, now: Date, calendar: Calendar = .current) -> String {
    Countdown.words(to: due, now: now, calendar: calendar) ?? day(due, now: now, calendar: calendar)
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

// MARK: - Motion

/// Widgets only move when their content changes, for a moment; iOS allows nothing that
/// keeps running. The same soft landing as the app's lists and tick boxes.
enum WidgetMotion {
  static let move = Animation.spring(response: 0.42, dampingFraction: 0.86)
  static let pop = Animation.spring(response: 0.3, dampingFraction: 0.6)
  /// A finished row shrinks away; the next one comes up from below.
  static var row: AnyTransition {
    .asymmetric(
      insertion: .move(edge: .bottom).combined(with: .opacity),
      removal: .scale(scale: 0.9, anchor: .leading).combined(with: .opacity))
  }
  static var swap: AnyTransition { .scale(scale: 0.92, anchor: .bottom).combined(with: .opacity) }
}

extension View {
  /// Digits and words roll to their new value.
  func rolls<Value: Equatable>(_ value: Value) -> some View {
    contentTransition(.numericText())
      .animation(WidgetMotion.move, value: value)
  }
}

// MARK: - Backdrop

extension View {
  /// The ground on the Home Screen; iOS removes it where it does not belong.
  /// The layouts are measured for text up to the standard size, so larger settings stop there.
  func jarvisBackdrop(_ colour: Color = WidgetLook.ink) -> some View {
    dynamicTypeSize(...DynamicTypeSize.large)
      .containerBackground(for: .widget) { colour }
  }
}

/// A block of colour inside a widget. With tinted icons every colour turns white, so
/// there it is only a pale wash and the words on it stay readable.
struct WidgetPanel: View {
  let colour: Color
  @Environment(\.widgetRenderingMode) private var mode

  var body: some View {
    Rectangle().fill(mode == .fullColor ? colour : Color.white.opacity(0.16))
  }
}

// MARK: - Ruler

/// The time left as ticks that go out one by one. Every fifth is taller.
struct TickRuler: View {
  let total: Int
  let lit: Int
  let height: CGFloat
  let colour: Color

  var body: some View {
    HStack(alignment: .bottom, spacing: 0) {
      ForEach(0..<total, id: \.self) { index in
        if index > 0 { Spacer(minLength: 0) }
        Capsule()
          .fill(colour.opacity(index < lit ? 1 : 0.3))
          .frame(width: 3, height: index % 5 == 0 ? height * 1.5 : height)
      }
    }
    .animation(WidgetMotion.move, value: lit)
    .accessibilityHidden(true)
  }
}

// MARK: - Mascot

/// Head and shoulders, cut out, for standing in a corner of a widget.
struct Bust: View {
  enum Mood: String {
    case calm = "Calm"
    case happy = "Happy"
    case oops = "Oops"
    case sleep = "Sleep"
  }

  let mood: Mood
  let size: CGFloat

  var body: some View {
    Image("Bust" + mood.rawValue)
      .resizable()
      .widgetAccentedRenderingMode(.desaturated)
      .scaledToFit()
      .frame(width: size, height: size)
      .id(mood)
      .transition(WidgetMotion.swap)
      .accessibilityHidden(true)
  }
}

struct WidgetMascot: View {
  enum Mood: String {
    case calm = "Calm"
    case happy = "Happy"
    case think = "Think"
  }

  var mood: Mood = .calm
  let size: CGFloat
  var ground: Color = WidgetLook.sphere

  var body: some View {
    Image((size > 30 ? "Face" : "Tiny") + mood.rawValue)
      .resizable()
      .widgetAccentedRenderingMode(.desaturated)
      .scaledToFill()
      .frame(width: size, height: size)
      .background(ground)
      .clipShape(Circle())
      .accessibilityHidden(true)
  }
}

// MARK: - Message

/// A widget with nothing to list: the mascot and one sentence.
struct WidgetMessage: View {
  var mood: WidgetMascot.Mood = .calm
  let text: String
  var detail: String = ""
  var detailColour: Color = WidgetLook.muted

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      WidgetMascot(mood: mood, size: 40)
      VStack(alignment: .leading, spacing: 2) {
        Text(text)
          .font(.system(.subheadline, design: .rounded).weight(.semibold))
          .foregroundStyle(.white)
          .lineLimit(2)
          .minimumScaleFactor(0.8)
        if !detail.isEmpty {
          Text(detail)
            .font(.system(.caption, design: .rounded))
            .foregroundStyle(detailColour)
            .lineLimit(2)
            .minimumScaleFactor(0.8)
        }
      }
    }
    .padding(16)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }
}

// MARK: - Microphone

/// A white disc with a blue microphone. Tinted widgets have one colour, so there the
/// disc is a pale wash and the microphone stays solid.
struct MicDisc: View {
  let size: CGFloat
  let flat: Bool

  var body: some View {
    Image(systemName: "mic.fill")
      .font(.system(size: size * 0.42, weight: .semibold))
      .foregroundStyle(flat ? Color.white : WidgetLook.deep)
      .widgetAccentable()
      .frame(width: size, height: size)
      .background(Circle().fill(Color.white.opacity(flat ? 0.2 : 1)))
  }
}
