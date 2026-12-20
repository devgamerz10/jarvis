// Gujarati needs two models on the phone (hearing, about 137 MB, and telling the
// language, about 100 MB). Jarvis fetches them by itself the first time it is
// opened; after that everything runs on the phone and there is nothing to switch on.

import Combine
import Foundation

@MainActor
final class GujaratiPack: ObservableObject {
  static let shared = GujaratiPack()

  enum State: Equatable {
    case waiting, fetching, ready, failed
  }

  @Published private(set) var state: State = .waiting

  /// True once the models are on the phone.
  static var isUsable: Bool { IndicHearing.shared.filesPresent }

  private init() {
    if Self.isUsable { state = .ready }
  }

  var detail: String {
    switch state {
    case .waiting: return "Gujarati models not downloaded yet"
    case .fetching: return "Getting the Gujarati models, about 240 MB\u{2026}"
    case .ready: return "Ready. Speak Gujarati or English"
    case .failed: return "The models did not download. Jarvis tries again when opened"
    }
  }

  /// Fetches the models if they are missing. Safe to call every time Jarvis opens.
  func prepare() {
    if Self.isUsable {
      state = .ready
      IndicHearing.shared.warm()
      return
    }
    guard state != .fetching else { return }
    state = .fetching
    Task {
      do {
        try await IndicHearing.shared.fetchFiles()
        state = .ready
        IndicHearing.shared.warm()
      } catch {
        state = .failed
      }
    }
  }
}
