// Long on-device transcription of a meeting. One audio engine tap feeds a chain
// of speech-recognition tasks: a task ends after a pause or about a minute, so
// when one finishes its text is kept and the next starts at once on the same
// tap. If the route changes (the glasses drop), the microphone is reopened on
// whatever input is left and the transcript carries on. Audio is never written
// to disk: buffers go straight from the tap to the recogniser.

import AVFoundation
import Combine
import Foundation
import Speech

@MainActor
final class RecapRecorder: ObservableObject {
  /// Everything heard so far, including the words still being recognised.
  @Published private(set) var transcript: String = ""
  @Published private(set) var isRecording: Bool = false
  /// Whole seconds since recording began.
  @Published private(set) var elapsed: TimeInterval = 0
  @Published private(set) var inputName: String = ""
  @Published private(set) var isBluetooth: Bool = false
  /// True while the microphone is gone (a call, a dropped route) and being reopened.
  @Published private(set) var isWaitingForMicrophone: Bool = false

  /// False while something else still needs the audio session, so stopping leaves it open.
  var mayCloseSession: @MainActor () -> Bool = { true }

  private var kept = ""  // text of the tasks that have finished
  private var current: RecapRun?
  private var recognizer: SFSpeechRecognizer?
  private var loop: Task<Void, Never>?
  private var stopRequested = false
  private var held = false
  private var began = Date()

  /// Opens the microphone and starts transcribing. Throws when not allowed or no microphone.
  func start() async throws {
    guard !isRecording else { return }
    guard await VoiceSession.permissionsGranted() else { throw ListenerError.notAllowed }
    // American English first: it is the one proven on this iPhone. Indian English claimed
    // to be on the device but may have heard nothing, so it is only the fallback.
    let choices = ["en-US", "en-IN"].compactMap { SFSpeechRecognizer(locale: Locale(identifier: $0)) }
    guard let recognizer = choices.first(where: { $0.supportsOnDeviceRecognition })
    else { throw ListenerError.noRecognizer }

    let run = RecapRun()
    do {
      let route = try run.open()
      inputName = route.name
      isBluetooth = route.isBluetooth
    } catch {
      run.close()
      throw ListenerError.lostMicrophone
    }

    self.recognizer = recognizer
    kept = ""
    transcript = ""
    elapsed = 0
    stopRequested = false
    held = false
    isWaitingForMicrophone = false
    began = Date()
    current = run
    run.beginSegment(with: recognizer)
    isRecording = true
    loop = Task { [weak self] in
      await self?.watch()
    }
  }

  /// Stops, waits briefly for the last words, and returns the whole transcript.
  func stop() async -> String {
    guard isRecording else { return transcript }
    stopRequested = true
    await loop?.value
    loop = nil
    recognizer = nil
    isRecording = false
    isWaitingForMicrophone = false
    if mayCloseSession() { VoiceSession.close() }
    return transcript
  }

  /// Lets go of the microphone for a moment (for example while Jarvis listens for a
  /// spoken command). The clock keeps running; `resume()` reopens.
  func hold() {
    guard isRecording, !held else { return }
    held = true
    if let run = current {
      kept = Self.join(kept, run.snapshot.text)
      transcript = kept
      run.close()
      current = nil
    }
  }

  func resume() {
    held = false
  }

  // MARK: - The watching loop

  private func watch() async {
    var segmentStart = Date()
    var quickFailures = 0

    while !stopRequested {
      try? await Task.sleep(nanoseconds: 200_000_000)
      if stopRequested { break }
      tick()
      if held { continue }
      guard let recognizer else { break }

      guard let run = current else {
        // The microphone went away: try to open whatever input is there now.
        let fresh = RecapRun()
        do {
          let route = try fresh.open()
          inputName = route.name
          isBluetooth = route.isBluetooth
          isWaitingForMicrophone = false
          current = fresh
          fresh.beginSegment(with: recognizer)
          segmentStart = Date()
        } catch {
          fresh.close()
          isWaitingForMicrophone = true
          try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
        continue
      }

      let snap = run.snapshot
      let live = Self.join(kept, snap.text)
      if live != transcript { transcript = live }

      if snap.interrupted {
        kept = live
        run.close()
        current = nil
        isWaitingForMicrophone = true
        continue
      }

      if snap.isFinal || snap.failed {
        // This task is over: keep its words and start the next one on the same tap.
        kept = live
        let quick = snap.text.isEmpty && Date().timeIntervalSince(segmentStart) < 2
        quickFailures = quick ? quickFailures + 1 : 0
        if quickFailures >= 3 {
          // The recogniser keeps refusing at once; do not spin.
          try? await Task.sleep(nanoseconds: 1_000_000_000)
          if stopRequested { break }
        }
        run.beginSegment(with: recognizer)
        segmentStart = Date()
      }
    }

    // Stopping: let the recogniser deliver the last words, for at most 1.5 seconds.
    if let run = current {
      run.finishAudio()
      let wait = Date().addingTimeInterval(1.5)
      while Date() < wait {
        let snap = run.snapshot
        if snap.isFinal || snap.failed { break }
        try? await Task.sleep(nanoseconds: 100_000_000)
      }
      kept = Self.join(kept, run.snapshot.text)
      run.close()
      current = nil
    }
    transcript = kept
    tick()
  }

  private func tick() {
    let seconds = Date().timeIntervalSince(began).rounded(.down)
    if seconds != elapsed { elapsed = seconds }
  }

  private static func join(_ first: String, _ second: String) -> String {
    let a = first.trimmingCharacters(in: .whitespacesAndNewlines)
    let b = second.trimmingCharacters(in: .whitespacesAndNewlines)
    if a.isEmpty { return b }
    if b.isEmpty { return a }
    return a + " " + b
  }
}

/// One microphone opening: the engine, its tap and route watching, plus the
/// recognition task currently fed by the tap. Not actor-isolated, so the audio
/// and recogniser callbacks run on their own threads.
private final class RecapRun: @unchecked Sendable {
  struct Snapshot {
    var text: String
    var isFinal: Bool
    var failed: Bool
    var interrupted: Bool
  }

