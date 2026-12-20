// Long on-device transcription of a Gujarati meeting, with AI4Bharat's
// IndicConformer (see IndicHearing). The model reads finished stretches of speech,
// so the microphone's audio is gathered and cut at a pause every few seconds, and
// each passage is transcribed in turn while the meeting goes on. Audio is never
// written to disk: it lives in memory until its passage has been read.

import AVFoundation
import Combine
import Foundation

enum GujaratiListeningError: Error {
  /// Gujarati listening cannot run on this iPhone.
  case unsupported
  /// The Gujarati model could not be downloaded.
  case filesFailed
}

@MainActor
final class GujaratiRecorder: ObservableObject {
  /// Everything transcribed so far. The newest words follow a few seconds behind.
  @Published private(set) var transcript: String = ""
  @Published private(set) var isRecording: Bool = false
  /// Whole seconds since recording began.
  @Published private(set) var elapsed: TimeInterval = 0
  @Published private(set) var inputName: String = ""
  @Published private(set) var isBluetooth: Bool = false
  /// True while the microphone is gone (a call, a dropped route) and being reopened.
  @Published private(set) var isWaitingForMicrophone: Bool = false
  /// True while the Gujarati model downloads, which can take a minute the first time.
  @Published private(set) var isPreparing: Bool = false

  /// False while something else still needs the audio session, so stopping leaves it open.
  var mayCloseSession: @MainActor () -> Bool = { true }

  private let hearing = IndicHearing.shared
  private var current: GujaratiRun?
  private var loop: Task<Void, Never>?
  /// The passages being transcribed, one after another, so their text stays in order.
  private var reading: Task<Void, Never>?
  private var stopRequested = false
  private var held = false
  private var reopenOnGlasses = true
  private var began = Date()

  /// Gets the Gujarati model if needed, opens the microphone and starts transcribing.
  func start() async throws {
    guard !isRecording else { return }
    guard await VoiceSession.permissionsGranted() else { throw ListenerError.notAllowed }
    if !hearing.filesPresent {
      isPreparing = true
      defer { isPreparing = false }
      do {
        try await hearing.fetchFiles()
      } catch {
        throw GujaratiListeningError.filesFailed
      }
    }
    // The microphone opens at once; the model loads beside it, and what is said
    // meanwhile waits in memory to be read.
    hearing.warm()

    let run = GujaratiRun()
    do {
      let route = try run.open(preferGlasses: true)
      inputName = route.name
      isBluetooth = route.isBluetooth
    } catch {
      run.stopAudio()
      throw ListenerError.lostMicrophone
    }

    transcript = ""
    elapsed = 0
    stopRequested = false
    held = false
    reopenOnGlasses = true
    isWaitingForMicrophone = false
    began = Date()
    reading = nil
    current = run
    isRecording = true
    loop = Task { [weak self] in
      await self?.watch()
    }
  }

  /// Stops, reads the last passage, and returns the whole transcript.
  func stop() async -> String {
    guard isRecording else { return transcript }
    stopRequested = true
    await loop?.value
    loop = nil
    await reading?.value
    reading = nil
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
    current?.stopAudio()
  }

  func resume() {
    held = false
  }

  // MARK: - The watching loop

  private func watch() async {
    while !stopRequested {
      try? await Task.sleep(nanoseconds: 200_000_000)
      if stopRequested { break }
      tick()
      if held {
        closeCurrent()
        continue
      }

      guard let run = current else {
        // No microphone: open whatever input is there now.
        let fresh = GujaratiRun()
        do {
          let route = try fresh.open(preferGlasses: reopenOnGlasses)
          inputName = route.name
          isBluetooth = route.isBluetooth
          isWaitingForMicrophone = false
          current = fresh
        } catch {
          fresh.stopAudio()
          isWaitingForMicrophone = true
          try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
        continue
      }

      if let passage = run.heard.takePassage(everything: false) { read(passage) }
      if run.isInterrupted {
        // The microphone went away: keep what was said and open again, on whatever is
        // left rather than the glasses that may have just dropped.
        closeCurrent()
        reopenOnGlasses = false
        isWaitingForMicrophone = true
      }
    }

    closeCurrent()
    tick()
  }

  /// Ends the current opening and sends what is left of it to be read.
  private func closeCurrent() {
    guard let run = current else { return }
    current = nil
    run.stopAudio()
    if let passage = run.heard.takePassage(everything: true) { read(passage) }
  }

  /// Transcribes the passage after the ones before it, and adds its words.
  private func read(_ passage: [Float]) {
    let earlier = reading
    reading = Task { [weak self, hearing] in
      await earlier?.value
      let text = await hearing.transcribe(passage)
      guard let self, !text.isEmpty else { return }
      self.transcript = self.transcript.isEmpty ? text : self.transcript + " " + text
    }
  }

  private func tick() {
    let seconds = Date().timeIntervalSince(began).rounded(.down)
    if seconds != elapsed { elapsed = seconds }
  }
}

/// One microphone opening: the engine, its tap and route watching. The audio
/// thread writes into `heard`, which has its own lock.
@MainActor
private final class GujaratiRun {
  let heard = GujaratiHeard()
  private let engine = AVAudioEngine()
  private var tapInstalled = false
  private var audioEnded = false
  private var observers: [NSObjectProtocol] = []

