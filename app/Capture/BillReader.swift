// Bills: the total and the shop come from the rules in JarvisCore (BillRules),
// the date from NSDataDetector. No model is involved in a bill.

import Foundation
import JarvisCore

struct BillDraft {
  var totalPaise: Int?
  var merchant: String
  var date: Date
}

enum BillReader {
  static func read(lines: [String], now: Date) -> BillDraft {
    BillDraft(
      totalPaise: BillRules.total(in: lines),
      merchant: BillRules.merchant(in: lines) ?? "",
      date: date(in: lines, now: now) ?? now)
  }

  /// The first date on the bill that is not in the future. A bill cannot be
  /// dated later than today, so a date read the wrong way round is skipped.
  private static func date(in lines: [String], now: Date) -> Date? {
    guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) else {
      return nil
    }
    let latest = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now)) ?? now
    for line in lines {
      let range = NSRange(line.startIndex..., in: line)
      for match in detector.matches(in: line, options: [], range: range) {
        if let date = match.date, date < latest {
          return date
        }
      }
    }
    return nil
  }
}
