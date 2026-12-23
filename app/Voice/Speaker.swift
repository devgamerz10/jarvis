import AVFoundation
import Foundation
import JarvisCore

@MainActor
final class Speaker: NSObject, AVSpeechSynthesizerDelegate {
  private let synthesizer = AVSpeechSynthesizer()
  private var fileWriter = AlertFileWriter()
  private var waiting: CheckedContinuation<Void, Never>?
  private var speaking: ObjectIdentifier?
  private var timeout: Task<Void, Never>?
  // The natural voice plays through its own engine, a sentence at a time.
  private var neuralEngine: AVAudioEngine?
  private var neuralPlayer: AVAudioPlayerNode?
  private var feeder: Task<Void, Never>?
  /// Arjun's sound waiting in the player, in samples, until there is enough to begin.
  private var arjunQueued = 0

  override init() {
    super.init()
    synthesizer.delegate = self
  }

  /// When the last sentence was first heard, for Status.
  private(set) var beganAt: Date?

  /// True while a sentence is being spoken aloud.
  var isBusy: Bool { speaking != nil }

  /// The best English voice on this iPhone: a downloaded premium or enhanced voice
  /// when there is one, the built-in voice otherwise.
  static let voice: AVSpeechSynthesisVoice? = {
    let english = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == "en-US" || $0.language == "en-IN" }
    let best = english.max { $0.quality.rawValue < $1.quality.rawValue }
    if let best, best.quality != .default { return best }
    return AVSpeechSynthesisVoice(language: "en-US")
  }()

  /// The voice in use, for the Status screen: "Samantha, standard".
  static var voiceName: String {
    switch NeuralVoice.shared.status {
    case .ready(let seconds) where NeuralVoice.isEnabled:
      return "Natural voice, \(NeuralVoice.voices[NeuralVoice.voiceIndex]). Warm-up \(String(format: "%.1f", seconds)) s"
    case .loading: return "Natural voice is loading"
    case .failed(let reason): return "Natural voice failed: \(reason)"
    default: break
    }
    guard let voice else { return "None" }
    switch voice.quality {
    case .premium: return "\(voice.name), premium"
    case .enhanced: return "\(voice.name), enhanced"
    default: return "\(voice.name), standard. A better one is free in Settings"
    }
  }

  /// Returns when the sentence has been spoken, was stopped, or took far too long.
  /// `playbackOnly` is for speech outside a conversation: the microphone stays shut,
  /// so the glasses play it as clear music-quality sound, not as a phone call.
  func say(_ text: String, playbackOnly: Bool = false) async {
    let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !words.isEmpty else { return }
    stop()
    beganAt = nil
    if playbackOnly {
      VoiceSession.openForSpeech()
    } else {
      _ = try? VoiceSession.open()
    }

    // One utterance a sentence, with a short rest after each, a slightly slower pace
    // and a touch more warmth at the start: spoken in one run it sounds like a machine.
    let sentences = Self.sentences(in: words)
    if Gujarati.isGujarati(words), await sayAsArjun(sentences) { return }
    if await sayNaturally(sentences) { return }
    let utterances = sentences.enumerated().map { index, sentence -> AVSpeechUtterance in
      let utterance = AVSpeechUtterance(string: sentence)
      utterance.voice = Self.voice
      utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.94
      utterance.pitchMultiplier = index == 0 && sentences.count > 1 ? 1.06 : 1.0
      utterance.postUtteranceDelay = index == sentences.count - 1 ? 0 : (index == 0 ? 0.45 : 0.3)
      return utterance
    }
    guard let last = utterances.last else { return }
    let id = ObjectIdentifier(last)
    // Normal speech is about 15 characters a second; this is a generous ceiling.
    let limit = 4 + Double(words.count) * 0.12 + Double(utterances.count) * 0.5

    await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
      waiting = cont
      speaking = id
      for utterance in utterances { synthesizer.speak(utterance) }
      beganAt = Date()
      timeout = Task { [weak self] in
        try? await Task.sleep(nanoseconds: UInt64(limit * 1_000_000_000))
        guard !Task.isCancelled, let self, self.speaking == id else { return }
        // Past the ceiling: stop the voice too, so nobody opens the microphone over it.
        self.stop()
      }
    }
  }

  // MARK: - The natural voice

  /// Speaks with the neural voice. False when it is off, not loaded, or too slow for
  /// the first sentence, so the caller uses Apple's voice; true once it has spoken or
  /// was stopped.
  private func sayNaturally(_ sentences: [String]) async -> Bool {
    let voice = NeuralVoice.shared
    guard voice.isReady, let opening = sentences.first else { return false }
    let token = NSObject()
    let id = ObjectIdentifier(token)
    // Busy from now: the microphone must not open while the first sentence is made.
    speaking = id
    let first = await voice.synthesize(opening, ceiling: 4)
    guard speaking == id else { return true }  // stopped meanwhile
    guard let first, let format = AVAudioFormat(standardFormatWithSampleRate: first.rate, channels: 1) else {
      speaking = nil
      return false
    }

    let engine = AVAudioEngine()
    let player = AVAudioPlayerNode()
    engine.attach(player)
    engine.connect(player, to: engine.mainMixerNode, format: format)
    do {
      try engine.start()
    } catch {
      speaking = nil
      return false
    }
    neuralEngine = engine
    neuralPlayer = player

    let rest = Array(sentences.dropFirst())
    let characters = sentences.reduce(0) { $0 + $1.count }
    let limit = 8 + Double(characters) * 0.15 + Double(sentences.count)
    await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
      waiting = cont
      feeder = Task { [weak self] in
        Self.schedule(first, on: player, format: format)
        player.play()
        self?.beganAt = Date()
        for sentence in rest {
          let clip = await voice.synthesize(sentence, ceiling: 8)
          guard !Task.isCancelled, self?.speaking == id else { return }
          // A sentence that failed is skipped; the pause is kept either way.
          Self.scheduleSilence(0.3, on: player, format: format)
          if let clip { Self.schedule(clip, on: player, format: format) }
        }
        // A last sliver of silence whose end means everything before it was heard.
        guard let tail = Self.silence(0.05, format: format) else {
          self?.done(id)
          return
        }
        player.scheduleBuffer(tail, completionCallbackType: .dataPlayedBack) { _ in
          Task { @MainActor [weak self] in self?.done(id) }
        }
      }
      timeout = Task { [weak self] in
        try? await Task.sleep(nanoseconds: UInt64(limit * 1_000_000_000))
        guard !Task.isCancelled, let self, self.speaking == id else { return }
        self.stop()
      }
    }
    _ = token
    return true
  }

  // MARK: - Arjun, the Gujarati voice

  /// Speaks Gujarati as Arjun, playing the sound while it is still being made. False
  /// when he cannot speak now (off, no files, in the background, no memory), so the
  /// caller uses the small Gujarati voice; true once he has spoken or was stopped.
  private func sayAsArjun(_ sentences: [String]) async -> Bool {
    guard ArjunVoice.isUsable, let opening = sentences.first,
      let format = AVAudioFormat(standardFormatWithSampleRate: ArjunVoice.rate, channels: 1)
    else { return false }
    let token = NSObject()
    let id = ObjectIdentifier(token)
    speaking = id
    let engine = AVAudioEngine()
    let player = AVAudioPlayerNode()
    engine.attach(player)
    engine.connect(player, to: engine.mainMixerNode, format: format)
    do {
      try engine.start()
    } catch {
      speaking = nil
      return false
    }
    neuralEngine = engine
    neuralPlayer = player
    arjunQueued = 0

    let first = await arjun(opening, id: id, format: format)
    guard speaking == id else { return true }  // stopped meanwhile
    guard first else {
      // He made no sound: the small voice says it.
      player.stop()
      engine.stop()
      neuralPlayer = nil
      neuralEngine = nil
      speaking = nil
      return false
    }

    let rest = Array(sentences.dropFirst())
    let characters = sentences.reduce(0) { $0 + $1.count }
    // He makes speech about as fast as he says it; this is a generous ceiling.
    let limit = 15 + Double(characters) * 0.3 + Double(sentences.count) * 2
    await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
      waiting = cont
      feeder = Task { [weak self] in
        for sentence in rest {
          guard let self, !Task.isCancelled, self.speaking == id else { return }
          Self.scheduleSilence(0.3, on: player, format: format)
          // A sentence that failed is skipped; the pause is kept either way.
          _ = await self.arjun(sentence, id: id, format: format)
        }
        guard let self, !Task.isCancelled, self.speaking == id else { return }
        // Too short to have begun by itself.
        if !player.isPlaying {
          player.play()
          self.beganAt = Date()
        }
        guard let tail = Self.silence(0.05, format: format) else {
          self.done(id)
          return
        }
        player.scheduleBuffer(tail, completionCallbackType: .dataPlayedBack) { _ in
          Task { @MainActor [weak self] in self?.done(id) }
        }
      }
      timeout = Task { [weak self] in
        try? await Task.sleep(nanoseconds: UInt64(limit * 1_000_000_000))
        guard !Task.isCancelled, let self, self.speaking == id else { return }
        self.stop()
      }
    }
    _ = token
    return true
  }

  /// One sentence from Arjun into the player, piece by piece. Everything comes back
  /// through the main queue, so the pieces stay in order. True when he made sound.
  private func arjun(_ sentence: String, id: ObjectIdentifier, format: AVAudioFormat) async -> Bool {
    await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
      ArjunVoice.shared.speak(
        sentence,
        onChunk: { [weak self] samples in
          DispatchQueue.main.async {
            MainActor.assumeIsolated { self?.feed(samples, id: id, format: format) }
          }
        },
        done: { heard in DispatchQueue.main.async { cont.resume(returning: heard) } })
    }
  }

  private func feed(_ samples: [Float], id: ObjectIdentifier, format: AVAudioFormat) {
    guard speaking == id, let player = neuralPlayer else { return }
    Self.schedule(NeuralVoice.Clip(samples: samples, rate: ArjunVoice.rate), on: player, format: format)
    arjunQueued += samples.count
    // Begin with 0.4 s in hand, so a slow moment does not leave a gap straight away.
    if !player.isPlaying, Double(arjunQueued) >= ArjunVoice.rate * 0.4 {
      player.play()
      beganAt = Date()
    }
  }

  private static func schedule(_ clip: NeuralVoice.Clip, on player: AVAudioPlayerNode, format: AVAudioFormat) {
    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(clip.samples.count)),
      let channel = buffer.floatChannelData?[0]
    else { return }
    clip.samples.withUnsafeBufferPointer { source in
      guard let base = source.baseAddress else { return }
      channel.update(from: base, count: clip.samples.count)
    }
    buffer.frameLength = AVAudioFrameCount(clip.samples.count)
    player.scheduleBuffer(buffer, completionHandler: nil)
  }

  private static func silence(_ seconds: Double, format: AVAudioFormat) -> AVAudioPCMBuffer? {
    let frames = AVAudioFrameCount(seconds * format.sampleRate)
    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return nil }
    // A new buffer is already zeroed.
    buffer.frameLength = frames
    return buffer
  }

  private static func scheduleSilence(_ seconds: Double, on player: AVAudioPlayerNode, format: AVAudioFormat) {
    if let buffer = silence(seconds, format: format) { player.scheduleBuffer(buffer, completionHandler: nil) }
  }

  /// The text cut at full stops, question marks and exclamation marks. A stop inside
  /// a number or an abbreviation ("4.30", "Dr. Rao") does not cut.
  static func sentences(in text: String) -> [String] {
    var result: [String] = []
    var current = ""
    let characters = Array(text)
    for (index, character) in characters.enumerated() {
      current.append(character)
      guard ".!?".contains(character) else { continue }
      let next = index + 1 < characters.count ? characters[index + 1] : " "
      let afterNext = index + 2 < characters.count ? characters[index + 2] : "A"
      let lastWord = current.dropLast().split(separator: " ").last.map(String.init) ?? ""
      let short = ["dr", "mr", "mrs", "ms", "st", "no", "vs", "rs"].contains(lastWord.lowercased())
      // Gujarati has no capital letters: any Gujarati letter may begin a sentence.
      let gujarati = afterNext.unicodeScalars.first.map { (0x0A80...0x0AFF).contains($0.value) } ?? false
      if next == " ", afterNext.isUppercase || afterNext.isNumber || gujarati, !short {
        result.append(current.trimmingCharacters(in: .whitespaces))
        current = ""
      }
    }
    let rest = current.trimmingCharacters(in: .whitespaces)
    if !rest.isEmpty { result.append(rest) }
    // A transcript has no full stops: cut what is still long at spaces, so a voice
    // model is never handed a minute of speech as one sentence.
    return result.flatMap { pieces(of: $0, longest: 140) }
  }

  private static func pieces(of sentence: String, longest: Int) -> [String] {
    guard sentence.count > longest else { return [sentence] }
    var result: [String] = []
    var current = ""
    for word in sentence.split(separator: " ") {
      if !current.isEmpty && current.count + word.count + 1 > longest {
        result.append(current)
        current = ""
      }
      current += current.isEmpty ? String(word) : " " + word
    }
    if !current.isEmpty { result.append(current) }
    return result
  }

  /// Stops speaking at once and releases whoever is waiting in `say`.
  func stop() {
    // Always: just after queuing, isSpeaking can still read false.
    synthesizer.stopSpeaking(at: .immediate)
    resolve()
  }

  /// The spoken alert file for `alert` in Library/Sounds, if it has been written.
  func alertFile(for alert: PlannedAlert) -> String? {
    guard let directory = Self.soundsDirectory() else { return nil }
    let name = Self.fileName(for: alert)
    let path = directory.appendingPathComponent(name).path
    return FileManager.default.fileExists(atPath: path) ? name : nil
  }

  /// Writes the spoken alert file when missing; returns its name, or nil on failure or
  /// when writing takes longer than `fileTimeout` (the alert then uses the default sound).
  /// The file is written under a temporary name and only renamed when complete, so a
  /// half-written file is never used as a sound.
  func prepareAlertFile(for alert: PlannedAlert) async -> String? {
    if let existing = alertFile(for: alert) { return existing }
    guard let directory = Self.soundsDirectory() else { return nil }
    let name = Self.fileName(for: alert)
    let url = directory.appendingPathComponent(name)
    let temporary = directory.appendingPathComponent("writing-" + name)
    let writer = fileWriter
    let text = alert.text
    let finished = await Self.within(seconds: Self.fileTimeout) {
      _ = try await writer.write(text, to: temporary)
    }
    guard finished else {
      try? FileManager.default.removeItem(at: temporary)
      // A synthesiser that hung or failed is not used again.
      fileWriter = AlertFileWriter()
      return nil
    }
    do {
      if FileManager.default.fileExists(atPath: url.path) {
        try FileManager.default.removeItem(at: url)
      }
      try FileManager.default.moveItem(at: temporary, to: url)
      return name
    } catch {
      try? FileManager.default.removeItem(at: temporary)
      return nil
    }
  }

  /// How long one spoken alert file may take to write.
  private static let fileTimeout: Double = 6

  /// Runs `work` and returns true if it finished without error within `seconds`;
  /// false on error or timeout. On timeout `work` is left to finish on its own.
  private nonisolated static func within(
    seconds: Double, _ work: @escaping @Sendable () async throws -> Void
  ) async -> Bool {
    await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
      let once = ResumeOnce(cont)
      Task.detached {
        do {
          try await work()
          once.resume(true)
        } catch {
          once.resume(false)
        }
      }
      Task.detached {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
        once.resume(false)
      }
    }
  }

  // MARK: - Delegate

  nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
    let id = ObjectIdentifier(utterance)
    Task { @MainActor in self.done(id) }
  }

  nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
    let id = ObjectIdentifier(utterance)
    Task { @MainActor in self.done(id) }
  }

  // MARK: - Helpers

  /// Ignores callbacks for an utterance that was already replaced or stopped.
  private func done(_ id: ObjectIdentifier) {
    guard speaking == id else { return }
    resolve()
  }

  private func resolve() {
    timeout?.cancel()
    timeout = nil
    speaking = nil
    feeder?.cancel()
    feeder = nil
    ArjunVoice.shared.stop()
    arjunQueued = 0
    neuralPlayer?.stop()
    neuralEngine?.stop()
    neuralPlayer = nil
    neuralEngine = nil
    let cont = waiting
    waiting = nil
    cont?.resume()
  }

  /// Library/Sounds inside the app container: one of the places
  /// UNNotificationSound(named:) looks.
  private static func soundsDirectory() -> URL? {
    guard let library = try? FileManager.default.url(
      for: .libraryDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    else { return nil }
    let sounds = library.appendingPathComponent("Sounds", isDirectory: true)
    do {
      try FileManager.default.createDirectory(at: sounds, withIntermediateDirectories: true)
    } catch {
      return nil
    }
    return sounds
  }

  /// Named by the spoken text (stable FNV-1a hash), so the repeats of one alert
  /// share a file and a renamed item gets a new one.
  private static func fileName(for alert: PlannedAlert) -> String {
    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
    for byte in alert.text.utf8 {
      hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01b3
    }
    return "alert-\(String(hash, radix: 16)).caf"
  }
}

