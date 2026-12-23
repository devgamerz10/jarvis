import Combine
import Foundation
import JarvisCore
import UIKit

enum MascotMood {
  case calm, think, happy, oops, sleep
}

/// One spoken exchange: start -> hear -> understand -> act -> confirm.
@MainActor
final class Conversation: ObservableObject {
  enum Phase {
    case idle, listening, thinking, speaking
  }

  /// How Jarvis says it is ready: "Yes?", or a ding and a buzz once the microphone is open.
  /// `wake` is the ding after "Hey Jarvis": it may have been misheard, so nothing said
  /// ends in silence.
  enum Cue {
    case spoken, ding, wake
  }

  @Published private(set) var phase: Phase = .idle
  @Published private(set) var lastOutcome: Outcome?
  @Published private(set) var mood: MascotMood = .calm
  @Published private(set) var lastSentence: String = ""
  @Published private(set) var lastHeard: String = ""
  /// Waiting for "yes" before money is saved or a call is made.
  @Published private(set) var pending: Confirmation?
  /// The word being corrected, while its sheet is open.
  @Published var fixing: TappedWord?

  private let store: ItemStore
  private let notifier: Notifier
  private let listener: Listener
  private let speaker: Speaker
  private let understander: any Understanding
  private var flow: Task<Void, Never>?
  private var flowID: UUID?
  private let readyCue = ReadyCue()
  private var cue: Cue = .spoken
  private var byWakeWord = false
  /// What the English recogniser made of the last sentence, kept in case the
  /// Gujarati reading of it turns out not to be a command.
  private var englishHeard = ""
  /// How long the last command took, for the Status screen.
  private(set) static var lastTiming = ""
  /// When he stopped speaking, until the reply to it has begun.
  private var repliesTo: Date?
  /// True while the conversation is in Gujarati, so the replies are too.
  private(set) var inGujarati = false
  /// The card's button, when it was tapped instead of answering aloud.
  private var tapped: Bool?
  /// A corrected sentence to carry out instead of listening.
  private var typed: String?
  /// The item saved from the misheard sentence; the corrected one takes its place.
  private var replaced: Item?
  /// False once the last sentence changed something that saying it again would repeat.
  private var mayRepeat = true

  private static let alertsOff = "Alerts are off, so I can't remind you."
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

  /// Tried before the reminder flow: the other modules (clients, money, ideas, meeting
  /// recap, capture) claim a sentence by rule and return what to say, or nil to pass.
  var route: ((String) async -> String?)?
  /// Called as a conversation takes the microphone and again when it lets go.
  var onStart: (() -> Void)?
  var onEnd: (() -> Void)?
  /// True while something else (a meeting recap) still needs the audio session.
  var keepSession: () -> Bool = { false }

  private func releaseSession() {
    if keepSession() { return }
    VoiceSession.close()
  }

  /// Called by every start method; ignored while a conversation is running.
  func start(cue: Cue = .spoken) {
    begin(cue: cue, typed: nil, replacing: nil)
  }

  private func begin(cue: Cue, typed: String?, replacing: Item?) {
    guard phase == .idle, flow == nil else { return }
    self.typed = typed
    replaced = replacing
    repliesTo = nil
    Self.lastTiming = ""
    mayRepeat = true
    pending = nil
    tapped = nil
    // A brief still speaking would be heard by the microphone as the command.
    speaker.stop()
    self.cue = cue
    byWakeWord = cue == .wake
    mood = .calm
    onStart?()
    let id = UUID()
    flowID = id
    // A new conversation never shows the previous one's card or words.
    lastOutcome = nil
    lastSentence = ""
    lastHeard = ""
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
    pending = nil
    tapped = nil
    listener.stop()
    speaker.stop()
    phase = .idle
    mood = .calm
    releaseSession()
    onEnd?()
  }

  // MARK: - Asking first

