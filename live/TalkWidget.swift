// "Speak": one big microphone that starts Jarvis listening, the same as the
// Action Button. On the Home Screen as a small widget, on the Lock Screen as a
// round one. It needs nothing from the app's saved data.

import AppIntents
import SwiftUI
import WidgetKit

/// The app has the real intent under the same name; iOS runs that one, in the
/// app, because it records audio and starts a Live Activity. This copy only
/// lets the widgets name it.
struct StartIntent: AudioRecordingIntent, LiveActivityIntent {
  static let title: LocalizedStringResource = "Talk to Jarvis"
  static let supportedModes: IntentModes = .background
  static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

  func perform() async throws -> some IntentResult { .result() }
}

struct TalkWidget: Widget {
  var body: some WidgetConfiguration {
    // The kind is the one the first Talk widget had, so one already placed stays.
    StaticConfiguration(kind: "JarvisTalk", provider: TalkProvider()) { _ in
      TalkView()
        // A tap beside the button opens Jarvis and starts listening there.
        .widgetURL(WidgetLook.link("talk"))
        .jarvisBackdrop()
    }
    .configurationDisplayName("Speak")
    .description("One tap and Jarvis is listening.")
    .supportedFamilies([.systemSmall, .accessoryCircular])
  }
}

private struct TalkEntry: TimelineEntry {
  let date: Date
}

private struct TalkProvider: TimelineProvider {
  func placeholder(in context: Context) -> TalkEntry { TalkEntry(date: Date()) }

  func getSnapshot(in context: Context, completion: @escaping (TalkEntry) -> Void) {
    completion(TalkEntry(date: Date()))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<TalkEntry>) -> Void) {
    completion(Timeline(entries: [TalkEntry(date: Date())], policy: .never))
  }
}

private struct TalkView: View {
  @Environment(\.widgetFamily) private var family
  @Environment(\.widgetRenderingMode) private var mode

  var body: some View {
    switch family {
    case .accessoryCircular: round
    default: small
    }
  }

  private var small: some View {
    Button(intent: StartIntent()) {
      VStack(spacing: 0) {
        HStack(spacing: 6) {
          WidgetMascot(size: 22)
          Text("Jarvis")
            .font(.system(.footnote, design: .rounded).weight(.bold))
            .foregroundStyle(WidgetLook.soft)
            .lineLimit(1)
          Spacer(minLength: 0)
        }
        Spacer(minLength: 6)
        ZStack {
          Circle()
            .fill(WidgetLook.blue.opacity(0.16))
            .frame(width: 80, height: 80)
          MicDisc(size: 64, flat: mode != .fullColor)
        }
        Spacer(minLength: 6)
        Text("Tap to speak")
          .font(.system(.caption, design: .rounded).weight(.medium))
          .foregroundStyle(WidgetLook.muted)
          .lineLimit(1)
          .minimumScaleFactor(0.8)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Talk to Jarvis")
    .accessibilityHint("Starts Jarvis listening.")
  }

  private var round: some View {
    Button(intent: StartIntent()) {
      ZStack {
        AccessoryWidgetBackground()
        Image(systemName: "mic.fill")
          .font(.system(size: 24, weight: .semibold))
          .widgetAccentable()
      }
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Talk to Jarvis")
  }
}
