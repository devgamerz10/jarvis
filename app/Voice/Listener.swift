import AVFoundation
import Combine
import Foundation
import JarvisCore
import Speech

enum ListenerError: LocalizedError {
  case notAllowed
  case noRecognizer
  case lostMicrophone

  var errorDescription: String? {
    switch self {
    case .notAllowed: return "Microphone or speech recognition is not allowed."
    case .noRecognizer: return "On-device English speech recognition is not available."
    case .lostMicrophone: return "The microphone stopped."
    }
  }
}

/// The shared audio session for listening and speaking.
enum VoiceSession {
  /// The last reason the audio session would not open, shown on Status.
  @MainActor static var lastError = "none"

  /// `preferGlasses` is false when the glasses have just dropped: asking for them again
  /// sends the microphone straight back to the device that went away.
  static func open(preferGlasses: Bool = true) throws -> (name: String, isBluetooth: Bool) {
    WakeMicrophone.shared.giveWay()
    let session = AVAudioSession.sharedInstance()
    // .defaultToSpeaker: without glasses, replies come from the loudspeaker, not the earpiece.
    do {
      try session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothHFP, .defaultToSpeaker])
      // Without this iOS mutes the ready buzz while the microphone is open.
      try? session.setAllowHapticsAndSystemSoundsDuringRecording(true)
      try session.setActive(true)
    } catch {
      let text = String(reflecting: error)
      Task { @MainActor in VoiceSession.lastError = text }
      throw error
    }
    // Prefer the glasses (Bluetooth HFP) over the phone's own microphone.
    if preferGlasses, let hfp = session.availableInputs?.first(where: { $0.portType == .bluetoothHFP }) {
      try? session.setPreferredInput(hfp)
    }
    let input = session.currentRoute.inputs.first
    return (input?.portName ?? "no input", input?.portType == .bluetoothHFP)
  }

  /// For speaking with the microphone shut (the brief buttons).
  static func openForSpeech() {
    WakeMicrophone.shared.giveWay()
    let session = AVAudioSession.sharedInstance()
    try? session.setCategory(.playback, mode: .spokenAudio, options: [])
    try? session.setActive(true)
  }

  static func close() {
    WakeMicrophone.shared.giveWay()
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
  }

  static func permissionsGranted() async -> Bool {
    guard await AVAudioApplication.requestRecordPermission() else { return false }
    let status = await withCheckedContinuation { (cont: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in
      SFSpeechRecognizer.requestAuthorization { cont.resume(returning: $0) }
    }
    return status == .authorized
  }
}

@MainActor
final class Listener: ObservableObject {
  @Published private(set) var partial: String = ""
  @Published private(set) var inputName: String = ""
  @Published private(set) var isBluetooth: Bool = false
  /// How loud the microphone is now, 0 to 1. Read by the Dynamic Island.
  private(set) var level: Double = 0
  /// The last thing said, as 16 kHz samples; kept only while Gujarati is switched on.
  private(set) var lastAudio: [Float] = []
  /// The Gujarati reading of what is being said; nil when Gujarati is not on the phone.
  private(set) var live: LiveReading?
  /// When he stopped speaking, as near as the microphone can tell.
  private(set) var quietSince = Date()
  /// How long the microphone took to open, for Status.
  private(set) var openedIn: Double = 0
  /// Quieter than this is a pause. Below the level that counts as speech, so a soft
  /// word at the end of a sentence is not taken for silence.
  private static let pauseLevel = 0.33
  /// A Gujarati sentence is over after this much real quiet.
  private static let gujaratiPause: Double = 1.0

  /// An English sentence is over when the microphone has been quiet this long and no new
  /// words have come for a little while.
  private static let englishPause: Double = 1.0
  private static let englishWordsPause: Double = 0.7