  /// Shows the card, asks aloud, and waits for a spoken or tapped answer. Only a clear
  /// yes is true: silence, a muddled answer or closing the screen saves nothing.
  func confirm(_ ask: Confirmation) async -> Bool {
    guard !Task.isCancelled else { return false }
    pending = ask
    tapped = nil
    mood = .think
    let agreed = await answer(to: ask)
    // Cancelled means a new conversation may already own the card.
    guard !Task.isCancelled else { return false }
    pending = nil
    tapped = nil
    phase = .thinking
    return agreed
  }

  private func answer(to ask: Confirmation) async -> Bool {
    for attempt in 0..<2 {
      await say(attempt == 0 ? ask.question : Confirmation.sayYesOrNo, always: true)
      if let tapped { return tapped }
      guard !Task.isCancelled, let reply = await hear(isAnswer: true) else { return tapped ?? false }
      if let tapped { return tapped }
      if let agreed = YesNo.read(reply) { return agreed }
      mood = .think
    }
    // No clear answer aloud. With the card in front of him, leave time to tap it.
    guard UIApplication.shared.applicationState == .active else { return false }
    phase = .thinking
    for _ in 0..<200 {
      if let tapped { return tapped }
      if Task.isCancelled { return false }
      try? await Task.sleep(nanoseconds: 100_000_000)
    }
    return false
  }

  /// The card's buttons.
  func answerPending(_ agreed: Bool) {
    guard pending != nil, tapped == nil else { return }
    tapped = agreed
    speaker.stop()
    listener.finishNow()
  }

  /// The sentence only answered a question or was turned down, so it may be said again.
  func changedNothing() {
    mayRepeat = true
  }

  // MARK: - Correcting a word

  /// True when correcting a word can also carry out the corrected sentence.
  var canTryAgain: Bool {
    switch lastOutcome {
    case .save?: return true
    case .update?, .remove?, .cancelLast?: return false
    default: return mayRepeat
    }
  }

  /// Stops talking or listening so the word can be typed.
  func beginFix(_ word: String) {
    cancel()
    fixing = TappedWord(word: word)
  }

  func fix(_ heard: String, to meant: String, remember: Bool) {
    if remember { WordFixStore.shared.learn(heard, meant: meant) }
    let corrected = WordFixes.replace(heard, with: meant, in: lastHeard)
    guard canTryAgain else {
      lastHeard = corrected
      return
    }
    var old: Item?
    if case .save(let item)? = lastOutcome { old = item }
    begin(cue: .ding, typed: corrected, replacing: old)
  }

  /// The "Cancel that" button: undoes the store's last change, the same as saying it.
  func cancelLast() {
    let undone = store.cancelLast()
    let sentence = undone ? Phrases.cancelled : Phrases.nothingToCancel
    lastSentence = sentence
    Task { [weak self] in
      guard let self = self else { return }
      await self.notifier.sync(with: self.store.items)
      // Never talk over a running conversation.
      guard self.speakBack, self.phase == .idle, self.flow == nil else { return }
      await self.speaker.say(sentence)
      // `say` also returns when a newer sentence replaced it: that one still needs the session.
      if self.phase == .idle && self.flow == nil && !self.speaker.isBusy {
        releaseSession()
      }
    }
  }

  /// The morning brief button: speaks `text`, then lets go of the audio session.
  /// Does nothing while a conversation is running.
  func speakBrief(_ text: String) {
    guard phase == .idle, flow == nil else { return }
    Task { [weak self] in
      guard let self = self else { return }
      // A recap that is recording keeps the microphone; otherwise speak with it shut.
      await self.speaker.say(text, playbackOnly: !self.keepSession())
      // A conversation that started meanwhile, or a newer brief, owns the session now.
      if self.phase == .idle && self.flow == nil && !self.speaker.isBusy {
        releaseSession()
      }
    }
  }

  // MARK: - Flow

