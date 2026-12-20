// Keeps Jarvis able to answer the glasses button while the phone is locked.
// iOS lets an app in the background switch an audio session that is already
// running to the microphone, but not start one from nothing. So while the
// button switch is on and Jarvis is in the background, a silent stream plays,
// mixed with other audio (music keeps playing). A conversation then takes the
// session over, and the silent stream resumes when it ends.

import AVFoundation
import Foundation

@MainActor
final class BackgroundKeeper {
  private let engine = AVAudioEngine()
  private let player = AVAudioPlayerNode()
  private var wired = false
  private(set) var isRunning = false

  /// Starts the silent stream. Safe to call twice.
  func start() {
    // The engine can stop by itself when the route changes; the flag alone would lie.
    guard !(isRunning && engine.isRunning) else { return }
    isRunning = false
    let session = AVAudioSession.sharedInstance()
    do {
      try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
      try session.setActive(true)
      if !wired {
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: nil)
        engine.mainMixerNode.outputVolume = 0
        wired = true
      }
      let format = engine.mainMixerNode.outputFormat(forBus: 0)
      guard format.sampleRate > 0,
        let silence = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(format.sampleRate))
      else { return }
      silence.frameLength = silence.frameCapacity
      try engine.start()
      player.scheduleBuffer(silence, at: nil, options: .loops)
      player.play()
      isRunning = true
      VoiceSession.lastError = "none"
    } catch {
      VoiceSession.lastError = "Keep-alive: \(String(reflecting: error))"
    }
  }

  func stop() {
    guard isRunning else { return }
    player.stop()
    engine.stop()
    isRunning = false
  }
}
