// Added for Jarvis's phone test: load, speak and let go, with a small memory pool.
import Foundation
import MLX

public final class PhoneVoice {
  private let tts: Zonos3TTS

  public init(directory: URL) throws {
    MLX.Memory.cacheLimit = 64 * 1024 * 1024
    tts = try Zonos3TTS(directory: directory)
  }

  /// `onChunk` gets the sound as it is made (44.1 kHz mono); returning false stops it.
  public func speak(
    _ text: String, speaker: [Float], seed: UInt64, onChunk: (([Float]) -> Bool)? = nil
  ) throws -> SynthesisResult {
    var options = SynthesisOptions()
    options.seed = seed
    options.maxFrames = 450
    return try tts.synthesize(text: text, speakerEmbedding: speaker, options: options, onChunk: onChunk)
  }

  /// Call after the last reference is gone.
  public static func clear() { MLX.Memory.clearCache() }
  /// The most memory the voice held at once, in bytes.
  public static var peakBytes: Int { MLX.Memory.peakMemory }
}