  var isInterrupted: Bool {
    heard.interrupted || (tapInstalled && !audioEnded && !engine.isRunning)
  }

  func open(preferGlasses: Bool) throws -> (name: String, isBluetooth: Bool) {
    let route = try VoiceSession.open(preferGlasses: preferGlasses)
    let microphone = engine.inputNode
    let format = microphone.outputFormat(forBus: 0)
    guard format.sampleRate > 0, format.channelCount > 0,
      let target = AVAudioFormat(
        commonFormat: .pcmFormatFloat32, sampleRate: GujaratiHeard.rate, channels: 1, interleaved: false)
    else { throw ListenerError.lostMicrophone }
    let resampler = RecapResampler(target: target)
    microphone.installTap(onBus: 0, bufferSize: 4096, format: format, block: resampler.tap(into: heard))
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

  /// Stops the microphone. What it gathered stays in `heard`.
  func stopAudio() {
    guard !audioEnded else { return }
    audioEnded = true
    if tapInstalled {
      engine.inputNode.removeTap(onBus: 0)
    }
    engine.stop()
    for observer in observers {
      NotificationCenter.default.removeObserver(observer)
    }
    observers = []
  }
}

/// The audio of one opening that has not been read yet, at 16 kHz. Written from the
/// audio thread, cut into passages from the main one.
private final class GujaratiHeard: @unchecked Sendable {
  static let rate: Double = 16_000
  /// A passage is cut at a pause once it is this long...
  private static let shortest = Int(6 * rate)
  /// ...and without a pause once it is this long: the model reads half a minute well.
  private static let longest = Int(25 * rate)
  private static let pause = Int(0.5 * rate)

  private let lock = NSLock()
  private var samples: [Float] = []
  private var wasInterrupted = false

  var interrupted: Bool {
    lock.lock()
    defer { lock.unlock() }
    return wasInterrupted
  }

  func append(_ buffer: AVAudioPCMBuffer) {
    guard let channel = buffer.floatChannelData?[0] else { return }
    let fresh = UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))
    lock.lock()
    samples.append(contentsOf: fresh)
    lock.unlock()
  }

  func markInterrupted() {
    lock.lock()
    wasInterrupted = true
    lock.unlock()
  }

  /// The audio gathered so far, when it is time to read it: at a pause, at the
  /// length limit, or `everything` at the end. Nil while it is too early, and for a
  /// stretch that holds no speech.
  func takePassage(everything: Bool) -> [Float]? {
    lock.lock()
    defer { lock.unlock() }
    let count = samples.count
    if !everything {
      guard count >= Self.shortest else { return nil }
      if count < Self.longest {
        let whole = Self.loudness(samples[...])
        let ending = Self.loudness(samples[(count - Self.pause)...])
        // A pause is quiet next to the passage it ends.
        guard ending < max(0.004, whole * 0.3) else { return nil }
      }
    }
    let passage = samples
    samples = []
    // Under a third of a second, or silence all through: nothing to read.
    guard passage.count > Int(Self.rate / 3), Self.loudness(passage[...]) > 0.002 else { return nil }
    return passage
  }

  private static func loudness(_ slice: ArraySlice<Float>) -> Float {
    guard !slice.isEmpty else { return 0 }
    var sum: Float = 0
    for sample in slice { sum += sample * sample }
    return (sum / Float(slice.count)).squareRoot()
  }
}

/// Changes the microphone's audio into 16 kHz mono. Used from the audio thread only.
private final class RecapResampler {
  private let target: AVAudioFormat
  private var converter: AVAudioConverter?

  init(target: AVAudioFormat) { self.target = target }

  /// The tap block, made here so it belongs to no actor: it runs on the audio thread.
  func tap(into heard: GujaratiHeard) -> AVAudioNodeTapBlock {
    { buffer, _ in
      if let converted = self.convert(buffer) { heard.append(converted) }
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
