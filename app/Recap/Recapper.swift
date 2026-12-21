// Turns a meeting transcript into summary bullets and action items with the
// on-device model. Long transcripts go in chunks of about 6,000 characters; each
// chunk gives a few bullets and its actions, then one more pass turns all of
// them into at most six bullets and one list of actions. Every call uses a fresh
// session, so the context never fills. The model never decides a date, a time
// or an amount: it only writes summaries of what was said.

import Foundation
import FoundationModels
import JarvisCore

@Generable
struct RecapChunkNotes {
  @Guide(description: "Three to five short bullet points: what was discussed and decided in this part of the meeting. One plain sentence each, no list marks.")
  var points: [String]

  @Guide(description: "Tasks someone agreed to do in this part, one short sentence each, naming who will do it when that was said. Empty when there are none.")
  var actions: [String]
}

@Generable
struct RecapFinalNotes {
  @Guide(description: "At most six short bullet points that summarise the whole meeting. One plain sentence each, no list marks.")
  var points: [String]

  @Guide(description: "Every task agreed in the meeting, each listed once, one short sentence each. Empty when there are none.")
  var actions: [String]
}

struct Recapper {
  struct Result {
    var summary: [String]
    var actions: [String]
    /// Set when no summary could be made; the screen shows it.
    var note: String?

    static let failed = Result(summary: [], actions: [], note: RecapPhrases.summaryUnavailable)
  }

  static let chunkCharacters = 6000
  static let maxPoints = 6
  /// The longest one model call may take before the summary is given up.
  static let answerCeiling: UInt64 = 90_000_000_000

  static var isAvailable: Bool {
    if case .available = SystemLanguageModel.default.availability { return true }
    return false
  }

  func summarise(_ transcript: String, gujarati: Bool = false) async -> Result {
    let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return .failed }
    if gujarati, let local = await Brain.shared.notes(from: text) {
      return finish(points: local.points, actions: local.tasks)
    }
    guard Self.isAvailable else { return .failed }

    // Gujarati letters cost the model several times more room than English ones.
    let chunks = Chunker.chunks(of: text, maxCharacters: gujarati ? Self.chunkCharacters / 4 : Self.chunkCharacters)
    var points: [String] = []
    var actions: [String] = []
    for (index, chunk) in chunks.enumerated() {
      guard let partNotes = await notes(for: chunk, part: index + 1, of: chunks.count, gujarati: gujarati) else { return .failed }
      points += RecapMerge.clean(partNotes.points)
      actions += RecapMerge.clean(partNotes.actions)
    }

    // One chunk: its bullets are the summary; no second pass.
    if chunks.count == 1 {
      return finish(points: points, actions: actions)
    }

    // Combine. If the bullets themselves are too long for one call, combine them
    // in groups first, a few rounds at most.
    var rounds = 0
    while Self.lines(points).count > Self.chunkCharacters && rounds < 3 {
      var shorter: [String] = []
      for group in Chunker.chunks(of: Self.lines(points), maxCharacters: Self.chunkCharacters) {
        guard let groupNotes = await combine(points: group, actions: "") else { return .failed }
        shorter += RecapMerge.clean(groupNotes.points)
      }
      points = shorter
      rounds += 1
    }

