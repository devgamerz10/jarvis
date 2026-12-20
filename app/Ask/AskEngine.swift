// Ask Jarvis: one short answer to a question about the owner's own business,
// with the stored things it came from. Totals, contact details and counts are
// answered by rule. Everything else is found by word matching; the on-device
// model only puts the found facts into a sentence, and its sentence is dropped
// if it holds a number the facts do not. Without the model, the best fact is
// read out as it stands.

import Combine
import Foundation
import FoundationModels
import JarvisCore

@Generable
struct AskReply {
  @Guide(description: "True only when the facts given answer the question.")
  var answered: Bool

  @Guide(description: "The answer to speak aloud: one or two short sentences made only from the facts. Empty when they do not answer the question.")
  var sentence: String
}

struct AskAnswer: Equatable {
  /// What is spoken and shown, about forty words at most.
  var sentence: String
  /// The facts the answer came from, best first, four at most.
  var sources: [Fact]
  /// False when nothing stored answers the question. `sources` may then hold the nearest facts.
  var found: Bool
}

/// One question and its answer, for the screen.
struct AskTurn: Identifiable, Equatable {
  let id = UUID()
  var question: String
  var answer: AskAnswer
  var askedAt: Date
}

@MainActor
final class AskEngine: ObservableObject {
  /// Newest first, twenty at most. Kept in memory only.
  @Published private(set) var history: [AskTurn] = []
  /// The question being answered, for the screen's waiting row.
  @Published private(set) var asking: String?

  static let maxSources = 4
  static let maxHistory = 20
  /// The longest the model may take to word an answer before a fact is read out instead.
  static let answerCeiling: UInt64 = 20_000_000_000
  static let nothingFound =
    "I have nothing about that yet. Save a note, a client note or a meeting recap, and I can answer next time."

  static var modelAvailable: Bool {
    if case .available = SystemLanguageModel.default.availability { return true }
    return false
  }

  private let items: ItemStore
  private let clients: ClientStore
  private let cards: CardStore
  private let recaps: RecapStore
  private let money: MoneyStore
  private let ideas: IdeaStore

  init(
    items: ItemStore, clients: ClientStore, cards: CardStore, recaps: RecapStore, money: MoneyStore,
    ideas: IdeaStore
  ) {
    self.items = items
    self.clients = clients
    self.cards = cards
    self.recaps = recaps
    self.money = money
    self.ideas = ideas
  }

  /// Four questions to tap while the screen is still empty, one of them about a saved client.
  var examples: [String] {
    let about = clients.sortedClients.first.map { "What do I know about \($0.name)?" }
    return [
      about ?? "How many clients do I have?",
      "What did we decide in the last meeting?",
      "What are my open follow-ups?",
      "How much did I spend this month?",
    ]
  }

  /// Answers a question and adds it to the history.
  func answer(_ question: String) async -> AskAnswer {
    let asked = question.trimmingCharacters(in: .whitespacesAndNewlines)
    let now = Date()
    asking = asked
    let answer = await compose(asked, now: now, calendar: .current)
    asking = nil
    history.insert(AskTurn(question: asked, answer: answer, askedAt: now), at: 0)
    if history.count > Self.maxHistory { history.removeLast(history.count - Self.maxHistory) }
    return answer
  }

  /// For a spoken sentence: nil when nothing at all is saved about it, so the sentence
  /// can go on to the reminder flow, which answers the questions about the day.
  func voiceAnswer(_ question: String) async -> AskAnswer? {
    let asked = question.trimmingCharacters(in: .whitespacesAndNewlines)
    let now = Date()
    asking = asked
    let answer = await compose(asked, now: now, calendar: .current)
    asking = nil
    if !answer.found && answer.sources.isEmpty { return nil }
    history.insert(AskTurn(question: asked, answer: answer, askedAt: now), at: 0)
    if history.count > Self.maxHistory { history.removeLast(history.count - Self.maxHistory) }
    return answer
  }

