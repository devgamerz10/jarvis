// What was just said, kept as 16 kHz mono samples while the English recogniser
// listens, so the same words can be read by the Gujarati model afterwards.
// Filled from the audio thread; never written to disk.

import AVFoundation
import Foundation

final class UtteranceAudio: @unchecked Sendable {
  static let rate: Double = 16_000
  /// Half a minute is the longest a command can be.
  private static let most = Int(35 * rate)

  private let lock = NSLock()
  private var samples: [Float] = []
  private var converter: AVAudioConverter?
  private let target = AVAudioFormat(
    commonFormat: .pcmFormatFloat32, sampleRate: UtteranceAudio.rate, channels: 1, interleaved: false)

  var taken: [Float] {
    lock.lock()
    defer { lock.unlock() }
    return samples
  }

  var count: Int {
    lock.lock()
    defer { lock.unlock() }
    return samples.count
  }

  /// Called on the audio thread with the microphone's own format.
  func append(_ buffer: AVAudioPCMBuffer) {
    guard let target, let converted = convert(buffer, to: target), let channel = converted.floatChannelData?[0]
    else { return }
    let fresh = UnsafeBufferPointer(start: channel, count: Int(converted.frameLength))
    lock.lock()
    if samples.count < Self.most { samples.append(contentsOf: fresh) }
    lock.unlock()
  }

  private func convert(_ buffer: AVAudioPCMBuffer, to target: AVAudioFormat) -> AVAudioPCMBuffer? {
    if buffer.format == target { return buffer }
    if converter == nil {
      let made = AVAudioConverter(from: buffer.format, to: target)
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
