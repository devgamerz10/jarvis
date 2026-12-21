// Saved meeting recaps, newest first, in recaps.json. Owns the recorder while a
// meeting is being transcribed, and the summary step when it stops.

import Combine
import Foundation
import JarvisCore

@MainActor
final class RecapStore: ObservableObject {
  @Published private(set) var recaps: [Recap] = []
  @Published private(set) var isRecording: Bool = false
  /// Whole seconds since the current recording began.
  @Published private(set) var elapsed: TimeInterval = 0
  @Published private(set) var liveTranscript: String = ""
  @Published private(set) var inputName: String = ""
  @Published private(set) var isWaitingForMicrophone: Bool = false
  /// True from `stop()` until the recap is summarised and saved.
  @Published private(set) var isSaving: Bool = false
  @Published private(set) var recordingTitle: String?
  /// The saved recap whose summary is being written, if any.
  @Published private(set) var summarisingID: UUID?
  /// The language the next meeting is transcribed in, kept between launches.
  @Published var language = RecapLanguage.remembered {
    didSet { RecapLanguage.remembered = language }
  }
  /// True while the Gujarati files download, before a Gujarati recording begins.
  @Published private(set) var isPreparing: Bool = false

  /// False while something else still needs the audio session (a conversation
  /// listening, a brief speaking), so stopping a meeting leaves it open.
  var mayCloseSession: @MainActor () -> Bool = { true } {
    didSet {
      recorder.mayCloseSession = mayCloseSession
      gujarati.mayCloseSession = mayCloseSession
    }
  }

  private let recorder = RecapRecorder()
  private let gujarati = GujaratiRecorder()
  /// The language of the meeting being recorded now.
  private var recordingLanguage = RecapLanguage.english
  private let recapper = Recapper()
  private let file = JSONFile<Recap>(name: "recaps")
  private(set) var isStarting = false
  private(set) var startedAt: Date?

  init() {
    recaps = file.load().sorted { $0.startedAt > $1.startedAt }
    // Only one recorder runs at a time, so whichever speaks last is the live one.
    recorder.$isRecording.merge(with: gujarati.$isRecording).assign(to: &$isRecording)
    recorder.$elapsed.merge(with: gujarati.$elapsed).assign(to: &$elapsed)
    recorder.$transcript.merge(with: gujarati.$transcript).assign(to: &$liveTranscript)
    recorder.$inputName.merge(with: gujarati.$inputName).assign(to: &$inputName)
    recorder.$isWaitingForMicrophone.merge(with: gujarati.$isWaitingForMicrophone)
      .assign(to: &$isWaitingForMicrophone)
    gujarati.$isPreparing.assign(to: &$isPreparing)
  }

  // MARK: - Voice

  func handle(_ command: RecapCommand, now: Date) async -> String {
    switch command {
    case .start(let title):
      return await start(title: title)
    case .stop:
      return await stop()
    }
  }

  // MARK: - Recording

  /// Starts transcribing. Returns the sentence to speak.
  @discardableResult
  func start(title: String?) async -> String {
    if isRecording || isStarting { return RecapPhrases.alreadyRecording }
    if isSaving { return RecapPhrases.stillSaving }
    isStarting = true
    defer { isStarting = false }
    let chosen = language
    do {
      switch chosen {
      case .english: try await recorder.start()
      case .gujarati: try await gujarati.start()
      }
    } catch GujaratiListeningError.unsupported {
      return GujaratiPhrases.unsupported
    } catch GujaratiListeningError.filesFailed {
      return GujaratiPhrases.filesFailed
    } catch {
      return RecapPhrases.noMicrophone
    }
    recordingLanguage = chosen
    let cleaned = title?.trimmingCharacters(in: .whitespacesAndNewlines)
    recordingTitle = (cleaned?.isEmpty ?? true) ? nil : cleaned
    startedAt = Date()
    return RecapPhrases.started
  }

