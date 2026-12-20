// Which language a meeting is transcribed in. English uses the long-standing
// recogniser; Gujarati needs Apple's newer transcriber, and gets no summary
// because the on-device model cannot read it.

import Foundation

enum RecapLanguage: String, CaseIterable, Identifiable {
  case english
  case gujarati

  var id: String { rawValue }

  /// Each language named in its own script.
  var label: String {
    switch self {
    case .english: return "English"
    case .gujarati: return "ગુજરાતી"
    }
  }

  private static let key = "recapLanguage"

  /// The choice kept between launches; English until one is made.
  static var remembered: RecapLanguage {
    get { UserDefaults.standard.string(forKey: key).flatMap(RecapLanguage.init(rawValue:)) ?? .english }
    set { UserDefaults.standard.set(newValue.rawValue, forKey: key) }
  }
}

/// Sentences for Gujarati meetings, spoken or shown.
enum GujaratiPhrases {
  static let unsupported = "This iPhone has no Gujarati listening yet."
  static let filesFailed = "I could not get the Gujarati files. Check the internet and try again."
  static let gettingFiles = "Getting the Gujarati files\u{2026}"
  /// Shown on the recap in place of a summary.
  static let noSummary = "No summary yet. Download the Gujarati notes model in Status, then tap Write summary. The transcript is saved."
  static let saved = "Meeting saved. I could not summarise the Gujarati."
}
