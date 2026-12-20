// Long on-device transcription of a Gujarati meeting. The older recogniser has
// no Gujarati, so this uses SpeechAnalyzer with SpeechTranscriber. One analyzer
// lasts as long as one microphone opening: when the route changes, or Jarvis
// borrows the microphone, its words are kept and a fresh analyzer starts on the
// next opening. Audio is never written to disk: buffers go straight from the
// tap to the analyzer.

import AVFoundation
import Combine
import Foundation
import Speech

enum GujaratiListeningError: Error {
  /// The transcriber does not list Gujarati on this iPhone.
  case unsupported
  /// Apple's Gujarati files could not be downloaded.
  case filesFailed
}

@MainActor
final class GujaratiRecorder: ObservableObject {
  /// Everything heard so far, including the words still being worked out.
  @Published private(set) var transcript: String = ""
  @Published private(set) var isRecording: Bool = false
  /// Whole seconds since recording began.
  @Published private(set) var elapsed: TimeInterval = 0
  @Published private(set) var inputName: String = ""
  @Published private(set) var isBluetooth: Bool = false
  /// True while the microphone is gone (a call, a dropped route) and being reopened.
  @Published private(set) var isWaitingForMicrophone: Bool = false
  /// True while Apple's Gujarati files download, which can take a minute the first time.
  @Published private(set) var isPreparing: Bool = false

  /// False while something else still needs the audio session, so stopping leaves it open.
  var mayCloseSession: @MainActor () -> Bool = { true }

  private var kept = ""  // text of the openings that have finished
  private var current: GujaratiRun?
  private var loop: Task<Void, Never>?
  private var stopRequested = false
  private var held = false
  private var reopenOnGlasses = true
  private var began = Date()

  /// Gets the Gujarati files if needed, opens the microphone and starts transcribing.
  func start() async throws {
    guard !isRecording else { return }
    guard await VoiceSession.permissionsGranted() else { throw ListenerError.notAllowed }
    let supported = await SpeechTranscriber.supportedLocales
    guard let locale = supported.first(where: { $0.language.languageCode?.identifier == "gu" })
    else { throw GujaratiListeningError.unsupported }
    try await installFiles(for: locale)

    let run = GujaratiRun(locale: locale)
    do {
      let route = try await run.open(preferGlasses: true)
      inputName = route.name
      isBluetooth = route.isBluetooth
    } catch {
      run.discard()
      throw ListenerError.lostMicrophone
    }

    kept = ""
    transcript = ""
    elapsed = 0
    stopRequested = false
    held = false
    reopenOnGlasses = true
    isWaitingForMicrophone = false
    began = Date()
    current = run
    isRecording = true
    loop = Task { [weak self] in
      await self?.watch(locale: locale)
    }
  }

  /// Stops, waits briefly for the last words, and returns the whole transcript.
  func stop() async -> String {
    guard isRecording else { return transcript }
    stopRequested = true
    await loop?.value
    loop = nil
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
    // The glasses are still there after a hold, unlike after a dropped route.
    reopenOnGlasses = true
    // The microphone goes at once; the loop collects the last words.
    current?.stopAudio()
  }

  func resume() {
    held = false
  }

  // MARK: - The watching loop

