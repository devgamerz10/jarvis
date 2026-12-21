// Tells voices apart: turns a second and a half of speech into numbers that are close
// for the same person (CAM++, by 3D-Speaker, 30 MB, inside the app). Runs on the
// iPhone. The grouping itself is in JarvisCore.

import Combine
import Foundation
import JarvisCore
import SherpaOnnx

final class VoiceEngine: @unchecked Sendable {
  static let shared = VoiceEngine()

  private let queue = DispatchQueue(label: "jarvis.voice-engine", qos: .userInitiated)
  // Touched on `queue` only.
  private var extractor: SherpaOnnxSpeakerEmbeddingExtractorWrapper?
  private var finder = SpeechFinder()
  private var piece = 0

  private static var model: URL? {
    Bundle.main.resourceURL?.appendingPathComponent("voicemodel/speaker/campplus.onnx")
  }

  /// Forgets how loud the last meeting was.
  func beginMeeting() {
    queue.async { [self] in
      finder = SpeechFinder()
      piece = 0
    }
  }

  func release() {
    queue.async { [self] in extractor = nil }
  }

  /// The voices in one passage of a meeting. `start` is when the passage began.
  func windows(in samples: [Float], start: Double) async -> [VoiceWindow] {
    await withCheckedContinuation { (cont: CheckedContinuation<[VoiceWindow], Never>) in
      queue.async { [self] in
        var found: [VoiceWindow] = []
        for part in finder.pieces(in: samples) {
          for window in SpeechFinder.windows(in: part) {
            guard let voice = voice(Array(samples[window.hears])) else { continue }
            let rate = Double(SpeechFinder.rate)
            found.append(
              VoiceWindow(
                piece: piece,
                start: start + Double(window.owns.lowerBound) / rate,
                end: start + Double(window.owns.upperBound) / rate,
                loudness: Self.loudness(samples[window.owns]),
                voice: voice))
          }
          piece += 1
        }
        cont.resume(returning: found)
      }
    }
  }

  /// One person's voice from a longer reading; nil when there was too little speech.
  func owner(from samples: [Float]) async -> [Float]? {
    await withCheckedContinuation { (cont: CheckedContinuation<[Float]?, Never>) in
      queue.async { [self] in
        var finder = SpeechFinder()
        var speech: [Float] = []
        for part in finder.pieces(in: samples) { speech += samples[part] }
        guard speech.count >= SpeechFinder.rate * 6 else {
          cont.resume(returning: nil)
          return
        }
        cont.resume(returning: voice(Array(speech.prefix(SpeechFinder.rate * 30))))
      }
    }
  }

  // MARK: - On the queue

  private func voice(_ samples: [Float]) -> [Float]? {
    guard loaded(), let extractor else { return nil }
    let stream = extractor.createStream()
    stream.acceptWaveform(samples: samples, sampleRate: SpeechFinder.rate)
    stream.inputFinished()
    let voice = extractor.compute(stream: stream)
    return voice.isEmpty ? nil : SpeakerGrouping.unit(voice)
  }

  private func loaded() -> Bool {
    if extractor != nil { return true }
    // The library stops the app on a model it cannot read, so never hand it a missing file.
    guard let path = Self.model?.path, FileManager.default.fileExists(atPath: path) else { return false }
    var config = sherpaOnnxSpeakerEmbeddingExtractorConfig(model: path, numThreads: 2)
    let made = SherpaOnnxSpeakerEmbeddingExtractorWrapper(config: &config)
    if made.impl != nil { extractor = made }
    return extractor != nil
  }

  private static func loudness(_ samples: ArraySlice<Float>) -> Float {
    guard !samples.isEmpty else { return 0 }
    var sum: Float = 0
    for sample in samples { sum += sample * sample }
    return (sum / Float(samples.count)).squareRoot()
  }
}

/// The owner's voice, as numbers, never as sound. The glasses' microphone and the
/// iPhone's make the same voice sound different, so each keeps its own.
struct OwnerVoice: Codable {
  var phone: [Float]?
  var glasses: [Float]?
}

@MainActor
final class OwnerVoiceStore: ObservableObject {
  static let shared = OwnerVoiceStore()

  @Published private(set) var voice: OwnerVoice
  private let file = JSONFile<OwnerVoice>(name: "owner-voice")

  private init() {
    voice = file.load().first ?? OwnerVoice()
  }

  var isTaught: Bool { voice.phone != nil || voice.glasses != nil }

  /// The one made with the same kind of microphone, or the other when that is all there is.
  func match(glasses: Bool) -> [Float]? {
    glasses ? voice.glasses ?? voice.phone : voice.phone ?? voice.glasses
  }

  func learn(_ numbers: [Float], glasses: Bool) {
    if glasses { voice.glasses = numbers } else { voice.phone = numbers }
    file.save([voice])
  }

  func forget() {
    voice = OwnerVoice()
    file.save([])
  }

  var detail: String {
    switch (voice.phone != nil, voice.glasses != nil) {
    case (true, true): return "Known on the iPhone and the glasses"
    case (true, false): return "Known on the iPhone microphone"
    case (false, true): return "Known on the glasses microphone"
    case (false, false): return "So meetings show which words are yours"
    }
  }
}