  private func compose(_ question: String, now: Date, calendar: Calendar) async -> AskAnswer {
    let library = currentLibrary(now: now, calendar: calendar)
    if let rule = Knowledge.ruleAnswer(question, in: library, now: now, calendar: calendar) {
      return AskAnswer(sentence: rule.sentence, sources: Array(rule.sources.prefix(Self.maxSources)), found: true)
    }

    // Long transcripts make many passages; the search stays off the main thread.
    let limit = Self.maxSources
    let matches = await Task.detached(priority: .userInitiated) {
      Knowledge.search(question, in: Knowledge.facts(from: library), now: now, limit: limit)
    }.value
    let sources = matches.map(\.fact)
    guard let best = sources.first else {
      return AskAnswer(sentence: Self.nothingFound, sources: [], found: false)
    }

    let readOut = Knowledge.shortened(Knowledge.readOut(best, now: now, calendar: calendar))
    let lines = sources.map { Knowledge.line(for: $0, now: now, calendar: calendar) }
    guard let reply = await Self.worded(question, lines: lines) else {
      return AskAnswer(sentence: readOut, sources: sources, found: true)
    }
    if !reply.answered {
      // The model read the facts and they do not say; the nearest ones stay on screen.
      let nearest = "\(best.title), \(Knowledge.whenPhrase(for: best, now: now, calendar: calendar))"
      return AskAnswer(
        sentence: "Your notes do not say. The nearest thing I have is \(nearest).", sources: sources, found: false)
    }
    let sentence = reply.sentence.trimmingCharacters(in: .whitespacesAndNewlines)
    // A number, date or amount the facts do not hold is never spoken.
    guard !sentence.isEmpty, Knowledge.numbersHold(in: sentence, from: lines.joined(separator: "\n")) else {
      return AskAnswer(sentence: readOut, sources: sources, found: true)
    }
    return AskAnswer(sentence: Knowledge.shortened(sentence), sources: sources, found: true)
  }

  /// Everything stored, as it is right now. A repeating item is given at its current occurrence.
  private func currentLibrary(now: Date, calendar: Calendar) -> Knowledge.Library {
    Knowledge.Library(
      clients: clients.clients,
      notes: clients.notes,
      cards: cards.cards.map { Knowledge.Card(id: $0.id, fields: $0.fields, scannedAt: $0.scannedAt) },
      recaps: recaps.recaps,
      items: Recurrence.rollForward(items.items, now: now, calendar: calendar),
      ideas: ideas.ideas,
      entries: money.entries)
  }

  /// The model's wording of the facts; nil when it is unavailable, fails or is too slow.
  private static func worded(_ question: String, lines: [String]) async -> AskReply? {
    guard modelAvailable else { return nil }
    let numbered = lines.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
    let prompt = "Question: \(question)\n\nFacts:\n\(numbered)"
    return await withinCeiling {
      let session = LanguageModelSession(
        instructions: """
          You answer a business owner's question for a voice assistant, using only the numbered facts given. \
          The facts are his own saved notes, clients, meeting summaries and money entries.
          Answer in one or two short spoken sentences, in plain words, speaking to him as "you".
          If the facts do not answer the question, set answered to false and leave the sentence empty. \
          Never guess.
          Never state a number, date, time or amount that is not copied exactly from a fact, \
          and never add up or work out a figure yourself.
          """
      )
      return try await session.respond(to: prompt, generating: AskReply.self).content
    }
  }

  /// Runs one model call against the clock, as the recap summary does.
  private static func withinCeiling<Reply: Sendable>(
    _ ask: @escaping @Sendable () async throws -> Reply
  ) async -> Reply? {
    let ceiling = answerCeiling
    // Not a task group: that would wait for a model that ignores cancellation.
    let race = CeilingRace<Reply>()
    let work = Task { race.finish(try? await ask()) }
    let clock = Task {
      try? await Task.sleep(nanoseconds: ceiling)
      race.finish(nil)
    }
    let first = await withCheckedContinuation { race.wait($0) }
    work.cancel()
    clock.cancel()
    return first
  }
}
