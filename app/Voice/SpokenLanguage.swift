// Which language the microphone listens for: worked out by itself (Auto), or held to
// English or Gujarati by the button next to the mic. Kept between launches.

import Foundation

enum SpokenLanguage: String, CaseIterable {
  case auto, english, gujarati

  static let key = "spokenLanguage"

  static var chosen: SpokenLanguage {
    SpokenLanguage(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .auto
  }

  /// Nil for Auto: the phone has to judge.
  var forcedGujarati: Bool? {
    switch self {
    case .auto: return nil
    case .english: return false
    case .gujarati: return true
    }
  }

  var next: SpokenLanguage {
    switch self {
    case .auto: return .english
    case .english: return .gujarati
    case .gujarati: return .auto
    }
  }

  var title: String {
    switch self {
    case .auto: return "Auto"
    case .english: return "English"
    case .gujarati: return "ગુજરાતી"
    }
  }
}