  /// Reads whether the glasses are available as a microphone without opening it,
  /// so the screens are right before the first conversation. The category is set
  /// (not activated) because Bluetooth inputs are only listed under play-and-record.
  func refreshRoute() {
    let session = AVAudioSession.sharedInstance()
    // "Hey Jarvis" already has these settings; setting them again would interrupt it.
    if !WakeMicrophone.shared.isOpen {
      try? session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothHFP, .defaultToSpeaker])
    }
    if let glasses = session.availableInputs?.first(where: { $0.portType == .bluetoothHFP }) {
      inputName = glasses.portName
      isBluetooth = true
    } else {
      inputName = session.availableInputs?.first?.portName ?? ""
      isBluetooth = false
    }
  }

  /// Names to listen for: clients and corrected words.
  var names: () -> [String] = { [] }

  /// Silence or noise only: give up after this long instead of holding the mic for maxSeconds.
  private let noSpeechSeconds: Double = 8
  private var stopRequested = false
  private var current: ListenRun?

  /// `onReady` is called once, when the microphone is open and words will be heard.
  func listen(
    maxSeconds: Double = 30, silenceSeconds: Double = 1.2, onReady: (() -> Void)? = nil
  ) async throws -> String {
    stopRequested = false
    finishRequested = false
    micPaused = false
    partial = ""
    level = 0
    defer { level = 0 }
    lastAudio = []
    // English words are not what ends a Gujarati sentence, so quiet ends it too.
    let keepAudio = GujaratiPack.isUsable
    let live = keepAudio ? LiveReading() : nil
    self.live = live
    defer { live?.close() }
    var loudTicks = 0
    var soundTicks = 0
    var lastLoud = Date()
    var lastSound = Date()
    let asked = Date()
    guard await VoiceSession.permissionsGranted() else { throw ListenerError.notAllowed }
    guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
      recognizer.supportsOnDeviceRecognition
    else { throw ListenerError.noRecognizer }

    var start = Date()
    var deadline = start.addingTimeInterval(maxSeconds)
    var hardLimit = start.addingTimeInterval(maxSeconds + 2)
    var kept = ""  // words heard before the microphone was reopened
    var reopened = false
    var openFailures = 0
    var reopens = 0

    while true {
      // Cancelled while waiting: do not open the microphone again after it was closed.
      if stopRequested || Task.isCancelled { throw ListenerError.lostMicrophone }
      let run = ListenRun(keepAudio: keepAudio, names: names())
      current = run
      do {
        let route = try run.start(with: recognizer, preferGlasses: reopens == 0)
        openFailures = 0
        run.setMuted(micPaused)
        inputName = route.name
        isBluetooth = route.isBluetooth
        if !reopened {
          openedIn = Date().timeIntervalSince(asked)
          onReady?()
        }
      } catch {
        run.cancel()
        current = nil
        // Kept for the Status screen: which try failed, and how.
        VoiceSession.lastError = "Microphone, try \(openFailures + 1): \(String(reflecting: error))"
        // Started from the Action Button, iOS can refuse the microphone for the first
        // moment, until the Live Activity is up. Wait a little and try again.
        openFailures += 1
        if openFailures > 20 || stopRequested || Task.isCancelled {
          // Words already heard are worth more than an error.
          if !kept.isEmpty && !stopRequested && !Task.isCancelled {
            partial = kept
            return kept
          }
          throw ListenerError.lostMicrophone
        }
        try? await Task.sleep(nanoseconds: 200_000_000)
        continue
      }

      var lastText = ""
      var lastLive = live?.text ?? ""
      var lastChange = Date()
      var lastTick = Date()
      var interrupted = false
      while true {
        try? await Task.sleep(nanoseconds: 100_000_000)
        let snap = run.snapshot
        let now = Date()
        level = micPaused ? 0 : snap.level
        if micPaused {
          // Time with the microphone off does not count towards any of the limits.
          // Moved by the real length of the tick, which is always a little over 0.1 s.
          let passed = now.timeIntervalSince(lastTick)
          lastChange = now
          start = start.addingTimeInterval(passed)
          deadline = deadline.addingTimeInterval(passed)
          hardLimit = hardLimit.addingTimeInterval(passed)
        }
        lastTick = now
        if keepAudio && !micPaused && snap.level > 0.45 {
          loudTicks += 1
          lastLoud = now
        }
        if micPaused || snap.level > Self.pauseLevel { lastSound = now }
        if !micPaused && snap.level > Self.pauseLevel { soundTicks += 1 }
        if snap.text != lastText {
          lastText = snap.text
          lastChange = now
          if live?.hidesEnglish != true { partial = Self.join(kept, lastText) }
        }
        if let live, !micPaused {
          let before = lastAudio
          live.follow(count: before.count + run.audioCount) { before + run.audio }
          if live.isGujarati == true, live.text != lastLive {
            lastLive = live.text
            lastChange = now
            partial = lastLive
          } else if live.isGujarati == false, partial.isEmpty || Gujarati.isGujarati(partial) {
            partial = Self.join(kept, lastText)
          }
        }
        if stopRequested || finishRequested || Task.isCancelled { break }
        if snap.interrupted {
          interrupted = true
          break
        }
        if now >= deadline { break }
        // The English recogniser gives up, or stops finding words, in the middle of a
        // Gujarati sentence. While he is still speaking, keep the microphone open.
        let stillSpeaking = keepAudio && loudTicks >= 3 && now.timeIntervalSince(lastLoud) < silenceSeconds
        if (snap.isFinal || snap.failed) && !stillSpeaking { break }
        let heardSomething = !Self.join(kept, lastText).isEmpty || !lastLive.isEmpty
        // Gujarati words reach the screen a moment after they are said, so waiting for them
        // to stop changing waits too long. The microphone itself says when he has stopped.
        if live?.isGujarati == true, !lastLive.isEmpty, loudTicks >= 5,
          now.timeIntervalSince(lastSound) >= Self.gujaratiPause { break }
        // In a noisy room the quiet never comes, so words that stopped long ago end it too.
        let wordsStopped = now.timeIntervalSince(lastChange)
        // The words reach the recogniser late, so the quiet itself ends it sooner. Only when
        // the microphone hears him well enough to tell speech from quiet.
        if live?.isGujarati != true, heardSomething, soundTicks >= 5, wordsStopped >= Self.englishWordsPause,
          now.timeIntervalSince(lastSound) >= min(Self.englishPause, silenceSeconds) { break }
        if heardSomething && wordsStopped >= silenceSeconds && (!stillSpeaking || wordsStopped >= 4) { break }
        if !heardSomething && !stillSpeaking && now.timeIntervalSince(start) >= noSpeechSeconds { break }
        // Speech the English recogniser made nothing of, then quiet: it was Gujarati.
        if !heardSomething && loudTicks >= 5 && now.timeIntervalSince(lastLoud) >= silenceSeconds { break }
      }

      if interrupted {
        // Review Focus 5: the route changed (glasses dropped); reopen once on what is left.
        kept = Self.join(kept, lastText)
        run.cancel()
        lastAudio += run.audio
        current = nil
        if Date() >= deadline || stopRequested || Task.isCancelled {
          partial = kept
          return kept
        }
        // A route can change more than once in a moment (glasses or earphones joining
        // and leaving), so the microphone is reopened up to three times.
        reopens += 1
        if reopens > 3 {
          if !kept.isEmpty {
            partial = kept
            return kept
          }
          throw ListenerError.lostMicrophone
        }
        reopened = true
        try? await Task.sleep(nanoseconds: 250_000_000)
        continue
      }

      quietSince = loudTicks > 0 ? lastSound : lastChange
      // Let the recogniser deliver its final text, never past maxSeconds + 2. Gujarati has
      // its own reading, so there is nothing to wait for.
      run.finishAudio()
      let finalWait = min(hardLimit, Date().addingTimeInterval(live?.isGujarati == true ? 0 : 0.8))
      while Date() < finalWait && !stopRequested && !Task.isCancelled {
        let snap = run.snapshot
        if snap.isFinal || snap.failed { break }
        try? await Task.sleep(nanoseconds: 100_000_000)
      }
      let text = Self.join(kept, run.snapshot.text)
      run.cancel()
      lastAudio += run.audio
      if current === run { current = nil }
      if live?.isGujarati != true { partial = text }
      return text
    }
  }

  /// True while the microphone is switched off for a moment in the middle of listening.
  @Published private(set) var micPaused = false

  /// The microphone button on the island: off for a noisy moment, on again after.
  func toggleMic() {
    micPaused.toggle()
    current?.setMuted(micPaused)
  }

  /// "Done" on the island: stop listening now and keep what was heard.
  func finishNow() {
    finishRequested = true
  }
  private var finishRequested = false

  func stop() {
    stopRequested = true
    current?.cancel()
  }

  private static func join(_ first: String, _ second: String) -> String {
    let a = first.trimmingCharacters(in: .whitespacesAndNewlines)
    let b = second.trimmingCharacters(in: .whitespacesAndNewlines)
    if a.isEmpty { return b }
    if b.isEmpty { return a }
    return a + " " + b
  }
}