/// Resumes a continuation the first time only; later calls do nothing.
private final class ResumeOnce: @unchecked Sendable {
  private let lock = NSLock()
  private var continuation: CheckedContinuation<Bool, Never>?

  init(_ continuation: CheckedContinuation<Bool, Never>) {
    self.continuation = continuation
  }

  func resume(_ value: Bool) {
    lock.lock()
    let pending = continuation
    continuation = nil
    lock.unlock()
    pending?.resume(returning: value)
  }
}

/// Writes AVSpeechSynthesizer output to a 16-bit linear PCM .caf file, a format
/// UNNotificationSound accepts (must be under 30 seconds).
private final class AlertFileWriter: @unchecked Sendable {
  private let synthesizer = AVSpeechSynthesizer()

  private struct WriteError: LocalizedError {
    var errorDescription: String? { "Synthesiser produced no audio" }
  }

  /// State shared with the synthesiser's callback (kept in a class so the
  /// callback mutates no captured local variables).
  private final class FileState {
    let url: URL
    let continuation: CheckedContinuation<Double, Error>
    var file: AVAudioFile?
    var finished = false
    var frames: AVAudioFramePosition = 0
    var sampleRate: Double = 0

    init(url: URL, continuation: CheckedContinuation<Double, Error>) {
      self.url = url
      self.continuation = continuation
    }

