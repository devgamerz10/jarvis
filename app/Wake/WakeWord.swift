// "Hey Jarvis" while Jarvis is open on screen: a small model listens on this iPhone's
// own microphone and starts a conversation when it hears the words. Nothing is kept
// or written down. It gives the microphone up the moment anything else needs it.

import AVFoundation
import Combine
import Foundation
import UIKit

/// The microphone and the model. Opened from the main thread, given up from any.
final class WakeMicrophone: @unchecked Sendable {
  static let shared = WakeMicrophone()

  /// How sure the model must be. At 0.5 it caught 44 of 54 test voices and never woke
  /// in 39 minutes of Gujarati talk.
  private static let sure: Float = 0.5

  private let lock = NSRecursiveLock()
  private let work = DispatchQueue(label: "jarvis.wake", qos: .userInitiated)
  private var engine: AVAudioEngine?
  private var generation = 0
  private var lastOther = Date.distantPast

  // Only touched on `work`.
  private var model: OpaquePointer?
  private var waiting: [Float] = []

  var isOpen: Bool {
    lock.lock()
    defer { lock.unlock() }
    return engine != nil
  }

  /// False when iOS stopped the engine, for example after a call or a change of route.
  var isRunning: Bool {
    lock.lock()
    defer { lock.unlock() }
    return engine?.isRunning ?? false
  }

  /// How long ago anything else last used the audio session.
  var quietFor: TimeInterval {
    lock.lock()
    defer { lock.unlock() }
    return Date().timeIntervalSince(lastOther)
  }

  /// Something else is about to use the audio session.
  func giveWay() {
    lock.lock()
    defer { lock.unlock() }
    lastOther = Date()
    stopEngine()
  }

  /// Nobody else is waiting for it, so the session is let go too.
  func close() {
    lock.lock()
    defer { lock.unlock() }
    guard engine != nil else { return }
    stopEngine()
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
  }

  private func stopEngine() {
    guard let engine else { return }
    generation += 1
    engine.inputNode.removeTap(onBus: 0)
    engine.stop()
    self.engine = nil
    // Left set, it would keep the next conversation off the glasses.
    try? AVAudioSession.sharedInstance().setPreferredInput(nil)
  }

  /// Loads the model the first time. False when it cannot be used.
  func load() async -> Bool {
    await withCheckedContinuation { done in
      work.async {
        if self.model == nil,
          let path = Bundle.main.resourceURL?.appendingPathComponent("voicemodel/wake/hey_jarvis.onnx").path {
          self.model = wake_open(path)
        }
        done.resume(returning: self.model != nil)
      }
    }
  }

  /// `heard` is called once, away from the main thread.
  func open(heard: @escaping @Sendable () -> Void) throws {
    lock.lock()
    defer { lock.unlock() }
    guard engine == nil else { return }
    let session = AVAudioSession.sharedInstance()
    // The same settings as a conversation, but mixed, so it never stops other sound.
    try session.setCategory(
      .playAndRecord, mode: .default, options: [.allowBluetoothHFP, .defaultToSpeaker, .mixWithOthers])
    // The iPhone's own microphone: holding the glasses' one open would drain them.
    if let own = session.availableInputs?.first(where: { $0.portType == .builtInMic }) {
      try? session.setPreferredInput(own)
    }
    try? session.setAllowHapticsAndSystemSoundsDuringRecording(true)
    try session.setActive(true)

    let engine = AVAudioEngine()
    let input = engine.inputNode
    let format = input.outputFormat(forBus: 0)
    guard format.sampleRate > 0, format.channelCount > 0 else { throw ListenerError.lostMicrophone }
    generation += 1
    let mine = generation
    let resampler = WakeResampler()
    work.async {
      self.waiting = []
      if let model = self.model { wake_reset(model) }
    }
    input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
      let samples = resampler.samples(from: buffer)
      guard let self, !samples.isEmpty else { return }
      self.work.async { self.hear(samples, generation: mine, heard: heard) }
    }
    engine.prepare()
    do {
      try engine.start()
    } catch {
      input.removeTap(onBus: 0)
      throw error
    }
    self.engine = engine
  }

  private func isCurrent(_ mine: Int) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    return mine == generation && engine != nil
  }

  private func hear(_ samples: [Float], generation mine: Int, heard: @Sendable () -> Void) {
    guard let model, isCurrent(mine) else { return }
    waiting.append(contentsOf: samples)
    let step = Int(WAKE_STEP)
    while waiting.count >= step {
      let score = waiting.withUnsafeBufferPointer { all -> Float in
        guard let start = all.baseAddress else { return -1 }
        return wake_step(model, start)
      }
      waiting.removeFirst(step)
      if score > Self.sure {
        // Closed here, so one "Hey Jarvis" is never heard twice.
        giveWay()
        heard()
        return
      }
    }
  }
}

