// The Home Screen widget: the mascot and one button that starts Jarvis, the same
// as the Action Button. The widget cannot read the app's saved items, so it
// shows no reminders.

import AppIntents
import SwiftUI
import WidgetKit

/// The app has the real intent under the same name; iOS runs that one, in the
/// app, because it records audio and starts a Live Activity. This copy only
/// lets the widget name it.
struct StartIntent: AudioRecordingIntent, LiveActivityIntent {
  static let title: LocalizedStringResource = "Talk to Jarvis"
  static let supportedModes: IntentModes = .background
  static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

  func perform() async throws -> some IntentResult { .result() }
}

struct TalkWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "JarvisTalk", provider: TalkProvider()) { _ in
      TalkView()
        .containerBackground(Color(red: 21 / 255, green: 23 / 255, blue: 27 / 255), for: .widget)
    }
    .configurationDisplayName("Talk to Jarvis")
    .description("Starts Jarvis listening.")
    .supportedFamilies([.systemSmall])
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
  private let blue = Color(red: 64 / 255, green: 156 / 255, blue: 1)

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Image("FaceCalm")
        .resizable()
        .scaledToFill()
        .frame(width: 46, height: 46)
        .background(Color(red: 47 / 255, green: 75 / 255, blue: 1))
        .clipShape(Circle())
        .accessibilityHidden(true)
      Spacer(minLength: 0)
      Button(intent: StartIntent()) {
        Label("Talk", systemImage: "waveform")
          .font(.system(.subheadline, design: .rounded).weight(.semibold))
          .frame(maxWidth: .infinity, minHeight: 34)
      }
      .buttonStyle(.borderedProminent)
      .tint(blue)
      .accessibilityLabel("Talk to Jarvis")
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
  }
}
