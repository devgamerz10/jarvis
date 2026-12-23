import Combine
import Foundation
import JarvisCore
import UIKit
import UserNotifications

@MainActor
final class Notifier: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
  static let categoryID = "jarvis.alert"
  static let doneActionID = "jarvis.done"
  static let snoozeActionID = "jarvis.snooze10"
  static let itemKey = "itemID"

  @Published private(set) var allowed: Bool = false
  @Published private(set) var dropped: Int = 0
  /// The items left without an alert by iOS's limit of 64, as of the last sync.
  private(set) var droppedIDs: Set<UUID> = []

  /// File name in Library/Sounds for the spoken alert; nil means the default sound.
  var soundName: ((PlannedAlert) -> String?)?
  weak var store: ItemStore?
  /// Place reminders: how many notifications they need, how to add them after a sync,
  /// and what "Done" on one of them does.
  var reserved: (() -> Int)?
  var afterSync: (() async -> Void)?
  /// Looks at what is pending before it is cleared, and hears that it is about to be.
  var beforeSync: (() async -> Void)?
  var onClear: (() -> Void)?
  var onPlaceDone: ((String) -> Void)?

  private var syncGeneration = 0

  override init() {
    super.init()
    let center = UNUserNotificationCenter.current()
    center.delegate = self
    let done = UNNotificationAction(
      identifier: Notifier.doneActionID, title: "Done", options: [])
    let snooze = UNNotificationAction(
      identifier: Notifier.snoozeActionID, title: "Snooze 10 min", options: [])
    let category = UNNotificationCategory(
      identifier: Notifier.categoryID, actions: [done, snooze], intentIdentifiers: [],
      options: [])
    let placeDone = UNNotificationAction(
      identifier: PlaceStore.doneActionID, title: "Done", options: [])
    let placeCategory = UNNotificationCategory(
      identifier: PlaceStore.categoryID, actions: [placeDone], intentIdentifiers: [], options: [])
    center.setNotificationCategories([category, placeCategory])
  }

  func requestPermission() async {
    _ = try? await UNUserNotificationCenter.current().requestAuthorization(
      options: [.alert, .sound])
    await refreshAllowed()
  }

  func refreshAllowed() async {
    let settings = await UNUserNotificationCenter.current().notificationSettings()
    switch settings.authorizationStatus {
    case .authorized, .provisional, .ephemeral:
      allowed = true
    default:
      allowed = false
    }
  }

  private var briefOn: Bool { (UserDefaults.standard.object(forKey: "morningBrief") as? Bool) ?? true }
  // iOS keeps 64 pending notifications; the morning briefs take the last few places.
  private var room: Int { (briefOn ? 64 - Self.briefDays : 64) - (reserved?() ?? 0) }

  /// Works out which items get no alert, without waiting for iOS to take the alerts.
  func countDropped(_ items: [Item]) {
    let plan = AlertPlan.plan(for: items, now: Date(), calendar: Calendar.current, limit: room)
    droppedIDs = plan.droppedItemIDs
    dropped = plan.droppedItemIDs.count
  }

  /// Replaces all pending requests with `AlertPlan.pending`.
  func sync(with items: [Item]) async {
    let center = UNUserNotificationCenter.current()
    syncGeneration += 1
    let generation = syncGeneration
    await beforeSync?()
    // A newer sync started while we looked; it does the whole job.
    if generation != syncGeneration { return }

    let calendar = Calendar.current
    let plan = AlertPlan.plan(
      for: items, now: Date(), calendar: calendar,
      limit: room)
    droppedIDs = plan.droppedItemIDs
    dropped = plan.droppedItemIDs.count

    onClear?()
    center.removeAllPendingNotificationRequests()
    for alert in plan.alerts {
      // A newer sync started while we were adding; let it finish the job.
      if generation != syncGeneration { return }
      let content = UNMutableNotificationContent()
      content.title = "Jarvis"
      content.body = alert.text
      content.categoryIdentifier = Notifier.categoryID
      content.userInfo = [Notifier.itemKey: alert.itemID.uuidString]
      if let name = soundName?(alert) {
        content.sound = UNNotificationSound(named: UNNotificationSoundName(rawValue: name))
      } else {
        content.sound = .default
      }
      let parts = calendar.dateComponents(
        [.year, .month, .day, .hour, .minute, .second], from: alert.fireAt)
      let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
      let request = UNNotificationRequest(
        identifier: alert.id, content: content, trigger: trigger)
      try? await center.add(request)
    }
    if briefOn, generation == syncGeneration {
      await addBriefs(for: items, calendar: calendar)
    }
    if generation == syncGeneration {
      await afterSync?()
    }
  }

  private static let briefDays = 4
  private static let briefHour = 8

  /// One notification at 08:00 on each of the next mornings that has something due.
  /// The words are fixed when it is scheduled, so they are rewritten on every change.
  private func addBriefs(for items: [Item], calendar: Calendar) async {
    let now = Date()
    let today = calendar.startOfDay(for: now)
    var added = 0
    for offset in 0...Self.briefDays where added < Self.briefDays {
      guard let day = calendar.date(byAdding: .day, value: offset, to: today),
        let morning = calendar.date(bySettingHour: Self.briefHour, minute: 0, second: 0, of: day),
        morning > now,
        let text = Phrases.lockScreenBrief(items, now: morning, calendar: calendar)
      else { continue }
      let content = UNMutableNotificationContent()
      content.title = "Today"
      content.body = text
      content.sound = .default
      let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: morning)
      let request = UNNotificationRequest(
        identifier: "brief-\(offset)", content: content,
        trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
      try? await UNUserNotificationCenter.current().add(request)
      added += 1
    }
  }

  // MARK: - UNUserNotificationCenterDelegate

  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification
  ) async -> UNNotificationPresentationOptions {
    return [.banner, .sound]
  }

  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse
  ) async {
    let action = response.actionIdentifier
    // "Call Rao" said from the Action Button: the tap is what lets iOS open the phone.
    if let text = response.notification.request.content.userInfo[Reach.linkKey] as? String,
      let link = URL(string: text)
    {
      await Task { @MainActor in
        // iOS refuses to open another app until this one has come forward.
        for _ in 0..<20 where UIApplication.shared.applicationState != .active {
          try? await Task.sleep(nanoseconds: 100_000_000)
        }
        _ = await UIApplication.shared.open(link)
      }.value
      return
    }
    if action == PlaceStore.doneActionID,
      let group = response.notification.request.content.userInfo[PlaceStore.groupKey] as? String
    {
      await Task { @MainActor in self.onPlaceDone?(group) }.value
      return
    }
    let idText = response.notification.request.content.userInfo[Notifier.itemKey] as? String
    guard let idText, let id = UUID(uuidString: idText) else { return }
    await Task { @MainActor in
      await self.handle(action: action, id: id)
    }.value
  }

  private func handle(action: String, id: UUID) async {
    guard let store else { return }
    switch action {
    case Notifier.doneActionID:
      store.markDone(id)
    case Notifier.snoozeActionID:
      store.snooze(id, minutes: 10)
    default:
      return
    }
    await sync(with: store.items)
  }
}
