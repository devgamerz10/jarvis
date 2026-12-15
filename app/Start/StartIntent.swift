// Action Button / Shortcuts entry point: "Talk to Jarvis".
//
// Form chosen for the probe build: a plain `AppIntent` with
// `supportedModes = .background` and `authenticationPolicy = .alwaysAllowed`.
// - The plan says to try the plain intent first and only move to
//   `AudioRecordingIntent` if iOS refuses to record from the background.
//   `AudioRecordingIntent` (https://developer.apple.com/documentation/appintents/audiorecordingintent)
//   requires starting a Live Activity for the whole recording ("If you don't
//   start a Live Activity, the audio recording stops"), which needs a widget
//   extension target; that is the fallback, not the first try.
// - `openAppWhenRun` is deprecated in iOS 26; `supportedModes` replaces it
//   (https://developer.apple.com/documentation/appintents/intentmodes).
//   `.background` means the intent runs without bringing Jarvis forward, which is
//   exactly what we want to learn: can it record while locked.
// - `.alwaysAllowed` lets the intent run while the device is locked
//   (https://developer.apple.com/documentation/appintents/intentauthenticationpolicy).
//
// perform() records 5 seconds and writes the outcome to UserDefaults for the
// probe screen's "Locked start" row.

import AppIntents
import AVFoundation
import UIKit

struct StartIntent: AppIntent {
  static let title: LocalizedStringResource = "Talk to Jarvis"
  static let supportedModes: IntentModes = .background
  static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

  func perform() async throws -> some IntentResult {
    let foreground = await MainActor.run {
      UIApplication.shared.applicationState == .active
    }
    LockedStartLog.save(
      foreground: foreground,
      outcome: LockedStartLog.Outcome(audioArrived: false, detail: "started a conversation (audio not measured here)"))
    await MainActor.run { AppRuntime.shared.conversation.start() }
    // Stay alive until the conversation ends, or iOS may suspend the app mid-sentence.
    for _ in 0..<240 {
      try? await Task.sleep(nanoseconds: 500_000_000)
      let idle = await MainActor.run { AppRuntime.shared.conversation.phase == .idle }
      if idle { break }
    }
    return .result()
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
      Form: plain AppIntent, supportedModes .background
      """
  }
}
