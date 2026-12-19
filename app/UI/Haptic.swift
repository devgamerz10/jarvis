// Small taps under the finger, and one soft sound for moving between pages.
// System sounds follow the silent switch and do not touch the audio session.

import AudioToolbox
import UIKit

@MainActor
enum Haptic {
  private static let light = UIImpactFeedbackGenerator(style: .light)
  private static let firm = UIImpactFeedbackGenerator(style: .medium)
  private static let picker = UISelectionFeedbackGenerator()

  private static let tapSound: SystemSoundID = {
    var id: SystemSoundID = 0
    if let url = Bundle.main.url(forResource: "tap", withExtension: "wav") {
      AudioServicesCreateSystemSoundID(url as CFURL, &id)
    }
    return id
  }()

  /// Any button going down.
  static func press() {
    light.impactOccurred(intensity: 0.7)
    light.prepare()
  }

  /// Moving to another page or choice: a tick in the hand and a soft tap in the ear.
  static func select() {
    picker.selectionChanged()
    picker.prepare()
    if tapSound != 0 { AudioServicesPlaySystemSound(tapSound) }
  }

  /// The talk button.
  static func strong() {
    firm.impactOccurred()
    firm.prepare()
  }
}