  private let engine = AVAudioEngine()
  private let lock = NSLock()
  private var request: SFSpeechAudioBufferRecognitionRequest?
  private var task: SFSpeechRecognitionTask?
  private var generation = 0
  private var text = ""
  private var isFinal = false
  private var failed = false
  private var interrupted = false
  private var tapInstalled = false
  private var audioEnded = false
  private var observers: [NSObjectProtocol] = []

  var snapshot: Snapshot {
    lock.lock()
    var copy = Snapshot(text: text, isFinal: isFinal, failed: failed, interrupted: interrupted)
    lock.unlock()
    if tapInstalled && !audioEnded && !engine.isRunning {
      copy.interrupted = true
    }
    return copy
  }

  func open() throws -> (name: String, isBluetooth: Bool) {
    let route = try VoiceSession.open()
    let input = engine.inputNode
    let format = input.outputFormat(forBus: 0)
    guard format.sampleRate > 0, format.channelCount > 0 else {
      throw ListenerError.lostMicrophone
    }
    input.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buffer, _ in
      self?.feed(buffer)
    }
    tapInstalled = true
    engine.prepare()
    try engine.start()

    let center = NotificationCenter.default
    observers.append(center.addObserver(
      forName: AVAudioSession.routeChangeNotification, object: nil, queue: nil
    ) { [weak self] note in
      guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
        AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable
      else { return }
      self?.markInterrupted()
    })
    observers.append(center.addObserver(
      forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
    ) { [weak self] _ in
      self?.markInterrupted()
    })
    observers.append(center.addObserver(
      forName: AVAudioSession.interruptionNotification, object: nil, queue: nil
    ) { [weak self] note in
      guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
        AVAudioSession.InterruptionType(rawValue: raw) == .began
      else { return }
      self?.markInterrupted()
    })
    return route
  }

  /// Starts a new recognition task fed by the same tap; the previous one is let go.
  func beginSegment(with recognizer: SFSpeechRecognizer) {
    let next = SFSpeechAudioBufferRecognitionRequest()
    next.shouldReportPartialResults = true
    next.requiresOnDeviceRecognition = true
    next.addsPunctuation = true

    lock.lock()
    let oldRequest = request
    let oldTask = task
    request = next
    task = nil
    generation += 1
    let mine = generation
    text = ""
    isFinal = false
    failed = false
    lock.unlock()

    oldRequest?.endAudio()
    oldTask?.cancel()

    let newTask = recognizer.recognitionTask(with: next) { [weak self] result, error in
      self?.receive(result, error, generation: mine)
    }
    lock.lock()
    if generation == mine { task = newTask }
    lock.unlock()
  }

  /// Stops the microphone and tells the recogniser no more audio is coming.
  func finishAudio() {
    guard !audioEnded else { return }
    audioEnded = true
    if tapInstalled {
      engine.inputNode.removeTap(onBus: 0)
    }
    engine.stop()
    lock.lock()
    let last = request
    lock.unlock()
    last?.endAudio()
  }

  func close() {
    finishAudio()
    lock.lock()
    let last = task
    task = nil
    request = nil
    generation += 1  // ignore anything the old task still sends
    lock.unlock()
    last?.cancel()
    for observer in observers {
      NotificationCenter.default.removeObserver(observer)
    }
    observers = []
  }

  private func feed(_ buffer: AVAudioPCMBuffer) {
    lock.lock()
    let target = request
    lock.unlock()
    target?.append(buffer)
  }

  private func receive(_ result: SFSpeechRecognitionResult?, _ error: Error?, generation mine: Int) {
    lock.lock()
    defer { lock.unlock() }
    guard mine == generation else { return }
    if let result = result {
      text = result.bestTranscription.formattedString
      if result.isFinal { isFinal = true }
    }
    if error != nil { failed = true }
  }

  private func markInterrupted() {
    lock.lock()
    interrupted = true
    lock.unlock()
  }
}