  private func run() async {
    mood = .calm
    let first: String
    if let typed {
      self.typed = nil
      lastHeard = typed
      englishHeard = ""
      phase = .thinking
      first = typed
    } else {
      if cue == .spoken { await speaker.say("Yes?") }
      guard !Task.isCancelled, let heard = await hear() else { return }
      first = heard
    }

    var text = first.trimmingCharacters(in: .whitespacesAndNewlines)
    inGujarati = false
    var ready: Heard?
    if Gujarati.isGujarati(text) {
      if let command = Gujarati.parse(text, now: Date(), calendar: calendar) {
        // The rules rebuild the command in English; the replies go back in Gujarati.
        inGujarati = true
        text = command.english
        // The rules already know what kind of command it is; no model is needed.
        if let kind = command.kind {
          ready = Heard(
            text: text, kind: kind, title: command.title, leadMinutes: kind == .meeting ? meetingLead : nil,
            detected: DateFinder.date(in: text, now: Date()))
        }
      } else {
        // Not a Gujarati command: it may have been English that only sounded Indian.
        let english = englishHeard.trimmingCharacters(in: .whitespacesAndNewlines)
        if english.isEmpty {
          inGujarati = true
          mood = .oops
          await say(Gujarati.notUnderstood, always: true)
          return
        }
        text = english
        lastHeard = english
      }
    }
    // "4 pm for medicine, sorry, 5 pm" means 5 pm.
    text = SpokenCorrection.settled(text)
    if text.isEmpty {
      if byWakeWord { return }
      // Review Focus 3: nothing heard means no model call and nothing saved.
      mood = .oops
      await say(Phrases.notCaught, always: true)
      return
    }

    phase = .thinking
    mood = .think
    // Another module's work is not repeated unless it says it changed nothing.
    mayRepeat = false
    if ready == nil, let route = route, let sentence = await route(text) {
      guard !Task.isCancelled else { return }
      if !inGujarati { lastHeard = text }
      mood = .happy
      // An answer he asked for is always spoken; "speak back" is about confirmations.
      await say(sentence, always: Knowledge.isQuestion(text))
      return
    }
    mayRepeat = true
    var heard: Heard
    if let ready { heard = ready } else { heard = await understand(text) }
    guard !Task.isCancelled else { return }
    var outcome = plan(heard, isFollowUp: false)

    if asksBack(outcome) {
      await say(confirmation(for: outcome, now: Date()), always: true)
      guard !Task.isCancelled, let answered = await hear() else { return }
      var reply = answered
      if Gujarati.isGujarati(reply) {
        if case .choose = outcome {
          reply = Gujarati.romanise(reply)
        } else {
          reply = Gujarati.toEnglishTime(reply, now: Date(), calendar: calendar) ?? ""
        }
      }
      phase = .thinking
      mood = .think
      if case .choose = outcome {
        // The reply names which one; its words narrow the title match.
        heard.title = Planner.merged(original: heard.title, answer: reply)
      } else {
        // The reply's time and day words replace the original's ("11 am", "PM").
        // The date is read from the reply first when it holds a whole date by itself,
        // then from the merged sentence.
        let original = heard.text
        let now = Date()
        heard.text = TimeCheck.mergeReply(original: original, reply: reply)
        heard.detected = nil
        for text in TimeCheck.dateTexts(original: original, reply: reply) {
          if let date = DateFinder.date(in: text, now: now) {
            heard.detected = date
            break
          }
        }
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
      // A corrected sentence replaces what the misheard one saved, and only now that
      // the new one is ready: a correction that fails loses nothing.
      if case .save = outcome, let old = replaced { store.remove(old.id) }
      replaced = nil
      store.apply(outcome)
      // The alerts are handed to iOS while he already hears the answer.
      notifier.countDropped(store.items)
      let syncing = Task { [notifier, store] in await notifier.sync(with: store.items) }
      var sentence = confirmation(for: outcome, now: now)
      if let warning = alertWarning(for: outcome) {
        sentence += " " + warning
      }
      mood = .happy
      await say(sentence, always: false)
      await syncing.value

    case .answer:
      let facts = confirmation(for: outcome, now: now, askedDay: heard.detected)
      // The rules' own wording is said as it is: rewording it took another second or two.
      let sentence = facts
      guard !Task.isCancelled else { return }
      mood = .happy
      await say(sentence, always: true)

    case .cancelLast:
      // "Cancel that": the same undo as the button.
      let undone = store.cancelLast()
      let syncing = Task { [notifier, store] in await notifier.sync(with: store.items) }
      mood = undone ? .happy : .oops
      await say(undone ? Phrases.cancelled : Phrases.nothingToCancel, always: !undone)
      await syncing.value

    case .refuse, .askBack, .choose:
      mood = .oops
      await say(confirmation(for: outcome, now: now), always: true)
    }
  }

  /// The sentence for an outcome, in Gujarati when he spoke Gujarati and there is
  /// Gujarati wording for it.
  private func confirmation(for outcome: Outcome, now: Date, askedDay: Date? = nil) -> String {
    if inGujarati, let gujarati = Gujarati.confirmation(for: outcome, now: now, calendar: calendar, askedDay: askedDay) {
      return gujarati
    }
    return Phrases.confirmation(for: outcome, now: now, calendar: calendar, askedDay: askedDay)
  }

  /// The heard text, or nil when listening failed (already spoken) or was cancelled.
  /// `isAnswer`: a yes or no to the card, which leaves the sentence on screen alone.
  private func hear(isAnswer: Bool = false) async -> String? {
    phase = .listening
    mood = .calm
    understander.wakeUp()
    do {
      // Only the first listen of a conversation dings; a follow-up question was just spoken.
      let ready: (() -> Void)? = cue != .spoken ? { [readyCue] in readyCue.play() } : nil
      cue = .spoken
      let heard = try await listener.listen(onReady: ready)
      let stopped = Date()
      guard !Task.isCancelled else { return nil }
      let text = WordFixStore.shared.apply(heard)
      if !isAnswer {
        lastHeard = text
        englishHeard = text
        repliesTo = listener.quietSince
      }
      // The same audio in Gujarati, mostly read already while he spoke.
      if let live = listener.live {
        if live.isGujarati == true, !isAnswer { lastHeard = WordFixStore.shared.apply(live.text) }
        phase = .thinking
        mood = .think
        let quiet = Int(max(0, stopped.timeIntervalSince(listener.quietSince)) * UtteranceAudio.rate)
        let audio = listener.lastAudio
        let gujarati = await live.finish(audio, spoken: audio.count - quiet).map { WordFixStore.shared.apply($0) }
        guard !Task.isCancelled else { return nil }
        if isAnswer { return gujarati ?? text }
        lastHeard = gujarati ?? text
        Self.lastTiming = String(
          format: "Microphone open in %.1f s, words ready %.1f s after you stopped, heard as %@",
          listener.openedIn, Date().timeIntervalSince(listener.quietSince), gujarati == nil ? "English" : "Gujarati")
        return gujarati ?? text
      }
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
    // A plain "remind me to ..." needs no model, which would take another second or more.
    if let title = QuickReminder.title(in: text) {
      return Heard(
        text: text, kind: .reminder, title: title, leadMinutes: nil,
        detected: DateFinder.date(in: text, now: Date()))
    }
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
      lastSavedID: nil,
      isFollowUp: isFollowUp,
      now: Date(),
      calendar: calendar
    )
  }

  /// Speaks unless it is a confirmation and speak-back is off; questions are always spoken.
  private func say(_ sentence: String, always: Bool) async {
    guard !Task.isCancelled else { return }
    // A sentence from the English rules, said in Gujarati when it has Gujarati wording.
    let sentence = inGujarati ? (Gujarati.fixed(sentence) ?? sentence) : sentence
    lastSentence = sentence
    guard always || speakBack else { return }
    phase = .speaking
    let asked = repliesTo
    repliesTo = nil
    await speaker.say(sentence)
    if let asked, let began = speaker.beganAt {
      Self.lastTiming += String(format: ", reply began %.1f s after you stopped", began.timeIntervalSince(asked))
    }
  }

  private func ended(_ id: UUID) {
    guard flowID == id else { return }
    flow = nil
    flowID = nil
    phase = .idle
    releaseSession()
    onEnd?()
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
    // Only when this very item got no alert, not when some other item did not.
    if notifier.droppedIDs.contains(item.id) { return Phrases.savedWithoutAlert }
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