  /// Stops, summarises and saves. Returns the sentence to speak.
  @discardableResult
  func stop() async -> String {
    guard isRecording, !isSaving else {
      return isSaving ? RecapPhrases.stillSaving : RecapPhrases.notRecording
    }
    isSaving = true
    defer { isSaving = false }

    let endedAt = Date()
    let heard = recordingLanguage == .gujarati ? await gujarati.stop() : await recorder.stop()
    let transcript = WordFixStore.shared.apply(heard.trimmingCharacters(in: .whitespacesAndNewlines))
    let began = startedAt ?? endedAt
    let title = recordingTitle ?? RecapTitle.fallback(startedAt: began, calendar: .current)
    startedAt = nil
    recordingTitle = nil

    guard !transcript.isEmpty else { return RecapPhrases.nothingHeard }

    let inGujarati = recordingLanguage == .gujarati

    // Save the transcript first, so it survives even if summarising is cut short.
    var recap = Recap(
      title: title, startedAt: began, endedAt: endedAt, transcript: transcript,
      note: RecapPhrases.summaryUnavailable)
    insert(recap)
    if inGujarati, let voices = await gujarati.separated() {
      recap.speakers = voices.speakers
      recap.sound = voices.sound
      recap.lines = voices.lines.map { line in
        var line = line
        line.text = WordFixStore.shared.apply(line.text)
        return line
      }
      if var latest = self.recap(recap.id) {
        latest.speakers = recap.speakers
        latest.sound = recap.sound
        latest.lines = recap.lines
        replace(latest)
      }
    }
    summarisingID = recap.id
    defer { summarisingID = nil }

    let result = await recapper.summarise(transcript, gujarati: inGujarati)
    let promises = await recapper.promises(in: recap)
    recap.summary = result.summary
    recap.actions = result.actions
    // Apple's model is not made for Gujarati, so it may decline: say that plainly.
    recap.note = inGujarati && result.summary.isEmpty ? GujaratiPhrases.noSummary : result.note

    // The recap may have been renamed or deleted while the summary was written.
    if let latest = self.recap(recap.id) {
      var updated = latest
      updated.summary = recap.summary
      updated.actions = recap.actions
      updated.doneActions = []
      updated.note = recap.note
      updated.promises = promises ?? []
      replace(updated)
    }

    if recap.summary.isEmpty { return inGujarati ? GujaratiPhrases.saved : RecapPhrases.notSummarised }
    return RecapPhrases.saved(points: recap.summary.count, actions: recap.actions.count)
  }

  /// Writes the summary of a saved recap that has none, for example one recorded before
  /// the language model was downloaded.
  func summariseAgain(_ id: UUID) async {
    guard summarisingID == nil, !isRecording, let recap = recap(id) else { return }
    summarisingID = id
    defer { summarisingID = nil }
    let inGujarati = Gujarati.isGujarati(recap.transcript)
    let result = await recapper.summarise(recap.transcript, gujarati: inGujarati)
    let promises = await recapper.promises(in: recap)
    guard var latest = self.recap(id) else { return }
    if let promises { latest.promises = promises }
    if result.summary.isEmpty {
      latest.note = inGujarati ? GujaratiPhrases.noSummary : result.note
    } else {
      latest.summary = result.summary
      latest.actions = result.actions
      latest.doneActions = []
      latest.note = nil
    }
    replace(latest)
  }

  /// Lets go of the microphone briefly (while Jarvis listens for a command).
  func holdMicrophone() {
    recorder.hold()
    gujarati.hold()
  }

  func resumeMicrophone() {
    recorder.resume()
    gujarati.resume()
  }

  // MARK: - Editing

  func delete(_ id: UUID) {
    guard recaps.contains(where: { $0.id == id }) else { return }
    commit(recaps.filter { $0.id != id })
  }

  func rename(_ id: UUID, to title: String) {
    let cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !cleaned.isEmpty, var recap = recaps.first(where: { $0.id == id }) else { return }
    recap.title = cleaned
    replace(recap)
  }

  /// Puts one misheard word right everywhere in the recap.
  func fix(_ id: UUID, heard: String, meant: String) {
    guard let recap = recap(id) else { return }
    replace(recap.fixing(heard, to: meant))
  }

  /// Names a voice everywhere in the meeting, or one line only.
  func name(_ id: UUID, speaker: Int, as who: RecapWho) {
    guard let recap = recap(id) else { return }
    replace(recap.naming(speaker: speaker, as: who))
  }

  func name(_ id: UUID, line: Int, as who: RecapWho) {
    guard let recap = recap(id) else { return }
    replace(recap.naming(line: line, as: who))
  }

  func removePromise(_ id: UUID, line: Int) {
    guard var recap = recap(id) else { return }
    recap.promises.removeAll { $0.line == line }
    replace(recap)
  }

  func toggleAction(_ id: UUID, index: Int) {
    guard var recap = recaps.first(where: { $0.id == id }), recap.actions.indices.contains(index) else { return }
    if recap.doneActions.contains(index) {
      recap.doneActions.remove(index)
    } else {
      recap.doneActions.insert(index)
    }
    replace(recap)
  }

  func recap(_ id: UUID) -> Recap? {
    recaps.first { $0.id == id }
  }

  // MARK: - Storage

  private func insert(_ recap: Recap) {
    var next = recaps.filter { $0.id != recap.id }
    next.append(recap)
    commit(next)
  }

  private func replace(_ recap: Recap) {
    guard let index = recaps.firstIndex(where: { $0.id == recap.id }) else { return }
    var next = recaps
    next[index] = recap
    commit(next)
  }

  private func commit(_ next: [Recap]) {
    recaps = next.sorted { $0.startedAt > $1.startedAt }
    file.save(recaps)
  }
}
