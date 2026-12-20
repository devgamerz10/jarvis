import Foundation
import FoundationModels
import JarvisCore

protocol Understanding {
  /// Called as listening starts, so the model is awake when the sentence ends.
  func wakeUp()
  func understand(_ text: String) async -> (kind: HeardKind, title: String, leadMinutes: Int?)
  /// One or two sentences that say `facts` in answer to `question`; nil when not possible.
  func wordAnswer(to question: String, facts: String) async -> String?
}

extension Understanding {
  func wakeUp() {}
  func wordAnswer(to question: String, facts: String) async -> String? { nil }
}

/// The kinds the model may answer with (guided generation). Mirrors HeardKind.
@Generable
enum SpokenKind {
  case reminder
  case meeting
  case note
  case question
  case change
  case delete
  case markDone
  case cancelLast
  case unknown
}

@Generable
struct SpokenRequest {
  @Guide(description: "What the user wants done.")
  var kind: SpokenKind

  @Guide(description: "The subject only, in a few words, with no date, day, time or repeat words. For change, delete and markDone: the name of the existing item.")
  var title: String

  @Guide(description: "For a meeting: how many minutes before it the user asked to be alerted. 0 when the user did not say.")
  var leadMinutes: Int
}

@Generable
struct SpokenAnswer {
  @Guide(description: "The answer to speak aloud: one or two short sentences.")
  var sentence: String
}

struct Understander: Understanding {
  static var isAvailable: Bool {
    if case .available = SystemLanguageModel.default.availability { return true }
    return false
  }

  func wakeUp() {
    guard Self.isAvailable else { return }
    LanguageModelSession().prewarm()
  }

  func understand(_ text: String) async -> (kind: HeardKind, title: String, leadMinutes: Int?) {
    let failed: (kind: HeardKind, title: String, leadMinutes: Int?) = (.unknown, "", nil)
    let sentence = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard Self.isAvailable, !sentence.isEmpty else { return failed }

    let session = LanguageModelSession(
      instructions: """
        You sort one spoken sentence for a personal assistant.
        kind is one of:
        reminder: the user wants to be reminded to do something.
        meeting: a meeting, call or appointment with other people.
        note: something to remember with no time, such as "note that" or "remember that".
        question: the user asks what is planned or what was saved.
        change: move or reschedule an existing reminder or meeting.
        delete: delete or cancel one named existing item.
        markDone: the user says an existing item is done.
        cancelLast: "cancel that", "undo" or "never mind" about the last thing saved.
        unknown: anything else, or words that make no sense.
        Never output a date or a time. Remove every date, day, time and repeat word from title, \
        and drop words like "remind me to" or "add a meeting".
        """
    )
    do {
      let response = try await session.respond(to: sentence, generating: SpokenRequest.self)
      let request = response.content
      let title = request.title.trimmingCharacters(in: .whitespacesAndNewlines)
      let lead: Int? = request.leadMinutes > 0 ? request.leadMinutes : nil
      return (Self.heardKind(request.kind), title, lead)
    } catch {
      return failed
    }
  }

  func wordAnswer(to question: String, facts: String) async -> String? {
    guard Self.isAvailable else { return nil }
    let session = LanguageModelSession(
      instructions: """
        You answer the user's question for a voice assistant, using only the facts given.
        Do not add, drop or change any item, day or time. Keep every day and time exactly as written.
        Answer in one or two short spoken sentences.
        """
    )
    let prompt = "Question: \(question)\nFacts: \(facts)"
    do {
      let response = try await session.respond(to: prompt, generating: SpokenAnswer.self)
      let sentence = response.content.sentence.trimmingCharacters(in: .whitespacesAndNewlines)
      return sentence.isEmpty ? nil : sentence
    } catch {
      return nil
    }
  }

  private static func heardKind(_ kind: SpokenKind) -> HeardKind {
    switch kind {
    case .reminder: return .reminder
    case .meeting: return .meeting
    case .note: return .note
    case .question: return .question
    case .change: return .change
    case .delete: return .delete
    case .markDone: return .markDone
    case .cancelLast: return .cancelLast
    case .unknown: return .unknown
    }
  }
}