/// One microphone opening: engine tap, recognition task and route watching.
/// Not actor-isolated, so the audio and recogniser callbacks run on their own threads.
private final class ListenRun: @unchecked Sendable {
  struct Snapshot {
    var text: String
    var isFinal: Bool
    var failed: Bool
    var interrupted: Bool
    var level: Double = 0
  }

  private let engine = AVAudioEngine()
  private let request = SFSpeechAudioBufferRecognitionRequest()
  private let utterance: UtteranceAudio?

  init(keepAudio: Bool = false, names: [String] = []) {
    request.contextualStrings = Array(names.filter { !$0.isEmpty }.prefix(100))
    utterance = keepAudio ? UtteranceAudio() : nil
  }

  var audio: [Float] { utterance?.taken ?? [] }
  var audioCount: Int { utterance?.count ?? 0 }
  private var task: SFSpeechRecognitionTask?
  private var observers: [NSObjectProtocol] = []
  private var tapInstalled = false
  private var audioEnded = false
  private let lock = NSLock()
  private var state = Snapshot(text: "", isFinal: false, failed: false, interrupted: false)

  var snapshot: Snapshot {
    lock.lock()
    var copy = state
    lock.unlock()
    if tapInstalled && !audioEnded && !engine.isRunning {
      copy.interrupted = true
    }
    return copy
  }

