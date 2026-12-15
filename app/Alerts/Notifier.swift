import Combine
import Foundation
import JarvisCore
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
    center.setNotificationCategories([category])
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

  /// Replaces all pending requests with `AlertPlan.pending`.
  func sync(with items: [Item]) async {
    let center = UNUserNotificationCenter.current()
    syncGeneration += 1
    let generation = syncGeneration

    let calendar = Calendar.current
    let plan = AlertPlan.plan(for: items, now: Date(), calendar: calendar)
    droppedIDs = plan.droppedItemIDs
    dropped = plan.droppedItemIDs.count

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
