import MWDATCore
import SwiftUI

@main
struct JarvisApp: App {
  /// Set when the Meta toolkit cannot read its settings from Info.plist.
  private let configureError: String?
  /// Made in `init`, before any window exists: when iOS launches Jarvis in the
  /// background for a notification's Done or Snooze, the notification delegate must
  /// already be set (it is set when the runtime makes its Notifier).
  private let runtime: AppRuntime
  @Environment(\.scenePhase) private var scenePhase

  init() {
    do {
      try Wearables.configure()
      configureError = nil
    } catch {
      configureError = "SDK configure failed: \(error)"
    }
    runtime = MainActor.assumeIsolated { AppRuntime.shared }
    // The widgets get a fresh copy of the day whenever items or money change.
    MainActor.assumeIsolated { WidgetFeed.shared.start() }
  }

  var body: some Scene {
    WindowGroup {
      let runtime = self.runtime
      RootView(
        store: runtime.store, notifier: runtime.notifier, listener: runtime.listener,
        speaker: runtime.speaker, conversation: runtime.conversation, metaStart: runtime.metaStart
      )
      .preferredColorScheme(.dark)
      .onOpenURL { url in
        // "Scan card" on the island opens the camera; anything else is Meta's callback.
        if url.host == "scan-card" {
          runtime.conversation.cancel()
          // A camera already open for something else is left alone.
          if runtime.capture.mode == nil { runtime.capture.mode = .card }
        } else if url.host == "talk" {
          // The Speak widget, when iOS opens the app instead of running its button.
          runtime.conversation.start(cue: .ding)
        } else if url.host == "scan-bill" {
          // The Money widget: the camera for a bill (RootView shows Money behind it).
          runtime.conversation.cancel()
          if runtime.capture.mode == nil { runtime.capture.wantsBill = true }
        } else if url.host == "today" || url.host == "money" {
          // A widget's own page: RootView changes the tab.
        } else {
          runtime.metaStart.handle(url: url)
        }
      }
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
