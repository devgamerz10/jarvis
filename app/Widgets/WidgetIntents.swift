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

  init() {}

  init(taskID: String) {
    self.taskID = taskID
  }

  func perform() async throws -> some IntentResult {
    let text = taskID
    await MainActor.run {
      guard let id = UUID(uuidString: text) else { return }
      // The same call as the tick box on Today.
      AppRuntime.shared.store.markDone(id)
      WidgetFeed.shared.pushNow()
    }
    return .result()
  }
}
