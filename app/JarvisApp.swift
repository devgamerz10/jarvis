import MWDATCore
import SwiftUI

@main
struct JarvisApp: App {
  /// Set when the Meta toolkit cannot read its settings from Info.plist.
  private let configureError: String?
  @Environment(\.scenePhase) private var scenePhase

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
      let runtime = AppRuntime.shared
      RootView(
        store: runtime.store, notifier: runtime.notifier, listener: runtime.listener,
        speaker: runtime.speaker, conversation: runtime.conversation, metaStart: runtime.metaStart
      )
      .preferredColorScheme(.dark)
      .onOpenURL { url in runtime.metaStart.handle(url: url) }
      .task {
        if configureError == nil { runtime.metaStart.begin() }
        await runtime.notifier.requestPermission()
        runtime.resync()
      }
      .onChange(of: scenePhase) { _, phase in
        if phase == .active { runtime.resync() }
      }
    }
  }
}