  private func watch(locale: Locale) async {
    while !stopRequested {
      try? await Task.sleep(nanoseconds: 200_000_000)
      if stopRequested { break }
      tick()
      if held {
        await closeCurrent()
        continue
      }

      guard let run = current else {
        // No microphone: open whatever input is there now, with a fresh analyzer.
        let fresh = GujaratiRun(locale: locale)
        do {
          let route = try await fresh.open(preferGlasses: reopenOnGlasses)
          inputName = route.name
          isBluetooth = route.isBluetooth
          isWaitingForMicrophone = false
          current = fresh
        } catch {
          fresh.discard()
          isWaitingForMicrophone = true
          try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
        continue
      }

      let snap = run.snapshot
      let live = Self.join(kept, snap.text)
      if live != transcript { transcript = live }

      if snap.interrupted || snap.ended {
        // The microphone or the transcriber went away: keep the words and open again,
        // on whatever is left rather than the glasses that may have just dropped.
        await closeCurrent()
        reopenOnGlasses = false
        isWaitingForMicrophone = true
        // A transcriber that ends by itself may do so at once every time; do not spin.
        if snap.ended { try? await Task.sleep(nanoseconds: 1_000_000_000) }
      }
    }

    await closeCurrent()
    tick()
  }

  /// Ends the current opening and keeps its words.
  private func closeCurrent() async {
    guard let run = current else { return }
    current = nil
    kept = Self.join(kept, await run.finish())
    transcript = kept
  }

  private func installFiles(for locale: Locale) async throws {
    do {
      let module = GujaratiRun.transcriber(for: locale)
      guard let request = try await AssetInventory.assetInstallationRequest(supporting: [module])
      else { return }
      isPreparing = true
      defer { isPreparing = false }
      try await request.downloadAndInstall()
    } catch {
      throw GujaratiListeningError.filesFailed
    }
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

/// One microphone opening: the engine, its tap and route watching, and the
/// analyzer the tap feeds. Everything the audio, notification and results
/// threads touch lives in `GujaratiHeard`, behind its lock.
@MainActor
private final class GujaratiRun {
  /// The longest `finish()` waits for the last words.
  private static let lastWordsCeiling: TimeInterval = 4

  static func transcriber(for locale: Locale) -> SpeechTranscriber {
    SpeechTranscriber(
      locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults], attributeOptions: [])
  }

  private let engine = AVAudioEngine()
  private let transcriber: SpeechTranscriber
  private let analyzer: SpeechAnalyzer
  private let input: AsyncStream<AnalyzerInput>
  private let feed: AsyncStream<AnalyzerInput>.Continuation
  private let heard = GujaratiHeard()
  private var reader: Task<Void, Never>?
  private var tapInstalled = false
  private var audioEnded = false
  private var observers: [NSObjectProtocol] = []

  init(locale: Locale) {
    let transcriber = Self.transcriber(for: locale)
    self.transcriber = transcriber
    analyzer = SpeechAnalyzer(modules: [transcriber])
    let pipe = AsyncStream<AnalyzerInput>.makeStream()
    input = pipe.stream
    feed = pipe.continuation
  }

  var snapshot: GujaratiHeard.Snapshot {
    var copy = heard.snapshot
    if tapInstalled && !audioEnded && !engine.isRunning {
      copy.interrupted = true
    }
    return copy
  }

  func open(preferGlasses: Bool) async throws -> (name: String, isBluetooth: Bool) {
    guard let target = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
      throw ListenerError.noRecognizer
    }
    reader = Task { [heard, transcriber] in
      do {
        for try await result in transcriber.results {
          heard.take(String(result.text.characters), isFinal: result.isFinal)
        }
      } catch {
        // The loop sees the stream has ended and opens a fresh analyzer.
      }
      heard.markEnded()
    }
    try await analyzer.start(inputSequence: input)

    let route = try VoiceSession.open(preferGlasses: preferGlasses)
    let microphone = engine.inputNode
    let format = microphone.outputFormat(forBus: 0)
    guard format.sampleRate > 0, format.channelCount > 0 else {
      throw ListenerError.lostMicrophone
    }
    let resampler = RecapResampler(target: target)
    microphone.installTap(onBus: 0, bufferSize: 4096, format: format, block: resampler.tap(into: feed))
    tapInstalled = true
    engine.prepare()
    try engine.start()

    let center = NotificationCenter.default
    observers.append(center.addObserver(
      forName: AVAudioSession.routeChangeNotification, object: nil, queue: nil
    ) { [heard] note in
      guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
        AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable
      else { return }
      heard.markInterrupted()
    })
    observers.append(center.addObserver(
      forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
    ) { [heard] _ in
      heard.markInterrupted()
    })
    observers.append(center.addObserver(
      forName: AVAudioSession.interruptionNotification, object: nil, queue: nil
    ) { [heard] note in
      guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
        AVAudioSession.InterruptionType(rawValue: raw) == .began
      else { return }
      heard.markInterrupted()
    })
    return route
  }

  /// Stops the microphone and tells the analyzer no more audio is coming.
  func stopAudio() {
    guard !audioEnded else { return }
    audioEnded = true
    if tapInstalled {
      engine.inputNode.removeTap(onBus: 0)
    }
    engine.stop()
    feed.finish()
    for observer in observers {
      NotificationCenter.default.removeObserver(observer)
    }
    observers = []
  }

  /// Stops, lets the analyzer deliver the last words, and returns this opening's text.
  /// The results end once the analyzer has finished; the ceiling is for when they do not.
  func finish() async -> String {
    stopAudio()
    let closing = Task { [analyzer] in
      try? await analyzer.finalizeAndFinishThroughEndOfInput()
    }
    let ceiling = Date().addingTimeInterval(Self.lastWordsCeiling)
    while !heard.snapshot.ended && Date() < ceiling {
      try? await Task.sleep(nanoseconds: 100_000_000)
    }
    closing.cancel()
    reader?.cancel()
    return heard.snapshot.text
  }

  /// Lets go of an opening that never started.
  func discard() {
    stopAudio()
    reader?.cancel()
  }
}

/// The text of one opening so far: finished parts, then the part still being
/// worked out. Written from the results and notification threads.
private final class GujaratiHeard: @unchecked Sendable {
  struct Snapshot {
    var text: String
    var interrupted: Bool
    /// The transcriber will send nothing more.
    var ended: Bool
  }

