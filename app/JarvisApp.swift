import MWDATCore
import SwiftUI

@main
struct JarvisApp: App {
  @StateObject private var glasses = GlassesSession()
  @StateObject private var mic = MicMonitor()
  @StateObject private var bridge = Bridge()
  @StateObject private var voice = VoiceCapture()
  @StateObject private var silent = SilentStore()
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
        SilentScreen(store: silent, glasses: glasses, bridge: bridge)
          .tabItem { Label("Silent", systemImage: "mouth") }
        LaptopScreen(bridge: bridge)
          .tabItem { Label("Laptop", systemImage: "laptopcomputer") }
      }
      .onAppear {
        if let configureError {
          glasses.lastError = configureError
        } else {
          glasses.begin()
          glasses.onReading = { [weak silent] in silent?.add($0) }
        }
      }
      .onOpenURL { glasses.handle(url: $0) }
    }
  }
}
