// The buttons on the Dynamic Island and the Lock Screen card. iOS runs these in
// the app; the widget extension has stand-ins under the same names
// (live/IslandButtons.swift).

import AppIntents
import JarvisCore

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

/// The meeting button: stops listening for a command and starts recording a meeting recap.
struct StartRecapIntent: AudioRecordingIntent, LiveActivityIntent {
  static let title: LocalizedStringResource = "Start a meeting recap"
  static let isDiscoverable = false
  static let supportedModes: IntentModes = .background
  static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

  func perform() async throws -> some IntentResult {
    let runtime = await MainActor.run { AppRuntime.shared }
    // A second tap while the first is still starting does nothing.
    if await MainActor.run(body: { runtime.recaps.isRecording || runtime.recaps.isStarting }) { return .result() }
    await MainActor.run {
      runtime.island.note = LiveState(stage: .thinking, label: "Starting the meeting")
      runtime.conversation.cancel()
    }
    // The cancelled conversation lets go of the microphone a moment later; starting
    // before that leaves the recording with no sound.
    try? await Task.sleep(nanoseconds: 700_000_000)
    let sentence = await runtime.recaps.start(title: nil)
    await MainActor.run {
      // Nobody is showing notes any more: leave nothing behind for the next conversation.
      guard runtime.island.isShowing, runtime.island.note != nil else { return }
      runtime.island.note = runtime.recaps.isRecording
        ? LiveState(stage: .done, label: "Meeting recording", text: "Say \u{201C}stop meeting\u{201D} when it ends.")
        : LiveState(stage: .trouble, label: "Not started", text: sentence)
    }
    return .result()
  }
}

/// "Stop" while a meeting records: stops it, writes the summary and saves the recap.
struct StopRecapIntent: LiveActivityIntent {
  static let title: LocalizedStringResource = "Stop the meeting recap"
  static let isDiscoverable = false
  static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

  func perform() async throws -> some IntentResult {
    let runtime = await MainActor.run { AppRuntime.shared }
    let recording = await MainActor.run { () -> Bool in
      guard runtime.recaps.isRecording else { return false }
      runtime.island.note = LiveState(stage: .thinking, label: "Saving the meeting")
      return true
    }
    guard recording else { return .result() }
    let sentence = await runtime.recaps.stop()
    await MainActor.run {
      guard runtime.island.isShowing, runtime.island.note != nil else { return }
      runtime.island.note = LiveState(stage: .done, label: "Meeting saved", text: sentence)
    }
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
