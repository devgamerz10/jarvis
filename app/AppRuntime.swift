import Foundation
import JarvisCore

/// The one set of long-lived objects, shared by the screens, the Action Button
/// intent and the "Hey Meta" start, so every start method reaches the same conversation.
@MainActor
final class AppRuntime {
  static let shared = AppRuntime()

  let store = ItemStore()
  let notifier = Notifier()
  let listener = Listener()
  let speaker = Speaker()
  let metaStart = MetaStart()
  let conversation: Conversation

  private var syncTask: Task<Void, Never>?

  private init() {
    conversation = Conversation(store: store, notifier: notifier, listener: listener, speaker: speaker)
    notifier.store = store
    notifier.soundName = { [speaker] alert in speaker.alertFile(for: alert) }
    store.onChange = { [weak self] _ in self?.resync() }
    metaStart.onInvoked = { [weak self] in self?.conversation.start() }
  }

  /// Writes the spoken alert sounds, then replaces every pending notification.
  /// Called at launch, after every change, and when the app comes forward.
  func resync() {
    syncTask?.cancel()
    syncTask = Task { [store, notifier, speaker] in
      await notifier.refreshAllowed()
      let planned = AlertPlan.pending(for: store.items, now: Date(), calendar: .current, limit: 64)
      for alert in planned.alerts {
        if Task.isCancelled { return }
        _ = await speaker.prepareAlertFile(for: alert)
      }
      if Task.isCancelled { return }
      await notifier.sync(with: store.items)
    }
  }
}
