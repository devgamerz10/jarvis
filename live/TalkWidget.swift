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
        .jarvisBackdrop(WidgetLook.sphere)
    }
    .configurationDisplayName("Speak")
    .description("One tap and Jarvis is listening.")
    .supportedFamilies([.systemSmall, .accessoryCircular])
    .contentMarginsDisabled()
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
      ZStack(alignment: .bottomTrailing) {
        Color.clear
        Bust(mood: .happy, size: 150)
          .offset(x: 24, y: 22)
        Text("Speak")
          .font(.system(size: 20, weight: .bold))
          .fontWidth(.expanded)
          .foregroundStyle(.white)
          .lineLimit(1)
          .padding(.leading, 16)
          .padding(.top, 14)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        MicDisc(size: 48, flat: mode != .fullColor)
          .padding(14)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Talk to Jarvis")
    .accessibilityHint("Starts Jarvis listening.")
  }

  private var round: some View {
    Button(intent: StartIntent()) {
      // A solid disc with the microphone cut out of it, the brightest thing in the row.
      Image(systemName: "mic.circle.fill")
        .resizable()
        .scaledToFit()
        .widgetAccentable()
        .contentShape(Circle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Talk to Jarvis")
  }
}
