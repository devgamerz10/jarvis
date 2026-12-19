// The buttons on the Dynamic Island and the Lock Screen card. iOS runs these in
// the app; the widget extension has stand-ins under the same names
// (live/IslandButtons.swift).

import AppIntents

/// "Done": Jarvis stops listening and works with what it has heard.
struct DoneSpeakingIntent: LiveActivityIntent {
  static let title: LocalizedStringResource = "Done speaking"
  static let isDiscoverable = false
  static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

  func perform() async throws -> some IntentResult {
    await MainActor.run { AppRuntime.shared.listener.finishNow() }
    return .result()
  }
}

/// The microphone button: off for a noisy moment, on again with the next tap.
struct ToggleMicIntent: LiveActivityIntent {
  static let title: LocalizedStringResource = "Microphone on or off"
  static let isDiscoverable = false
  static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

  func perform() async throws -> some IntentResult {
    await MainActor.run { AppRuntime.shared.listener.toggleMic() }
    return .result()
  }
}

/// The red button: stop, save nothing.
struct CancelTalkIntent: LiveActivityIntent {
  static let title: LocalizedStringResource = "Cancel"
  static let isDiscoverable = false
  static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

  func perform() async throws -> some IntentResult {
    await MainActor.run { AppRuntime.shared.conversation.cancel() }
    return .result()
  }
}
