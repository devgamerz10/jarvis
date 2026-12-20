// "Money": spent and received this month, in rupees with Indian grouping. A tap
// opens Jarvis on the camera for a bill, with Money behind it.

import SwiftUI
import WidgetKit

struct MoneyWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "JarvisMoney", provider: JarvisProvider()) { entry in
      MoneyWidgetView(entry: entry)
        .widgetURL(WidgetLook.link(entry.state == .ready ? "scan-bill" : "money"))
        .jarvisBackdrop()
    }
    .configurationDisplayName("Money")
    .description("Spent and received this month. Tap to scan a bill.")
    .supportedFamilies([.systemSmall])
  }
}

private struct MoneyWidgetView: View {
  let entry: JarvisEntry

  var body: some View {
    switch entry.state {
    case .unshared:
      WidgetMessage(text: "Tap to see your money in Jarvis")
    case .waiting:
      WidgetMessage(text: "Open Jarvis once", detail: "This month will show here.")
    case .ready:
      figures
    }
  }

  private var figures: some View {
    VStack(alignment: .leading, spacing: 0) {
      WidgetHeader(title: "Money", note: WidgetLook.month(entry.date))
      Spacer(minLength: 6)
      MoneyFigure(label: "Spent", paise: entry.month.spentPaise, colour: .white)
      Spacer(minLength: 5)
      MoneyFigure(label: "Received", paise: entry.month.receivedPaise, colour: WidgetLook.good)
      Spacer(minLength: 7)
      Label("Scan a bill", systemImage: "viewfinder")
        .font(.system(.caption2, design: .rounded).weight(.semibold))
        .foregroundStyle(WidgetLook.blue)
        .widgetAccentable()
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .accessibilityHint("Tap the widget to photograph a bill.")
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }
}

private struct MoneyFigure: View {
  let label: String
  let paise: Int
  let colour: Color

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(label)
        .font(.system(.caption2, design: .rounded).weight(.medium))
        .foregroundStyle(WidgetLook.muted)
        .lineLimit(1)
      Text(WidgetLook.rupees(paise))
        .font(.system(.title3, design: .rounded).weight(.bold))
        .monospacedDigit()
        .foregroundStyle(colour)
        .lineLimit(1)
        .minimumScaleFactor(0.55)
        .privacySensitive()
    }
    .accessibilityElement(children: .combine)
  }
}