/// The microphone's sound as 16 kHz mono. Used by one tap only, on its thread.
private final class WakeResampler: @unchecked Sendable {
  private let target = AVAudioFormat(
    commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)
  private var converter: AVAudioConverter?

  func samples(from buffer: AVAudioPCMBuffer) -> [Float] {
    guard let target else { return [] }
    if converter == nil {
      converter = AVAudioConverter(from: buffer.format, to: target)
      converter?.primeMethod = AVAudioConverterPrimeMethod.none
    }
    let capacity = AVAudioFrameCount(Double(buffer.frameLength) * target.sampleRate / buffer.format.sampleRate) + 64
    guard let converter, let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return [] }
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
    guard failure == nil, let channel = out.floatChannelData?[0] else { return [] }
    return Array(UnsafeBufferPointer(start: channel, count: Int(out.frameLength)))
  }
}

/// The switch, and the watch that opens and closes the microphone as Jarvis gets busy.
@MainActor
final class WakeWord: ObservableObject {
  private static let key = "heyJarvis"

  enum State {
    case off, listening, waiting, noMicrophone, broken
  }

  @Published private(set) var isOn = UserDefaults.standard.bool(forKey: WakeWord.key)
  @Published private(set) var state: State = .off
  /// A screen that uses the microphone in its own way is open.
  var isPaused = false {
    didSet { if isPaused { microphone.giveWay() } }
  }
  /// Nobody else is using the audio session.
  var isFree: () -> Bool = { false }
  var onHeard: () -> Void = {}

  private let microphone = WakeMicrophone.shared
  private var watch: Task<Void, Never>?
  private var leaving: NSObjectProtocol?

  var detail: String {
    switch state {
    case .off: return "Off. Works while Jarvis is open"
    case .listening: return "Listening on this iPhone, nothing is kept"
    case .waiting: return "On, waiting for the microphone"
    case .noMicrophone: return "Allow the microphone in Settings"
    case .broken: return "Could not start on this iPhone"
    }
  }

  func begin() {
    // iOS would show the microphone in use after Jarvis has left the screen.
    leaving = NotificationCenter.default.addObserver(
      forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
    ) { [microphone] _ in microphone.close() }
    if isOn { startWatching() }
  }

  func setOn(_ on: Bool) {
    isOn = on
    UserDefaults.standard.set(on, forKey: Self.key)
    if on {
      startWatching()
    } else {
      watch?.cancel()
      watch = nil
      microphone.close()
      state = .off
    }
  }

  private func startWatching() {
    guard watch == nil else { return }
    show(.waiting)
    watch = Task { [weak self] in
      guard await WakeMicrophone.shared.load() else {
        self?.show(.broken)
        return
      }
      while !Task.isCancelled {
        self?.check()
        try? await Task.sleep(nanoseconds: 400_000_000)
      }
    }
  }

  private func check() {
    guard isOn, !Task.isCancelled else { return }
    if microphone.isOpen {
      if microphone.isRunning {
        show(.listening)
        return
      }
      microphone.giveWay()
    }
    guard AVAudioApplication.shared.recordPermission != .denied else {
      show(.noMicrophone)
      return
    }
    // A pause after anything else, so replies, dings and a second question are not cut off.
    guard AVAudioApplication.shared.recordPermission == .granted,
      UIApplication.shared.applicationState == .active, !isPaused, isFree(), microphone.quietFor > 1.5,
      !AVAudioSession.sharedInstance().isOtherAudioPlaying
    else {
      show(.waiting)
      return
    }
    do {
      try microphone.open { [weak self] in
        Task { @MainActor in self?.heardIt() }
      }
      show(.listening)
    } catch {
      VoiceSession.lastError = "Hey Jarvis: \(String(reflecting: error))"
      microphone.giveWay()
      show(.waiting)
    }
  }

  private func heardIt() {
    guard isOn, !isPaused, isFree(), UIApplication.shared.applicationState == .active else { return }
    show(.waiting)
    onHeard()
  }

  private func show(_ new: State) {
    if state != new { state = new }
  }
}