  private let lock = NSLock()
  private var finished = ""
  private var pending = ""
  private var interrupted = false
  private var ended = false

  var snapshot: Snapshot {
    lock.lock()
    defer { lock.unlock() }
    return Snapshot(text: finished + pending, interrupted: interrupted, ended: ended)
  }

  func take(_ text: String, isFinal: Bool) {
    lock.lock()
    if isFinal {
      finished += text
      pending = ""
    } else {
      pending = text
    }
    lock.unlock()
  }

  func markInterrupted() {
    lock.lock()
    interrupted = true
    lock.unlock()
  }

  func markEnded() {
    lock.lock()
    ended = true
    lock.unlock()
  }
}

/// Changes the microphone's audio into the format the transcriber asks for.
/// Used from the audio thread only.
private final class RecapResampler {
  private let target: AVAudioFormat
  private var converter: AVAudioConverter?

  init(target: AVAudioFormat) { self.target = target }

  /// The tap block, made here so it belongs to no actor: it runs on the audio thread.
  func tap(into feed: AsyncStream<AnalyzerInput>.Continuation) -> AVAudioNodeTapBlock {
    { buffer, _ in
      if let converted = self.convert(buffer) { feed.yield(AnalyzerInput(buffer: converted)) }
    }
  }

  private func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
    if buffer.format == target { return buffer }
    if converter == nil {
      let made = AVAudioConverter(from: buffer.format, to: target)
      // No priming, or the converter holds back the first samples of every buffer.
      made?.primeMethod = AVAudioConverterPrimeMethod.none
      converter = made
    }
    guard let converter else { return nil }
    let ratio = target.sampleRate / buffer.format.sampleRate
    let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
    guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return nil }
    var given = false
    var failure: NSError?
    converter.convert(to: out, error: &failure) { _, status in
      if given {
        status.pointee = .noDataNow
        return nil
      }
      given = true
      status.pointee = .haveData
      return buffer
    }
    return failure == nil && out.frameLength > 0 ? out : nil
  }
}
