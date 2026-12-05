import Foundation
import JarvisCore

/// The recorded examples for silent mode, kept in a file on the phone, plus
/// the capture of one new example while the on-screen button is held.
@MainActor
final class SilentStore: ObservableObject {
  static let words = ["haan", "naa", "aage", "stop", "check"]
  /// How a word is said. The experiment compares all three.
  static let conditions = [("normal", "Normal"), ("whisper", "Whisper"), ("silent", "Silent")]
  /// Examples per word and condition the experiment asks for.
  static let target = 10
  /// Shorter than this is a slip of the finger, not a word.
  static let minSeconds = 0.3

  @Published var recordings: [Recording] = []
  @Published var isCapturing = false
  @Published var result: Evaluation?
  @Published var isEvaluating = false
  /// Outcome of the last hold: what was saved or what was guessed.
  @Published var message = "-"

  private var buffer: [MotionReading] = []
  private let file = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("silent-recordings.json")

  init() {
    if let data = try? Data(contentsOf: file),
      let saved = try? JSONDecoder().decode([Recording].self, from: data)
    {
      recordings = saved
    }
  }

  // MARK: Capture

  /// Called for every motion reading from the glasses.
  func add(_ reading: MotionReading) {
    // 20 seconds at 60 readings a second is far more than any word needs.
    if isCapturing && buffer.count < 1200 { buffer.append(reading) }
  }

  func begin() {
    buffer = []
    isCapturing = true
  }

  /// Ends the hold. Returns nil when it was too short or no motion arrived.
  private func end() -> [MotionReading]? {
    isCapturing = false
    guard let first = buffer.first, let last = buffer.last, last.t - first.t >= Self.minSeconds else {
      message = buffer.isEmpty ? "No motion data. Connect the glasses first." : "Too short, hold while you say the word."
      return nil
    }
    return buffer
  }

  /// Ends the hold and keeps it as an example of `word`.
  func endAndSave(word: String, condition: String) {
    guard let samples = end() else { return }
    recordings.append(Recording(word: word, condition: condition, samples: samples))
    result = nil
    message = String(format: "Saved %@ (%.1f s)", word, (samples.last?.t ?? 0) - (samples.first?.t ?? 0))
    save()
  }

  /// Ends the hold and guesses the word from the saved examples of `condition`.
  func endAndGuess(condition: String, set: FeatureSet) {
    guard let samples = end() else { return }
    let examples = recordings.filter { $0.condition == condition }
    Task.detached {
      let guess = TemplateClassifier(recordings: examples, set: set).classify(samples)
      await MainActor.run {
        if let guess {
          self.message = String(format: "Heard: %@ (confidence %.0f%%)", guess.word, guess.confidence * 100)
        } else {
          self.message = "No examples saved for this way of speaking yet."
        }
      }
    }
  }

  // MARK: Examples

  func count(word: String, condition: String) -> Int {
    recordings.filter { $0.word == word && $0.condition == condition }.count
  }

  func deleteLast(condition: String) {
    guard let index = recordings.lastIndex(where: { $0.condition == condition }) else { return }
    message = "Deleted the last \(recordings[index].word)"
    recordings.remove(at: index)
    result = nil
    save()
  }

  func deleteAll(condition: String) {
    recordings.removeAll { $0.condition == condition }
    result = nil
    message = "Deleted"
    save()
  }

  private func save() {
    do {
      try JSONEncoder().encode(recordings).write(to: file, options: .atomic)
    } catch {
      message = "Could not save: \(error.localizedDescription)"
    }
  }

  // MARK: Evaluation

  func evaluate(condition: String, set: FeatureSet) {
    let examples = recordings.filter { $0.condition == condition }
    isEvaluating = true
    Task.detached {
      let outcome = Evaluation.run(examples, set: set)
      await MainActor.run {
        self.isEvaluating = false
        self.result = outcome
        if outcome == nil { self.message = "Need at least 2 words with 2 examples each." }
      }
    }
  }
}
