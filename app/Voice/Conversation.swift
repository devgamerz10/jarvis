import Combine
import Foundation
import JarvisCore

enum MascotMood {
  case calm, think, happy, oops, sleep
}

/// One spoken exchange: start -> hear -> understand -> act -> confirm.
@MainActor
final class Conversation: ObservableObject {
  enum Phase {
    case idle, listening, thinking, speaking
  }

  @Published private(set) var phase: Phase = .idle
  @Published private(set) var lastOutcome: Outcome?
  @Published private(set) var mood: MascotMood = .calm
  @Published private(set) var lastSentence: String = ""
  @Published private(set) var lastHeard: String = ""

  private let store: ItemStore
  private let notifier: Notifier
  private let listener: Listener
  private let speaker: Speaker
  private let understander: any Understanding
  private var flow: Task<Void, Never>?
  private var flowID: UUID?

  private static let alertsOff = "Alerts are off, so I can't remind you."
  private static let alertsFull = "I can only hold 16 alerts at once, so this one is saved without an alert."
  private static let stillUnsure = "I still can't tell which one, so I changed nothing."

  init(
    store: ItemStore,
    notifier: Notifier,
    listener: Listener,
    speaker: Speaker,
    understander: any Understanding = Understander()
  ) {
    self.store = store
    self.notifier = notifier
    self.listener = listener
    self.speaker = speaker
    self.understander = understander
  }

  /// Called by every start method; ignored while a conversation is running.
  func start() {
    guard phase == .idle, flow == nil else { return }
    let id = UUID()
    flowID = id
    phase = .speaking
    flow = Task { [weak self] in
      await self?.run()
      self?.ended(id)
    }
  }

  func cancel() {
    guard let running = flow else { return }
    running.cancel()
    flow = nil
    flowID = nil
    listener.stop()
    speaker.stop()
    phase = .idle
    mood = .calm
    VoiceSession.close()
  }

  func cancelLast() {
    store.cancelLast()
    lastSentence = "Cancelled."
    Task { [weak self] in
      guard let self = self else { return }
      await self.notifier.sync(with: self.store.items)
      // Never talk over a running conversation.
      guard self.speakBack, self.phase == .idle, self.flow == nil else { return }
      await self.speaker.say("Cancelled.")
      if self.phase == .idle && self.flow == nil {
        VoiceSession.close()
      }
    }
  }

  // MARK: - Flow

  private func run() async {
    mood = .calm
    await speaker.say("Yes?")
    guard !Task.isCancelled, let first = await hear() else { return }

    let text = first.trimmingCharacters(in: .whitespacesAndNewlines)
    if text.isEmpty {
      // Review Focus 3: nothing heard means no model call and nothing saved.
      mood = .oops
      await say(Phrases.notCaught, always: true)
      return
    }

    phase = .thinking
    mood = .think
    var heard = await understand(text)
    guard !Task.isCancelled else { return }
    var outcome = plan(heard, isFollowUp: false)

    if asksBack(outcome) {
      await say(Phrases.confirmation(for: outcome, now: Date(), calendar: calendar), always: true)
      guard !Task.isCancelled, let reply = await hear() else { return }
      phase = .thinking
      mood = .think
      if case .choose = outcome {
        // The reply names which one; its words narrow the title match.
        heard.title = Planner.merged(original: heard.title, answer: reply)
      } else {
        heard.text = Planner.merged(original: heard.text, answer: reply)
        heard.detected = DateFinder.date(in: heard.text, now: Date())
      }
      outcome = plan(heard, isFollowUp: true)
      if case .choose = outcome {
        outcome = .refuse(sentence: Self.stillUnsure)
      }
    }

    guard !Task.isCancelled else { return }
    await act(on: outcome, heard: heard)
  }

  private func act(on outcome: Outcome, heard: Heard) async {
    lastOutcome = outcome
    let now = Date()
    switch outcome {
    case .save, .update, .remove:
      store.apply(outcome)
      await notifier.sync(with: store.items)
      guard !Task.isCancelled else { return }
      var sentence = Phrases.confirmation(for: outcome, now: now, calendar: calendar)
      if let warning = alertWarning(for: outcome) {
        sentence += " " + warning
      }
      mood = .happy
      await say(sentence, always: false)

    case .answer(let items):
      let facts = Phrases.confirmation(for: outcome, now: now, calendar: calendar, askedDay: heard.detected)
      var sentence = facts
      if !items.isEmpty, let worded = await understander.wordAnswer(to: heard.text, facts: facts) {
        sentence = worded
      }
      guard !Task.isCancelled else { return }
      mood = .happy
      await say(sentence, always: true)

    case .refuse, .askBack, .choose:
      mood = .oops
      await say(Phrases.confirmation(for: outcome, now: now, calendar: calendar), always: true)
    }
  }

  /// The heard text, or nil when listening failed (already spoken) or was cancelled.
  private func hear() async -> String? {
    phase = .listening
    mood = .calm
    do {
      let text = try await listener.listen()
      guard !Task.isCancelled else { return nil }
      lastHeard = text
      return text
    } catch {
      guard !Task.isCancelled else { return nil }
      mood = .oops
      let sentence: String
      switch error as? ListenerError {
      case .notAllowed?:
        sentence = "I need microphone and speech access. Please allow them in Settings."
      case .noRecognizer?:
        sentence = "Speech recognition on this phone is not available."
      default:
        sentence = "I lost the microphone."
      }
      await say(sentence, always: true)
      return nil
    }
  }

  private func understand(_ text: String) async -> Heard {
    let understood = await understander.understand(text)
    var lead = understood.leadMinutes
    if understood.kind == .meeting && lead == nil {
      lead = meetingLead
    }
    return Heard(
      text: text,
      kind: understood.kind,
      title: understood.title,
      leadMinutes: lead,
      detected: DateFinder.date(in: text, now: Date())
    )
  }

  private func plan(_ heard: Heard, isFollowUp: Bool) -> Outcome {
    Planner.plan(
      heard,
      items: store.items,
      lastSavedID: store.lastSavedID,
      isFollowUp: isFollowUp,
      now: Date(),
      calendar: calendar
    )
  }

  /// Speaks unless it is a confirmation and speak-back is off; questions are always spoken.
  private func say(_ sentence: String, always: Bool) async {
    guard !Task.isCancelled else { return }
    lastSentence = sentence
    guard always || speakBack else { return }
    phase = .speaking
    await speaker.say(sentence)
  }

  private func ended(_ id: UUID) {
    guard flowID == id else { return }
    flow = nil
    flowID = nil
    phase = .idle
    VoiceSession.close()
  }

  // MARK: - Helpers

  private func asksBack(_ outcome: Outcome) -> Bool {
    switch outcome {
    case .askBack, .choose: return true
    default: return false
    }
  }

  /// Review Focus 4: only for outcomes that saved a timed item.
  private func alertWarning(for outcome: Outcome) -> String? {
    let item: Item
    switch outcome {
    case .save(let saved): item = saved
    case .update(let updated): item = updated
    default: return nil
    }
    guard item.due != nil, item.doneAt == nil else { return nil }
    if !notifier.allowed { return Self.alertsOff }
    if notifier.dropped > 0 { return Self.alertsFull }
    return nil
  }

  private var calendar: Calendar { Calendar.current }

  private var speakBack: Bool {
    (UserDefaults.standard.object(forKey: "speakBack") as? Bool) ?? true
  }

  private var meetingLead: Int {
    (UserDefaults.standard.object(forKey: "meetingLead") as? Int) ?? 10
  }
}