    let allActions = RecapMerge.dedupe(actions)
    guard let merged = await combine(points: Self.lines(points), actions: Self.lines(allActions)) else {
      return .failed
    }
    let finalActions = RecapMerge.clean(merged.actions)
    // Keep the chunk actions if the model dropped every one of them.
    return finish(
      points: RecapMerge.clean(merged.points),
      actions: finalActions.isEmpty ? allActions : finalActions)
  }

  /// What each person said they would do. Nil when no model could read the meeting.
  func promises(in recap: Recap) async -> [RecapPromise]? {
    guard recap.hasVoices else { return nil }
    let prompts = Promises.prompts(for: recap)
    guard let answers = await Brain.shared.answers(to: prompts) else { return nil }
    return Promises.read(answers, recap: recap, calendar: .current)
  }

  private func finish(points: [String], actions: [String]) -> Result {
    let summary = Array(RecapMerge.dedupe(points).prefix(Self.maxPoints))
    guard !summary.isEmpty else { return .failed }
    return Result(summary: summary, actions: RecapMerge.dedupe(actions), note: nil)
  }

  /// Each bullet as its own sentence, so the chunker can split between them.
  private static func lines(_ items: [String]) -> String {
    items.map { item in
      let trimmed = item.trimmingCharacters(in: .whitespacesAndNewlines)
      guard let last = trimmed.last else { return trimmed }
      return ".!?".contains(last) ? trimmed : trimmed + "."
    }
    .joined(separator: " ")
  }

  private func notes(for chunk: String, part: Int, of total: Int, gujarati: Bool) async -> RecapChunkNotes? {
    let language = gujarati
      ? "The transcript is in Gujarati, with English words spelt in Gujarati letters. Write the notes in English.\n"
      : ""
    let prompt = language + "Transcript, part \(part) of \(total):\n\(chunk)"
    return await Self.withinCeiling {
      let session = LanguageModelSession(
        instructions: """
          You write meeting notes from a spoken transcript made by speech recognition, \
          so expect small mistakes in the words.
          Write three to five short bullet points about what was discussed and decided, \
          and list any tasks someone agreed to do.
          Use only what is in the transcript. Do not invent names, dates, times or amounts; \
          copy them exactly as spoken.
          """
      )
      return try await session.respond(to: prompt, generating: RecapChunkNotes.self).content
    }
  }

  private func combine(points: String, actions: String) async -> RecapFinalNotes? {
    let prompt = actions.isEmpty
      ? "Bullet points:\n\(points)"
      : "Bullet points:\n\(points)\n\nTasks:\n\(actions)"
    return await Self.withinCeiling {
      let session = LanguageModelSession(
        instructions: """
          You are given bullet points written from consecutive parts of one meeting.
          Merge them into at most six short bullet points for the whole meeting, \
          and give every agreed task once, removing repeats.
          Use only what is given. Do not invent names, dates, times or amounts; \
          copy them exactly as written.
          """
      )
      return try await session.respond(to: prompt, generating: RecapFinalNotes.self).content
    }
  }

  /// Runs one model call against the clock. Nil when the model fails or stalls past
  /// the ceiling, so a stuck model cannot leave the summary spinning for ever.
  private static func withinCeiling<Notes: Sendable>(
    _ ask: @escaping @Sendable () async throws -> Notes
  ) async -> Notes? {
    // Not a task group: a group waits for every child, so a model that ignores
    // cancellation would still hold the summary up.
    let race = CeilingRace<Notes>()
    let work = Task {
      let notes = try? await ask()
      race.finish(notes)
    }
    let clock = Task {
      try? await Task.sleep(nanoseconds: answerCeiling)
      race.finish(nil)
    }
    let first = await withCheckedContinuation { race.wait($0) }
    work.cancel()
    clock.cancel()
    return first
  }
}

/// The first answer wins; later ones are dropped.
final class CeilingRace<Notes: Sendable>: @unchecked Sendable {
  private let lock = NSLock()
  private var waiter: CheckedContinuation<Notes?, Never>?
  private var result: Notes??

  func wait(_ continuation: CheckedContinuation<Notes?, Never>) {
    lock.lock()
    if let result {
      lock.unlock()
      continuation.resume(returning: result)
      return
    }
    waiter = continuation
    lock.unlock()
  }

  func finish(_ notes: Notes?) {
    lock.lock()
    if result != nil {
      lock.unlock()
      return
    }
    result = .some(notes)
    let waiting = waiter
    waiter = nil
    lock.unlock()
    waiting?.resume(returning: notes)
  }
}
