// "Today": the day as a ruler. Meetings are white, tasks amber, and the mascot
// stands at the time it is now.

import JarvisCore
import SwiftUI
import WidgetKit

struct TodayWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "JarvisToday", provider: JarvisProvider()) { entry in
      TodayWidgetView(entry: entry)
        .widgetURL(WidgetLook.link("today"))
        .jarvisBackdrop(WidgetLook.sphere)
    }
    .configurationDisplayName("Today")
    .description("Your day on a ruler: meetings, tasks and where you are now.")
    .supportedFamilies([.systemMedium])
    .contentMarginsDisabled()
  }
}

private struct TodayWidgetView: View {
  let entry: JarvisEntry

  var body: some View {
    if entry.state == .ready {
      VStack(alignment: .leading, spacing: 0) {
        HStack(alignment: .firstTextBaseline) {
          Text(WidgetLook.dayNumber(entry.date))
            .font(.system(size: 26, weight: .bold))
            .fontWidth(.expanded)
          Spacer(minLength: 8)
          Text(summary)
            .font(.system(size: 14, weight: .semibold))
            .monospacedDigit()
            .minimumScaleFactor(0.8)
            .rolls(summary)
        }
        .lineLimit(1)
        Spacer(minLength: 0)
        DayRuler(day: entry.day, now: entry.date)
          .frame(height: 81)
      }
      .foregroundStyle(.white)
      .padding(.horizontal, 18)
      .padding(.vertical, 16)
    } else {
      WidgetMessage(text: "Open Jarvis once", detail: "Your day will show here.", detailColour: .white)
    }
  }

  private var summary: String {
    let meetings = entry.day.today.filter { $0.kind == .meeting && $0.doneAt == nil }.count
    let tasks = entry.day.open.filter { $0.kind != .meeting }.count
    var parts: [String] = []
    if meetings > 0 { parts.append(meetings == 1 ? "1 meeting" : "\(meetings) meetings") }
    if tasks > 0 { parts.append("\(tasks) to do") }
    return parts.isEmpty ? "All clear" : parts.joined(separator: ", ")
  }
}

private struct DayRuler: View {
  let day: WidgetDay
  let now: Date

  private static let face: CGFloat = 38
  private static let labels: CGFloat = 19

  private func hour(_ date: Date) -> Double {
    let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
    return Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60
  }

  private var span: DaySpan {
    var hours: [Double] = [hour(now)]
    for item in day.today {
      if let due = item.due { hours.append(hour(due)) }
    }
    return DaySpan(hours: hours)
  }

  var body: some View {
    GeometryReader { space in
      ZStack(alignment: .bottomLeading) {
        Color.clear
        ticks(space.size.width)
        marks(space.size.width)
        labels(space.size.width)
        present(space.size.width)
      }
    }
    .animation(WidgetMotion.move, value: now)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(spoken)
  }

  private func ticks(_ width: CGFloat) -> some View {
    let span = self.span
    let halves = (span.to - span.from) * 2
    let present = hour(now)
    return ForEach(0..<(halves + 1), id: \.self) { index in
      let at = Double(span.from) + Double(index) / 2
      Capsule()
        .fill(Color.white.opacity(at < present ? 0.3 : 1))
        .frame(width: 2, height: index % 4 == 0 ? 14 : 8)
        .offset(x: (width - 2) * CGFloat(span.place(at)), y: -Self.labels)
    }
  }

  private func marks(_ width: CGFloat) -> some View {
    let span = self.span
    return ForEach(day.today) { item in
      let meeting = item.kind == .meeting
      let long: CGFloat = meeting ? 22 : 8
      let x = width * CGFloat(span.place(hour(item.due ?? now)))
      Capsule()
        .fill(meeting ? Color.white : WidgetLook.warning)
        .opacity(item.doneAt == nil ? 1 : 0.4)
        .frame(width: long, height: 12)
        .offset(x: min(width - long, x), y: -Self.labels - 19)
    }
  }

  private func labels(_ width: CGFloat) -> some View {
    let span = self.span
    return ForEach(span.marks, id: \.hour) { mark in
      label(mark.label, at: mark.hour, span: span, width: width)
    }
  }

  private func label(_ text: String, at hour: Int, span: DaySpan, width: CGFloat) -> some View {
    var alignment: Alignment = .center
    var x = width * CGFloat(span.place(Double(hour))) - 20
    if hour == span.from {
      alignment = .leading
      x = 0
    } else if hour == span.to {
      alignment = .trailing
      x = width - 40
    }
    return Text(text)
      .font(.system(size: 11, weight: .semibold))
      .lineLimit(1)
      .fixedSize()
      .frame(width: 40, alignment: alignment)
      .offset(x: x)
  }

  private func present(_ width: CGFloat) -> some View {
    let middle = width * CGFloat(span.place(hour(now)))
    let x = min(width - Self.face, max(0, middle - Self.face / 2))
    return WidgetMascot(size: Self.face, ground: WidgetLook.pale)
      .overlay(Circle().strokeBorder(Color.white, lineWidth: 3).padding(-3))
      .offset(x: x, y: -Self.labels - 34)
  }

  private var spoken: String {
    let left = day.today.filter { $0.doneAt == nil }
    if left.isEmpty { return "Nothing more on the clock today" }
    let lines = left.map { item -> String in
      guard let due = item.due else { return item.title }
      return item.title + ", " + WidgetLook.clock(due)
    }
    return lines.joined(separator: ". ")
  }
}
