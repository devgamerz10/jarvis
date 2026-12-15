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
      // Part A probe build: the probe screen is the whole app for now.
      ProbeScreen(configureError: configureError)
        .onOpenURL { _ in }
    }
  }
}
