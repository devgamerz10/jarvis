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
  private(set) var isGujarati: Bool? = SpokenLanguage.chosen.forcedGujarati
  /// Set when the button by the mic holds the language: then nothing is judged.
  private let forced = SpokenLanguage.chosen.forcedGujarati != nil
  /// The Gujarati words so far.
  private(set) var text = ""
  /// How much speech the language was judged on. Under four seconds the judgement is
  /// not safe yet, so it is made again as more is said.
  private var judgedOn = 0
  private static let sure = rate * 4
  private var readUpTo = 0
  /// How much speech `text` covers.
  private var textCovers = 0
  private var reading: Task<Void, Never>?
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
    if isGujarati == false, judgedOn >= Self.sure { return }
    busy = true
    readUpTo = count
    let samples = audio()
    reading = Task {
      await judge(samples)
      if isGujarati == true {
        let words = await IndicHearing.shared.transcribe(samples)
        if !words.isEmpty {
          text = words
          textCovers = samples.count
        }
      }
      busy = false
    }
  }

  private func judge(_ samples: [Float]) async {
    guard !forced else { return }
    guard isGujarati == nil || judgedOn < Self.sure else { return }
    isGujarati = await IndicHearing.shared.soundsGujarati(samples)
    judgedOn = samples.count
  }

  /// The whole sentence once he has stopped: Gujarati words, or nil for English.
  /// `spoken` is how many of the samples came before he went quiet.
  func finish(_ samples: [Float], spoken: Int) async -> String? {
    close()
    await reading?.value
    guard samples.count > Self.rate / 2 else { return nil }
    // Judged on everything he said already: what came after is only quiet.
    if judgedOn < min(samples.count, spoken + Self.rate / 5) { await judge(samples) }
    let gujarati = isGujarati == true
    if !forced { UserDefaults.standard.set(gujarati, forKey: Self.lastKey) }
    guard gujarati else { return nil }
    // The last reading already heard everything he said: no need to read it again.
    if !text.isEmpty, textCovers >= spoken + Self.rate / 5 { return text }
    let words = await IndicHearing.shared.transcribe(samples)
    return words.isEmpty ? nil : words
  }
}
