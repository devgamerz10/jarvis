// Probe: can Jarvis hear a touch or button press on the glasses while the app
// is in Meta's Developer Mode? Opens a device session, attaches Meta's
// experimental Inputs capability, and logs every event and error it reports.
// Follows Meta's BirdSpotter sample (toolkit 1.1).

import Combine
import Foundation
import MWDATCore
import MWDATInputs

@MainActor
final class InputsProbe: ObservableObject {
  @Published var log = "Not run"
  @Published var running = false

  private var session: DeviceSession?
  private var work: Task<Void, Never>?
  private var drain: Task<Void, Never>?
  private var errors: Task<Void, Never>?
  private var tokens: [any AnyListenerToken] = []
  private var lines: [String] = []

  func start() {
    guard !running else { return }
    running = true
    lines = []
    add("Looking for glasses...")
    work = Task { [weak self] in await self?.run() }
  }

  func stop() {
    work?.cancel()
    drain?.cancel()
    errors?.cancel()
    work = nil
    drain = nil
    errors = nil
    if let session = session { try? session.removeInputs() }
    session?.stop()
    session = nil
    let old = tokens
    tokens.removeAll()
    Task { for token in old { await token.cancel() } }
    running = false
    add("Stopped.")
  }

  private func run() async {
    await GlassesToolkit.shared.waitUntilReady()
    if Task.isCancelled { return }
    var identifier: DeviceIdentifier?
    for await identifiers in Wearables.shared.devicesStream() {
      if let first = identifiers.first {
        identifier = first
        break
      }
      if Task.isCancelled { return }
    }
    guard let identifier = identifier else {
      add("No glasses found.")
      return
    }
    do {
      let session = try Wearables.shared.createSession(
        deviceSelector: SpecificDeviceSelector(device: identifier))
      self.session = session
      add("Session created, starting...")
      try session.start()
      errors = Task { [weak self] in
        for await error in session.errorStream() {
          self?.add("Session error: \(String(reflecting: error))")
        }
      }
      for await state in session.stateStream() {
        if Task.isCancelled { return }
        add("Session: \(String(describing: state))")
        if case .started = state { attach(to: session) }
        if case .stopped = state { return }
      }
    } catch {
      add("Could not start: \(String(reflecting: error))")
    }
  }

  private func attach(to session: DeviceSession) {
    guard drain == nil else { return }
    do {
      // consumeBack false: the glasses keep handling their own Back gesture.
      guard let inputs = try session.addInputs(configuration: InputsConfiguration(consumeBack: false)) else {
        add("Inputs: nothing offered by this pair (nil).")
        return
      }
      add("Inputs attached. Now tap, swipe and press on the glasses.")
      let events = inputs.events
      drain = Task { [weak self] in
        for await event in events {
          self?.add("EVENT: \(String(describing: event))")
        }
        self?.add("Inputs: the event stream ended.")
      }
      tokens.append(
        inputs.statePublisher.listen { [weak self] state in
          let text = String(describing: state)
          Task { @MainActor in self?.add("Inputs state: \(text)") }
        })
      tokens.append(
        inputs.errorPublisher.listen { [weak self] error in
          let text = String(reflecting: error)
          Task { @MainActor in self?.add("Inputs error: \(text)") }
        })
    } catch {
      add("Inputs would not attach: \(String(reflecting: error))")
    }
  }

  private func add(_ line: String) {
    let time = Date().formatted(date: .omitted, time: .standard)
    lines.append("\(time)  \(line)")
    if lines.count > 60 { lines.removeFirst(lines.count - 60) }
    log = lines.joined(separator: "\n")
  }
}
