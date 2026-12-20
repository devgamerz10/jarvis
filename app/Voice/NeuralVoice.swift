// The natural voice: Kokoro, a neural speech model that runs on the iPhone through
// sherpa-onnx. The model files are in the app, under voicemodel/. It is loaded once,
// off the main thread, and only while Jarvis is on screen: it needs about 400 MB.
// Speaker falls back to Apple's voice whenever this one is off, loading, or slow.

import Foundation
import JarvisCore
import SherpaOnnx

final class NeuralVoice: @unchecked Sendable {
  static let shared = NeuralVoice()

  /// One spoken sentence, as samples.
  struct Clip: Sendable {
    let samples: [Float]
    let rate: Double
  }

  enum Status: Equatable {
    case idle
    case loading
    case ready(warmSeconds: Double)
    case failed(String)
  }

  /// The model's voices, in its own order: the position is the speaker number.
  static let voices = [
    "Blend (American woman)", "Bella (American woman)", "Nicole (American woman, soft)",
    "Sarah (American woman)", "Sky (American woman)", "Adam (American man)",
    "Michael (American man)", "Emma (British woman)", "Isabella (British woman)",
    "George (British man)", "Lewis (British man)",
  ]
  static let enabledKey = "neuralVoice"
  static let voiceKey = "neuralVoiceIndex"
  /// George: a calm British man.
  static let defaultVoice = 9

  static var isEnabled: Bool {
    UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
  }

  static var voiceIndex: Int {
    let saved = UserDefaults.standard.object(forKey: voiceKey) as? Int ?? defaultVoice
    return voices.indices.contains(saved) ? saved : defaultVoice
  }

  private let queue = DispatchQueue(label: "jarvis.neural-voice", qos: .userInitiated)
  private let lock = NSLock()
  private var state = Status.idle
  private var engine: SherpaOnnxOfflineTtsWrapper?  // touched on `queue` only
  /// The Gujarati voice, loaded the first time a Gujarati sentence is spoken.
  private var gujarati: SherpaOnnxOfflineTtsWrapper?  // touched on `queue` only
  private var gujaratiTried = false

  var status: Status {
    lock.lock()
    defer { lock.unlock() }
    return state
  }

  var isReady: Bool {
    if case .ready = status { return Self.isEnabled }
    return false
  }

  /// Loads the model if it is switched on and not loaded yet. Safe to call often.
  func prepare() {
    guard Self.isEnabled else { return }
    lock.lock()
    let waiting = state == .idle
    if waiting { state = .loading }
    lock.unlock()
    guard waiting else { return }
    queue.async { [self] in
      let result = load()
      lock.lock()
      state = result
      lock.unlock()
    }
  }

  /// Lets go of the voices to make room; `prepare()` loads them again.
  func release() async {
    await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
      queue.async { [self] in
        engine = nil
        gujarati = nil
        gujaratiTried = false
        lock.lock()
        if case .ready = state { state = .idle }
        lock.unlock()
        cont.resume()
      }
    }
  }

  /// The sentence as audio, or nil when the voice is not ready, fails, or takes longer
  /// than `ceiling` seconds. A late answer is thrown away.
  func synthesize(_ text: String, ceiling: Double) async -> Clip? {
    guard isReady else { return nil }
    let voice = Self.voiceIndex
    let race = CeilingRace<Clip>()
    queue.async { [self] in
      race.finish(Gujarati.isGujarati(text) ? generateGujarati(text) : generate(text, voice: voice))
    }
    let clock = Task {
      try? await Task.sleep(nanoseconds: UInt64(ceiling * 1_000_000_000))
      race.finish(nil)
    }
    let clip = await withCheckedContinuation { race.wait($0) }
    clock.cancel()
    return clip
  }

  // MARK: - On the queue

  private func load() -> Status {
    guard let folder = Bundle.main.resourceURL?.appendingPathComponent("voicemodel/kokoro-en-v0_19") else {
      return .failed("No app bundle")
    }
    let model = folder.appendingPathComponent("model.onnx").path
    let voices = folder.appendingPathComponent("voices.bin").path
    let tokens = folder.appendingPathComponent("tokens.txt").path
    let data = folder.appendingPathComponent("espeak-ng-data").path
    for path in [model, voices, tokens, data] where !FileManager.default.fileExists(atPath: path) {
      return .failed("Missing \((path as NSString).lastPathComponent)")
    }

    let kokoro = sherpaOnnxOfflineTtsKokoroModelConfig(model: model, voices: voices, tokens: tokens, dataDir: data)
    // Four of the six cores: the two efficiency cores would only slow it down.
    let modelConfig = sherpaOnnxOfflineTtsModelConfig(kokoro: kokoro, numThreads: 4)
    var config = sherpaOnnxOfflineTtsConfig(model: modelConfig)
    let made = SherpaOnnxOfflineTtsWrapper(config: &config)
    guard made.tts != nil else { return .failed("The model would not load") }
    engine = made

    // The first sentence is always the slowest; spend it here, and time it.
    let began = Date()
    guard generate("Yes?", voice: Self.voiceIndex) != nil else {
      engine = nil
      return .failed("The model made no sound")
    }
    return .ready(warmSeconds: Date().timeIntervalSince(began))
  }

  private func generateGujarati(_ text: String) -> Clip? {
    if gujarati == nil && !gujaratiTried {
      gujaratiTried = true
      if let folder = Bundle.main.resourceURL?.appendingPathComponent("voicemodel/vits-mimic3-gu_IN-cmu-indic_low") {
        let model = folder.appendingPathComponent("gu_IN-cmu-indic_low.onnx").path
        let tokens = folder.appendingPathComponent("tokens.txt").path
        let data = folder.appendingPathComponent("espeak-ng-data").path
        if [model, tokens, data].allSatisfy({ FileManager.default.fileExists(atPath: $0) }) {
          let vits = sherpaOnnxOfflineTtsVitsModelConfig(model: model, tokens: tokens, dataDir: data)
          var config = sherpaOnnxOfflineTtsConfig(model: sherpaOnnxOfflineTtsModelConfig(vits: vits, numThreads: 2))
          let made = SherpaOnnxOfflineTtsWrapper(config: &config)
          if made.tts != nil { gujarati = made }
        }
      }
    }
    guard let gujarati else { return nil }
    let audio = gujarati.generate(text: text, sid: 0, speed: 1.0)
    let samples = audio.samples
    let rate = Double(audio.sampleRate)
    guard !samples.isEmpty, rate > 0 else { return nil }
    return Clip(samples: samples, rate: rate)
  }

  private func generate(_ text: String, voice: Int) -> Clip? {
    guard let engine else { return nil }
    let audio = engine.generate(text: text, sid: voice, speed: 1.0)
    let samples = audio.samples
    let rate = Double(audio.sampleRate)
    guard !samples.isEmpty, rate > 0 else { return nil }
    return Clip(samples: samples, rate: rate)
  }
}
