// Reads a command while it is still being spoken. After about a second and a half the
// phone works out whether it is Gujarati; if so, the Gujarati words appear on screen as
// he speaks, and little is left to do when he stops.

import Foundation
import JarvisCore

@MainActor
final class LiveReading {
  private static let lastKey = "lastSpokenGujarati"
  private static let rate = Int(UtteranceAudio.rate)

  /// Nil until enough has been said to tell.
  private(set) var isGujarati: Bool?
  /// The Gujarati words so far.
  private(set) var text = ""
  private var checks = 0
  private var readUpTo = 0
  private var busy = false
  private var closed = false

  /// Until the language is known, the words on screen are the English recogniser's guess.
  /// After a Gujarati command that guess is most likely nonsense, so it is held back.
  var hidesEnglish: Bool {
    isGujarati ?? UserDefaults.standard.bool(forKey: Self.lastKey)
  }

  func close() { closed = true }

  /// Called often with the number of samples so far; reads again when enough is new.
  func follow(count: Int, audio: () -> [Float]) {
    guard !busy, !closed, count >= Self.rate * 3 / 2, count - readUpTo >= Self.rate * 7 / 10 else { return }
    // Nothing more to do for English: the recogniser shows those words itself.
    if isGujarati == false, checks >= 2 { return }
    busy = true
    readUpTo = count
    let samples = audio()
    Task {
      // A second look with more speech, because the first one had very little.
      if checks < 2 {
        let indian = await IndicHearing.shared.soundsIndian(samples)
        isGujarati = indian
        checks += 1
      }
      if isGujarati == true {
        let words = await IndicHearing.shared.transcribe(samples)
        if !closed, !words.isEmpty { text = words }
      }
      busy = false
    }
  }

  /// The whole sentence once he has stopped: Gujarati words, or nil for English.
  func finish(_ samples: [Float]) async -> String? {
    close()
    guard samples.count > Self.rate / 2 else { return nil }
    if isGujarati == nil || checks < 2 {
      isGujarati = await IndicHearing.shared.soundsIndian(samples)
    }
    let gujarati = isGujarati == true
    UserDefaults.standard.set(gujarati, forKey: Self.lastKey)
    guard gujarati else { return nil }
    let words = await IndicHearing.shared.transcribe(samples)
    return words.isEmpty ? nil : words
  }
}
