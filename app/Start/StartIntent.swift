// Action Button / Shortcuts entry point: "Talk to Jarvis".
//
// - `AudioRecordingIntent` is Apple's route for recording from a button. Recording
//   stops unless a Live Activity runs alongside it, and only a `LiveActivityIntent`
//   may start one from the background, so this is both (see Island.swift).
//   https://developer.apple.com/documentation/appintents/audiorecordingintent
// - `openAppWhenRun` is deprecated in iOS 26; `supportedModes` replaces it
//   (https://developer.apple.com/documentation/appintents/intentmodes).
//   `.background` means the intent runs without bringing Jarvis forward.
// - `.alwaysAllowed` lets the intent run while the device is locked
//   (https://developer.apple.com/documentation/appintents/intentauthenticationpolicy).

import AppIntents
import AVFoundation
import UIKit

struct StartIntent: AudioRecordingIntent, LiveActivityIntent {
  static let title: LocalizedStringResource = "Talk to Jarvis"
  // Background first; the foreground is the way out when iOS refuses the microphone there.
  static let supportedModes: IntentModes = [.background, .foreground(.dynamic)]
  static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

  func perform() async throws -> some IntentResult {
    let foreground = await MainActor.run {
      UIApplication.shared.applicationState == .active
    }
    LockedStartLog.save(
      foreground: foreground,
      outcome: LockedStartLog.Outcome(audioArrived: false, detail: "started a conversation (audio not measured here)"))
    await MainActor.run { AppRuntime.shared.island.begin() }
    if !foreground, await !Self.microphoneOpens() {
      // iOS would not give a background app the microphone. On screen it always may.
      try? await continueInForeground(alwaysConfirm: false)
      for _ in 0..<30 {
        if await MainActor.run(body: { UIApplication.shared.applicationState == .active }) { break }
        try? await Task.sleep(nanoseconds: 100_000_000)
      }
    }
    await MainActor.run {
      AppRuntime.shared.conversation.start(cue: .ding)
    }
    // Stay alive until the conversation has ended and its result has been shown,
    // or iOS may suspend the app mid-sentence.
    for _ in 0..<240 {
      try? await Task.sleep(nanoseconds: 500_000_000)
      let idle = await MainActor.run {
        AppRuntime.shared.conversation.phase == .idle && !AppRuntime.shared.island.isShowing
      }
      if idle { break }
    }
    return .result()
  }
}

extension StartIntent {
  /// Tries the audio session for about a second: the Live Activity needs a moment
  /// before iOS lets the microphone open. Left open on success, for the conversation.
  @MainActor
  fileprivate static func microphoneOpens() async -> Bool {
    // A conversation or a meeting already has it.
    if AppRuntime.shared.conversation.phase != .idle || AppRuntime.shared.recaps.isRecording { return true }
    for attempt in 0..<10 {
      if (try? VoiceSession.open()) != nil { return true }
      if attempt < 9 { try? await Task.sleep(nanoseconds: 120_000_000) }
    }
    return false
  }
}

/// Lets the Action Button and the Shortcuts app find the intent.
struct JarvisShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: StartIntent(),
      phrases: ["Talk to \(.applicationName)"],
      shortTitle: "Talk to Jarvis",
      systemImageName: "waveform"
    )
  }
}

/// Where the intent leaves its last result for the probe screen.
enum LockedStartLog {
  struct Outcome {
    var audioArrived: Bool
    var detail: String
  }

  private static let timeKey = "probe.lockedStart.time"
  private static let foregroundKey = "probe.lockedStart.foreground"
  private static let audioKey = "probe.lockedStart.audio"
  private static let detailKey = "probe.lockedStart.detail"

  static func recordFiveSeconds() async -> Outcome {
    let recorder = MicRecorder()
    do {
      let route = try Mic.openSession()
      let format = try recorder.start()
      try? await Task.sleep(nanoseconds: 5_000_000_000)
      recorder.stop()
      Mic.close()
      let frames = recorder.framesReceived
      let detail = "input \(route.name) (bluetooth: \(route.isBluetooth)), "
        + "\(Int(format.sampleRate)) Hz, frames \(frames), peak "
        + String(format: "%.3f", recorder.peak)
      return Outcome(audioArrived: frames > 0, detail: detail)
    } catch {
      recorder.stop()
      Mic.close()
      return Outcome(audioArrived: false, detail: "error: \(error.localizedDescription)")
    }
  }

  static func save(foreground: Bool, outcome: Outcome) {
    let defaults = UserDefaults.standard
    defaults.set(Date(), forKey: timeKey)
    defaults.set(foreground, forKey: foregroundKey)
    defaults.set(outcome.audioArrived, forKey: audioKey)
    defaults.set(outcome.detail, forKey: detailKey)
  }

  /// Text for the probe row.
  static func lastResult() -> String {
    let defaults = UserDefaults.standard
    guard let time = defaults.object(forKey: timeKey) as? Date else {
      return "Never run. Assign the Action Button to \"Talk to Jarvis\" "
        + "(Settings > Action Button > Shortcut), lock the phone and press it."
    }
    let when = DateFormatter.localizedString(from: time, dateStyle: .short, timeStyle: .medium)
    return """
      Last run: \(when)
      App was foreground: \(defaults.bool(forKey: foregroundKey))
      Audio arrived: \(defaults.bool(forKey: audioKey))
      \(defaults.string(forKey: detailKey) ?? "")
      Form: AudioRecordingIntent with a Live Activity
      """
  }
}
