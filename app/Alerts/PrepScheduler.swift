// Meeting prep on the Lock Screen: one notification shortly before each meeting
// that names a client, carrying the briefing built by `Prep`. Notifier's sync
// clears every pending request, so this runs after each sync to put them back.

import Foundation
import JarvisCore
import UserNotifications

@MainActor
enum PrepScheduler {
  /// How many of iOS's 64 pending notifications the briefings may take.
  static let most = 6
  /// Where the meeting's item id sits in `userInfo`. Not `Notifier.itemKey`:
  /// a briefing has no Done or Snooze.
  static let itemKey = "prepItemID"

  private static let prefix = "prep-"

  /// Makes the pending briefings exactly `preps` (the first `most` of them).
  static func schedule(_ preps: [MeetingPrep]) async {
    let center = UNUserNotificationCenter.current()
    let now = Date()
    let wanted = preps.filter { $0.fireAt > now }.prefix(most)
    let keep = Set(wanted.map { prefix + $0.itemID.uuidString })

    // Adding under the same identifier replaces a request, so only the others go.
    let stale = await center.pendingNotificationRequests()
      .map { $0.identifier }
      .filter { $0.hasPrefix(prefix) && !keep.contains($0) }
    center.removePendingNotificationRequests(withIdentifiers: stale)

    let calendar = Calendar.current
    for prep in wanted {
      let content = UNMutableNotificationContent()
      content.title = "Prep: " + prep.headline
      content.body = prep.body
      content.sound = .default
      content.interruptionLevel = .timeSensitive
      content.threadIdentifier = "prep"
      content.userInfo = [itemKey: prep.itemID.uuidString]
      let parts = calendar.dateComponents(
        [.year, .month, .day, .hour, .minute, .second], from: prep.fireAt)
      let request = UNNotificationRequest(
        identifier: prefix + prep.itemID.uuidString, content: content,
        trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
      try? await center.add(request)
    }
  }
}
