// "Money": what was spent this month, a bar for each day, and what came in. The
// wide one has a button for the camera.

import SwiftUI
import WidgetKit

struct MoneyWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "JarvisMoney", provider: JarvisProvider(ticking: false)) { entry in
      MoneyWidgetView(entry: entry)
        .widgetURL(WidgetLook.link("money"))
        .jarvisBackdrop()
    }
    .configurationDisplayName("Money")
    .description("Spent and received this month. The wide one scans a bill.")
    .supportedFamilies([.systemSmall, .systemMedium])
    .contentMarginsDisabled()
  }
}

private struct MoneyWidgetView: View {
  let entry: JarvisEntry
  @Environment(\.widgetFamily) private var family
  @Environment(\.widgetRenderingMode) private var mode

  var body: some View {
    if entry.state != .ready {
      WidgetMessage(text: "Open Jarvis once", detail: "This month will show here.")
    } else if family == .systemMedium {
      wide
    } else {
      small
    }
  }

  private var small: some View {
    VStack(alignment: .leading, spacing: 0) {
      spent(size: 24)
      Spacer(minLength: 6)
      DayBars(days: Array(entry.month.daily.suffix(13)), height: 40)
      received(" in")
        .font(.system(size: 13, weight: .semibold))
        .padding(.top, 9)
    }
    .padding(16)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  private var wide: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(alignment: .top) {
        spent(size: 30)
        Spacer(minLength: 10)
        Link(destination: WidgetLook.link("scan-bill")) {
          Label("Scan bill", systemImage: "doc.viewfinder")
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 14)
            .frame(height: 44)
            .background(
              Capsule().fill(mode == .fullColor ? WidgetLook.sphere : Color.white.opacity(0.2)))
        }
      }
      Spacer(minLength: 6)
      HStack(alignment: .bottom, spacing: 14) {
        DayBars(days: entry.month.daily, height: 52)
        VStack(alignment: .trailing, spacing: 2) {
          received("")
            .font(.system(size: 15, weight: .semibold))
          Text("received")
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(WidgetLook.muted)
        }
        .lineLimit(1)
        .layoutPriority(1)
      }
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 16)
  }

  private func spent(size: CGFloat) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(WidgetLook.rupees(entry.month.spentPaise))
        .font(.system(size: size, weight: .bold))
        .fontWidth(.expanded)
        .monospacedDigit()
        .foregroundStyle(.white)
        .minimumScaleFactor(0.5)
        .rolls(entry.month.spentPaise)
        .privacySensitive()
      Text("spent in " + WidgetLook.month(entry.date))
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(WidgetLook.muted)
        .minimumScaleFactor(0.8)
    }
    .lineLimit(1)
    .accessibilityElement(children: .combine)
  }

  private func received(_ ending: String) -> some View {
    Text(WidgetLook.rupees(entry.month.receivedPaise) + ending)
      .monospacedDigit()
      .foregroundStyle(WidgetLook.good)
      .lineLimit(1)
      .rolls(entry.month.receivedPaise)
      .minimumScaleFactor(0.6)
      .privacySensitive()
  }
}

/// A bar for each day, today's in white.
private struct DayBars: View {
  let days: [Int]
  let height: CGFloat

  private func tall(_ paise: Int) -> CGFloat {
    let most = max(days.max() ?? 0, 1)
    return max(3, height * CGFloat(paise) / CGFloat(most))
  }

  var body: some View {
    HStack(alignment: .bottom, spacing: days.count > 20 ? 2 : 4) {
      ForEach(Array(days.enumerated()), id: \.offset) { index, paise in
        Capsule()
          .fill(index == days.count - 1 ? Color.white : WidgetLook.bar)
          .frame(maxWidth: 6)
          .frame(height: tall(paise))
          .widgetAccentable(index == days.count - 1)
      }
    }
    .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .bottomLeading)
    .animation(WidgetMotion.move, value: days)
    .accessibilityHidden(true)
  }
}