  func start(with recognizer: SFSpeechRecognizer, preferGlasses: Bool = true) throws -> (name: String, isBluetooth: Bool) {
    let route = try VoiceSession.open(preferGlasses: preferGlasses)
    request.shouldReportPartialResults = true
    request.requiresOnDeviceRecognition = true

    let input = engine.inputNode
    let format = input.outputFormat(forBus: 0)
    guard format.sampleRate > 0, format.channelCount > 0 else {
      throw ListenerError.lostMicrophone
    }
    let request = self.request
    input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
      // While the microphone is off, nothing it hears reaches the recogniser.
      if self?.isMuted == true { return }
      request.append(buffer)
      self?.utterance?.append(buffer)
      self?.measure(buffer)
    }
    tapInstalled = true
    engine.prepare()
    try engine.start()

    task = recognizer.recognitionTask(with: request) { [weak self] result, error in
      self?.receive(result, error)
    }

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
    return route
  }

  private var muted = false

  func setMuted(_ value: Bool) {
    lock.lock()
    muted = value
    lock.unlock()
  }

  private var isMuted: Bool {
    lock.lock()
    defer { lock.unlock() }
    return muted
  }

  /// Stops the microphone and tells the recogniser no more audio is coming.
  func finishAudio() {
    guard !audioEnded else { return }
    audioEnded = true
    if tapInstalled {
      engine.inputNode.removeTap(onBus: 0)
    }
    engine.stop()
    request.endAudio()
  }

  func cancel() {
    finishAudio()
    task?.cancel()
    task = nil
    for observer in observers {
      NotificationCenter.default.removeObserver(observer)
    }
    observers = []
  }

  private func receive(_ result: SFSpeechRecognitionResult?, _ error: Error?) {
    lock.lock()
    defer { lock.unlock() }
    if let result = result {
      state.text = result.bestTranscription.formattedString
      if result.isFinal { state.isFinal = true }
    }
    if error != nil { state.failed = true }
  }

  private func measure(_ buffer: AVAudioPCMBuffer) {
    guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
    var sum: Double = 0
    for index in 0..<Int(buffer.frameLength) {
      sum += Double(samples[index]) * Double(samples[index])
    }
    let level = LiveState.level(rms: (sum / Double(buffer.frameLength)).squareRoot())
    lock.lock()
    state.level = level
    lock.unlock()
  }

  private func markInterrupted() {
    lock.lock()
    state.interrupted = true
    lock.unlock()
  }
}