    func receive(_ buffer: AVAudioBuffer) {
      guard !finished, let pcm = buffer as? AVAudioPCMBuffer else { return }
      // A zero-length buffer marks the end of the utterance.
      if pcm.frameLength == 0 {
        finished = true
        file = nil  // closes the file
        if frames > 0, sampleRate > 0 {
          continuation.resume(returning: Double(frames) / sampleRate)
        } else {
          continuation.resume(throwing: WriteError())
        }
        return
      }
      do {
        if file == nil {
          sampleRate = pcm.format.sampleRate
          // 16-bit integer linear PCM in a .caf container.
          let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: pcm.format.sampleRate,
            AVNumberOfChannelsKey: pcm.format.channelCount,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
          ]
          file = try AVAudioFile(
            forWriting: url,
            settings: settings,
            commonFormat: pcm.format.commonFormat,
            interleaved: pcm.format.isInterleaved
          )
        }
        try file?.write(from: pcm)
        frames += AVAudioFramePosition(pcm.frameLength)
      } catch {
        finished = true
        file = nil
        continuation.resume(throwing: error)
      }
    }
  }

  /// Returns the length of the written file in seconds.
  func write(_ text: String, to url: URL) async throws -> Double {
    try? FileManager.default.removeItem(at: url)
    let utterance = AVSpeechUtterance(string: text)
    utterance.voice = AVSpeechSynthesisVoice(language: "en-US")

    return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Double, Error>) in
      let state = FileState(url: url, continuation: cont)
      synthesizer.write(utterance) { buffer in
        state.receive(buffer)
      }
    }
  }
}
