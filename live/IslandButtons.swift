// The row of buttons under the mascot: Scan card, Done and a red cancel.

import AppIntents
import SwiftUI

/// Stand-ins: the app has the real intents under the same names, and iOS runs those.
struct DoneSpeakingIntent: LiveActivityIntent {
  static let title: LocalizedStringResource = "Done speaking"
  static let isDiscoverable = false
  static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed
  func perform() async throws -> some IntentResult { .result() }
}

struct ToggleMicIntent: LiveActivityIntent {
  static let title: LocalizedStringResource = "Microphone on or off"
  static let isDiscoverable = false
  static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed
  func perform() async throws -> some IntentResult { .result() }
}

struct CancelTalkIntent: LiveActivityIntent {
  static let title: LocalizedStringResource = "Cancel"
  static let isDiscoverable = false
  static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed
  func perform() async throws -> some IntentResult { .result() }
}

struct IslandButtons: View {
  /// Done and cancel only make sense while Jarvis is still listening or thinking.
  let live: Bool
  /// Done is only for the moment Jarvis is listening.
  let listening: Bool
  /// The microphone is off for a moment.
  var muted = false

  static let height: CGFloat = 40

  var body: some View {
    HStack(spacing: 8) {
      Link(destination: URL(string: "jarvisglasses://scan-card")!) {
        pill("Scan card", symbol: "person.text.rectangle")
      }
      .accessibilityHint("Opens Jarvis on the camera.")
      if live {
        if listening {
          Button(intent: DoneSpeakingIntent()) {
            pill("Done", symbol: "checkmark")
          }
          .buttonStyle(.plain)
          Button(intent: ToggleMicIntent()) {
            Image(systemName: muted ? "mic.slash.fill" : "mic.fill")
              .font(.system(size: 16, weight: .semibold))
              .foregroundStyle(muted ? Color.black : Color.white)
              .frame(width: Self.height, height: Self.height)
              .background(Circle().fill(muted ? Color.white : Color.white.opacity(0.16)))
              .overlay(Circle().strokeBorder(Color.white.opacity(0.3), lineWidth: 1))
              .contentTransition(.symbolEffect(.replace))
          }
          .buttonStyle(.plain)
          .accessibilityLabel(muted ? "Turn the microphone on" : "Turn the microphone off")
        }
        Button(intent: CancelTalkIntent()) {
          Image(systemName: "xmark")
            .font(.system(size: 16, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: Self.height, height: Self.height)
            .background(
              Circle().fill(
                LinearGradient(
                  colors: [Color(red: 0.89, green: 0.28, blue: 0.23), Color(red: 0.66, green: 0.10, blue: 0.06)],
                  startPoint: .topLeading, endPoint: .bottomTrailing)))
            .overlay(Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Cancel")
      }
    }
  }

  /// A glass pill: a soft fill with a bright top edge.
  private func pill(_ title: String, symbol: String) -> some View {
    Label(title, systemImage: symbol)
      .font(.system(.subheadline, design: .rounded).weight(.semibold))
      .foregroundStyle(.white)
      .lineLimit(1)
      .minimumScaleFactor(0.8)
      .frame(maxWidth: .infinity, minHeight: Self.height)
      .background(
        Capsule().fill(
          LinearGradient(
            colors: [Color.white.opacity(0.24), Color.white.opacity(0.08)],
            startPoint: .top, endPoint: .bottom)))
      .overlay(
        Capsule().strokeBorder(
          LinearGradient(
            colors: [Color.white.opacity(0.5), Color.white.opacity(0.08)],
            startPoint: .top, endPoint: .bottom),
          lineWidth: 1))
  }
}
