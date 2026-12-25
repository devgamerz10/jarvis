// The Dynamic Island's buttons, under the mascot while Jarvis listens inside the app:
// scan a card, start a meeting, Done, the microphone, the language it listens for, and a red cancel.

import SwiftUI

struct TalkControls: View {
  let listening: Bool
  let muted: Bool
  /// Hidden while a meeting already records.
  let canStartMeeting: Bool
  let onScan: () -> Void
  let onMeeting: () -> Void
  let onDone: () -> Void
  let onMic: () -> Void
  let onCancel: () -> Void
  /// Auto, English or Gujarati; read when the next command starts.
  @AppStorage(SpokenLanguage.key) private var language = SpokenLanguage.auto.rawValue

  private static let size: CGFloat = 52
  private static let doneSize: CGFloat = 68

  var body: some View {
    HStack(alignment: .top, spacing: 0) {
      control("Scan card", symbol: "viewfinder", action: onScan)
      if canStartMeeting {
        control("Meeting", symbol: "person.2.wave.2.fill", action: onMeeting)
      }
      if listening {
        control("Done", symbol: "checkmark", look: .main, action: onDone)
        control(
          muted ? "Mic off" : "Mic on", symbol: muted ? "mic.slash.fill" : "mic.fill",
          look: muted ? .lit : .plain, action: onMic)
        languageControl
      }
      control("Cancel", symbol: "xmark", look: .stop, action: onCancel)
    }
    .frame(maxWidth: .infinity)
  }

  /// One tap moves Auto → English → Gujarati → Auto.
  private var languageControl: some View {
    let current = SpokenLanguage(rawValue: language) ?? .auto
    return control(
      current.title, symbol: current == .auto ? "globe" : "character.bubble.fill",
      look: current == .auto ? .plain : .lit
    ) { language = current.next.rawValue }
  }

  private enum Look { case plain, lit, main, stop }

  private func control(
    _ title: String, symbol: String, look: Look = .plain, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      VStack(spacing: Theme.Space.x6) {
        Image(systemName: symbol)
          .font(.system(size: look == .main ? 26 : 20, weight: .semibold))
          .foregroundStyle(ink(look))
          .frame(
            width: look == .main ? Self.doneSize : Self.size,
            height: look == .main ? Self.doneSize : Self.size)
          .background(Circle().fill(fill(look)))
          .overlay(Circle().strokeBorder(Color.white.opacity(0.26), lineWidth: 1))
          .frame(height: Self.doneSize)
        Text(title)
          .textRole(.meta)
          .foregroundStyle(Theme.soft)
          .lineLimit(1)
          .minimumScaleFactor(0.8)
      }
      .frame(maxWidth: .infinity)
      .contentShape(Rectangle())
    }
    .buttonStyle(PressStyle())
    .accessibilityLabel(title)
  }

  private func ink(_ look: Look) -> Color {
    look == .main || look == .lit ? Theme.onAccent : .white
  }

  private func fill(_ look: Look) -> Color {
    switch look {
    case .plain: return Color.white.opacity(0.14)
    case .lit: return .white
    case .main: return Theme.accent
    case .stop: return Color(red: 0.78, green: 0.2, blue: 0.16)
    }
  }
}
