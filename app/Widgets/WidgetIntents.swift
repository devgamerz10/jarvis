// The tick box on the "To do" widget. iOS runs this in the app, like the island's
// buttons; the widget extension has a stand-in under the same name
// (live/TodoWidget.swift).

import AppIntents
import Foundation

struct TickTaskIntent: LiveActivityIntent {
  static let title: LocalizedStringResource = "Tick a task"
  static let isDiscoverable = false
  static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

  /// The item's id as text.
  @Parameter(title: "Task")
  var taskID: String

  /// The due time the widget showed, in seconds; 0 for none.
  @Parameter(title: "Due")
  var due: Double

  init() {}

  init(taskID: String, due: Double) {
    self.taskID = taskID
    self.due = due
  }

  func perform() async throws -> some IntentResult {
    let text = taskID, shown = due
    await MainActor.run {
      guard let id = UUID(uuidString: text) else { return }
      let store = AppRuntime.shared.store
      // The widget shows a repeating task at its current occurrence, so the store must too.
      store.rollForward(now: Date())
      // A second tap before the widget redraws: the task is already done, or it repeats
      // and has moved on, and the next one must not be ticked too.
      if let item = store.items.first(where: { $0.id == id }), item.doneAt == nil,
        abs((item.due?.timeIntervalSince1970 ?? 0) - shown) < 1 {
        // The same call as the tick box on Today.
        store.markDone(id)
      }
      WidgetFeed.shared.pushTick()
    }
    return .result()
  }
}
