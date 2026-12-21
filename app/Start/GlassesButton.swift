// The glasses' capture button starts Jarvis. While this is switched on Jarvis
// holds a session with the glasses and attaches Meta's Inputs capability, which
// sends the capture button to Jarvis instead of the camera (seen on the phone:
// no photos were taken while it was attached). Switched off, the session is
// closed and the button takes photos again. Tap and swipe on the arm are not
// sent to apps, so only the button is used.
// Follows Meta's BirdSpotter sample (toolkit 1.1): reattach when the capability
// goes inactive, and start a new session when the old one stops.

import Combine
import Foundation
import MWDATCore
import MWDATInputs

@MainActor
final class GlassesButton: ObservableObject {
  /// Called on each short press of the capture button.
  var onPress: (() -> Void)?

  @Published private(set) var isOn: Bool
  @Published private(set) var state = "Off"
  @Published private(set) var lastPress = "never"
  @Published private(set) var lastError = "none"

  private static let key = "glassesButton"
  private var session: DeviceSession?
  private var loop: Task<Void, Never>?
  private var drain: Task<Void, Never>?
  private var errors: Task<Void, Never>?
  private var tokens: [any AnyListenerToken] = []
  private var wasActive = false

  init() {
    isOn = UserDefaults.standard.bool(forKey: Self.key)
  }

  func setOn(_ on: Bool) {
    isOn = on
    UserDefaults.standard.set(on, forKey: Self.key)
    if on { begin() } else { end() }
  }

  /// Starts holding the button if the switch is on. Safe to call twice.
  func begin() {
    guard isOn, loop == nil else { return }
    state = "Waiting for Bluetooth"
    loop = Task { [weak self] in
      await GlassesToolkit.shared.waitUntilReady()
      var delay: UInt64 = 2_000_000_000
      while !Task.isCancelled {
        guard let self else { return }
        let reached = await self.runOnce()
        if Task.isCancelled { return }
        delay = reached ? 2_000_000_000 : min(delay * 2, 30_000_000_000)
        self.state = "Waiting for the glasses"
        try? await Task.sleep(nanoseconds: delay)
      }
    }
  }

  private func end() {
    loop?.cancel()
    loop = nil
    teardown()
    state = "Off, the button takes photos"
  }

  /// One session from start to stop. Returns whether the button became active.
  private func runOnce() async -> Bool {
    state = "Looking for the glasses"
    var identifier: DeviceIdentifier?
    for await identifiers in Wearables.shared.devicesStream() {
      if let first = identifiers.first { identifier = first; break }
      if Task.isCancelled { return false }
    }
    guard let identifier else { return false }
    do {
      let session = try Wearables.shared.createSession(
        deviceSelector: SpecificDeviceSelector(device: identifier))
      self.session = session
      try session.start()
      errors = Task { [weak self] in
        for await error in session.errorStream() {
          self?.lastError = String(reflecting: error)
        }
      }
      for await sessionState in session.stateStream() {
        if Task.isCancelled { break }
        if case .started = sessionState { attach(to: session) }
        if case .stopped = sessionState { break }
      }
    } catch {
      lastError = String(reflecting: error)
    }
    let reached = wasActive
    teardown()
    return reached
  }

  private func attach(to session: DeviceSession) {
    guard drain == nil else { return }
    do {
      guard let inputs = try session.addInputs(configuration: InputsConfiguration(consumeBack: false)) else {
        lastError = "The glasses offered no buttons"
        return
      }
      let events = inputs.events
      drain = Task { [weak self] in
        for await event in events {
          if case .capture(let press, _, _) = event, case .shortPress = press {
            self?.pressed()
          }
        }
      }
      tokens.append(
        inputs.statePublisher.listen { [weak self] inputState in
          let text = String(describing: inputState)
          Task { @MainActor in self?.inputsChanged(text) }
        })
      tokens.append(
        inputs.errorPublisher.listen { [weak self] error in
          let text = String(reflecting: error)
          Task { @MainActor in self?.lastError = text }
        })
    } catch {
      lastError = String(reflecting: error)
    }
  }

  private func inputsChanged(_ text: String) {
    if text.contains("inactive") {
      // Born inactive; only a button that was listening and went quiet needs a new session.
      if wasActive { session?.stop() }
    } else if text.contains("active") {
      wasActive = true
      state = "On, press the button to talk"
    }
  }

  private func pressed() {
    lastPress = Date().formatted(date: .omitted, time: .standard)
    onPress?()
  }

  private func teardown() {
    drain?.cancel()
    errors?.cancel()
    drain = nil
    errors = nil
    if let session { try? session.removeInputs() }
    session?.stop()
    session = nil
    wasActive = false
    let old = tokens
    tokens.removeAll()
    Task { for token in old { await token.cancel() } }
  }
}
