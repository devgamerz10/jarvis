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

  private let recorder = RecapRecorder()
  private let recapper = Recapper()
  private let file = JSONFile<Recap>(name: "recaps")
  private(set) var isStarting = false
  private(set) var startedAt: Date?

  init() {
    recaps = file.load().sorted { $0.startedAt > $1.startedAt }
    recorder.$isRecording.assign(to: &$isRecording)
    recorder.$elapsed.assign(to: &$elapsed)
    recorder.$transcript.assign(to: &$liveTranscript)
    recorder.$inputName.assign(to: &$inputName)
    recorder.$isWaitingForMicrophone.assign(to: &$isWaitingForMicrophone)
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
    do {
      try await recorder.start()
    } catch {
      return RecapPhrases.noMicrophone
    }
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
    let transcript = await recorder.stop().trimmingCharacters(in: .whitespacesAndNewlines)
    let began = startedAt ?? endedAt
    let title = recordingTitle ?? RecapTitle.fallback(startedAt: began, calendar: .current)
    startedAt = nil
    recordingTitle = nil

    guard !transcript.isEmpty else { return RecapPhrases.nothingHeard }

    // Save the transcript first, so it survives even if summarising is cut short.
    var recap = Recap(
      title: title, startedAt: began, endedAt: endedAt, transcript: transcript,
      note: RecapPhrases.summaryUnavailable)
    insert(recap)
    summarisingID = recap.id
    defer { summarisingID = nil }

    let result = await recapper.summarise(transcript)
    recap.summary = result.summary
    recap.actions = result.actions
    recap.note = result.note

    // The recap may have been renamed or deleted while the summary was written.
    if let latest = self.recap(recap.id) {
      var updated = latest
      updated.summary = recap.summary
      updated.actions = recap.actions
      updated.doneActions = []
      updated.note = recap.note
      replace(updated)
    }

    if recap.summary.isEmpty { return RecapPhrases.notSummarised }
    return RecapPhrases.saved(points: recap.summary.count, actions: recap.actions.count)
  }

  /// Lets go of the microphone briefly (while Jarvis listens for a command).
  func holdMicrophone() {
    recorder.hold()
  }

  func resumeMicrophone() {
    recorder.resume()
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
