import MWDATCore
import SwiftUI

@main
struct JarvisApp: App {
  @StateObject private var glasses = GlassesSession()
  @StateObject private var mic = MicMonitor()
  /// Set when the SDK cannot read its settings from Info.plist.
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
      SensorsScreen(glasses: glasses, mic: mic)
        .onAppear {
          if let configureError {
            glasses.lastError = configureError
          } else {
            glasses.begin()
          }
        }
        .onOpenURL { glasses.handle(url: $0) }
    }
  }
}
