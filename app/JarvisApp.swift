import MWDATCore
import SwiftUI

@main
struct JarvisApp: App {
  @StateObject private var glasses = GlassesSession()
  @StateObject private var mic = MicMonitor()
  @StateObject private var bridge = Bridge()
  @StateObject private var voice = VoiceCapture()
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
      TabView {
        SensorsScreen(glasses: glasses, mic: mic)
          .tabItem { Label("Glasses", systemImage: "eyeglasses") }
        VoiceScreen(voice: voice, bridge: bridge, mic: mic)
          .tabItem { Label("Voice", systemImage: "mic.fill") }
        LaptopScreen(bridge: bridge)
          .tabItem { Label("Laptop", systemImage: "laptopcomputer") }
      }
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
