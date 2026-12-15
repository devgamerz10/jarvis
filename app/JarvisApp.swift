import MWDATCore
import SwiftUI

@main
struct JarvisApp: App {
  /// Set when the Meta toolkit cannot read its settings from Info.plist.
  private let configureError: String?

  init() {
    do {
      try Wearables.configure()
      configureError = nil
    } catch {
      configureError = "SDK configure failed: \(error)"
    }
  }

  var body: some Scene {
    WindowGroup {
      Text(configureError ?? "Jarvis")
        .onOpenURL { _ in }
    }
  }
}
