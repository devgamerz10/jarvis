import Foundation
import JarvisCore

/// The only place a date is read from speech: the model never decides one.
enum DateFinder {
  /// The first date NSDataDetector finds in `text`, or nil.
  /// NSDataDetector has no public reference-date setting, so relative words
  /// ("tomorrow") are read against the real current time; `now` is kept in the
  /// signature so callers pass the same clock they plan with.
  static func date(in text: String, now: Date) -> Date? {
    // "in two minutes": counted from now by rule, since NSDataDetector misses word numbers.
    if let minutes = RelativeTime.minutes(in: text) {
      return now.addingTimeInterval(Double(minutes) * 60)
    }
    guard !text.isEmpty,
      let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue)
    else { return nil }
    let range = NSRange(text.startIndex..<text.endIndex, in: text)
    return detector.firstMatch(in: text, options: [], range: range)?.date
  }
}
