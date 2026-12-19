// The ding and buzz that mean "the microphone is open, speak now".

import AVFoundation
import AudioToolbox
import UIKit

@MainActor
final class ReadyCue {
  private var player: AVAudioPlayer?
  private let tap = UIImpactFeedbackGenerator(style: .medium)

  func play() {
    if player == nil, let url = Bundle.main.url(forResource: "ding", withExtension: "wav") {
      player = try? AVAudioPlayer(contentsOf: url)
    }
    player?.currentTime = 0
    player?.play()
    // The tap generator only works on screen; behind the Lock Screen the phone's own buzz is used.
    if UIApplication.shared.applicationState == .active {
      tap.impactOccurred()
    } else {
      AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
    }
  }
}
