// The row of round buttons under the mascot: scan a card, start a meeting recap,
// a blue Done, the microphone and a red cancel.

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

struct StartRecapIntent: AudioRecordingIntent, LiveActivityIntent {
  static let title: LocalizedStringResource = "Start a meeting recap"
  static let isDiscoverable = false
  static let supportedModes: IntentModes = .background
  static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed
  func perform() async throws -> some IntentResult { .result() }
}

struct StopRecapIntent: LiveActivityIntent {
  static let title: LocalizedStringResource = "Stop the meeting recap"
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
  /// Set while a meeting records: the row becomes a running clock and a Stop button.
  var recordingSince: Date?
  /// The Lock Screen card is blue, so there Done is white.
  var onBlue = false

  static let height: CGFloat = 40

  private var doneInk: Color {
    onBlue ? Color(red: 12 / 255, green: 31 / 255, blue: 181 / 255) : .white
  }

  private var doneFill: [Color] {
    if onBlue { return [.white, .white] }
    return [Color(red: 64 / 255, green: 156 / 255, blue: 1), Color(red: 10 / 255, green: 100 / 255, blue: 230 / 255)]
  }

  var body: some View {
    if let recordingSince {
      HStack(spacing: 10) {
        HStack(spacing: 6) {
          Circle()
            .fill(Color(red: 1, green: 0.27, blue: 0.23))
            .frame(width: 9, height: 9)
          Text(timerInterval: recordingSince...Date.distantFuture, countsDown: false)
            .font(.system(.subheadline, design: .rounded).weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity, minHeight: Self.height)
        .background(Capsule().fill(Color.white.opacity(0.12)))
        .accessibilityLabel("Recording time")
        Button(intent: StopRecapIntent()) {
          Label("Stop", systemImage: "stop.fill")
            .font(.system(.subheadline, design: .rounded).weight(.bold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: Self.height)
            .background(
              Capsule().fill(
                LinearGradient(
                  colors: [Color(red: 0.89, green: 0.28, blue: 0.23), Color(red: 0.66, green: 0.10, blue: 0.06)],
                  startPoint: .top, endPoint: .bottom)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Stop the meeting and save it")
      }
    } else {
      talkRow
    }
  }

  private var talkRow: some View {
    HStack(spacing: 0) {
      Link(destination: URL(string: "jarvisglasses://scan-card")!) {
        if live {
          round("viewfinder", filled: false)
        } else {
          pill("Scan a card", symbol: "viewfinder", strong: false)
        }
      }
      .accessibilityLabel("Scan a business card")
      .accessibilityHint("Opens Jarvis on the camera.")
      if live {
        Spacer(minLength: 6)
        Button(intent: StartRecapIntent()) {
          round("person.2.wave.2.fill", filled: false)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Start a meeting recap")
        if listening {
          Spacer(minLength: 6)
          Button(intent: DoneSpeakingIntent()) {
            Label("Done", systemImage: "checkmark")
              .font(.system(.subheadline, design: .rounded).weight(.bold))
              .foregroundStyle(doneInk)
              .frame(width: 92, height: Self.height)
              .background(
                Capsule().fill(
                  LinearGradient(
                    colors: doneFill,
                    startPoint: .top, endPoint: .bottom)))
              .overlay(Capsule().strokeBorder(Color.white.opacity(0.3), lineWidth: 1))
          }
          .buttonStyle(.plain)
          .accessibilityLabel("Done speaking")
          Spacer(minLength: 6)
          Button(intent: ToggleMicIntent()) {
            round(muted ? "mic.slash.fill" : "mic.fill", filled: muted)
              .contentTransition(.symbolEffect(.replace))
          }
          .buttonStyle(.plain)
          .accessibilityLabel(muted ? "Turn the microphone on" : "Turn the microphone off")
        }
        Spacer(minLength: 6)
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

  /// A round glass button with one symbol; filled white when it is switched on.
  private func round(_ symbol: String, filled: Bool) -> some View {
    Image(systemName: symbol)
      .font(.system(size: 18, weight: .semibold))
      .foregroundStyle(filled ? Color.black : Color.white)
      .frame(width: Self.height, height: Self.height)
      .background(
        Circle().fill(
          LinearGradient(
            colors: filled ? [Color.white, Color.white] : [Color.white.opacity(0.2), Color.white.opacity(0.12)],
            startPoint: .top, endPoint: .bottom)))
      .overlay(Circle().strokeBorder(Color.white.opacity(0.3), lineWidth: 1))
  }

  /// A pill with a bright top edge: blue for the main action, glass otherwise.
  private func pill(_ title: String, symbol: String, strong: Bool) -> some View {
    let top = strong ? Color(red: 64 / 255, green: 156 / 255, blue: 1) : Color.white.opacity(0.24)
    let bottom = strong ? Color(red: 10 / 255, green: 100 / 255, blue: 230 / 255) : Color.white.opacity(0.08)
    return pillBody(title, symbol: symbol, top: top, bottom: bottom)
  }

  private func pillBody(_ title: String, symbol: String, top: Color, bottom: Color) -> some View {
    Label(title, systemImage: symbol)
      .font(.system(.subheadline, design: .rounded).weight(.semibold))
      .foregroundStyle(.white)
      .lineLimit(1)
      .minimumScaleFactor(0.8)
      .frame(maxWidth: .infinity, minHeight: Self.height)
      .background(
        Capsule().fill(
          LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom)))
      .overlay(
        Capsule().strokeBorder(
          LinearGradient(
            colors: [Color.white.opacity(0.5), Color.white.opacity(0.08)],
            startPoint: .top, endPoint: .bottom),
          lineWidth: 1))
  }
}
