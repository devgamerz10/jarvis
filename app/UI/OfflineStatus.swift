// Whether the phone has internet, for the "Works offline" line on Status.

import Combine
import Foundation
import Network

@MainActor
final class OfflineStatus: ObservableObject {
  @Published private(set) var isOffline = false
  private let monitor = NWPathMonitor()

  init() {
    monitor.pathUpdateHandler = { [weak self] path in
      let offline = path.status != .satisfied
      Task { @MainActor in self?.isOffline = offline }
    }
    monitor.start(queue: DispatchQueue(label: "jarvis.offline-status"))
  }

  deinit { monitor.cancel() }

  /// `gujaratiReady` is false until its one download is done.
  func detail(gujaratiReady: Bool) -> String {
    let missing = gujaratiReady ? "" : " Gujarati still needs its one download."
    if isOffline { return "No internet now. Listening, reminders and recaps still work." + missing }
    return "Listening, reminders and recaps need no internet." + missing
  }
}
