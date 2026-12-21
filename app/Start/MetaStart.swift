// "Hey Meta, start Jarvis": registers the app with Meta AI and listens for
// the voice launch. Follows Meta's own sample (BirdSpotter, toolkit 1.1):
// wait for registration, open the voice channel on a pair of glasses, answer
// every launch at once, and reopen the channel when it drops.

import Combine
import Foundation
import MWDATCore

@MainActor
final class MetaStart: ObservableObject {
  /// Called each time the wearer says "Hey Meta, start Jarvis".
  var onInvoked: (() -> Void)?

  @Published var state = "Not started"
  @Published var lastInvocation = "never"
  @Published var lastError = "none"

  private var stream: VoiceInvocationsStream?
  private var listeningOn: DeviceIdentifier?
  private var tokens: [any AnyListenerToken] = []
  private var linkTokens: [any AnyListenerToken] = []
  private var loop: Task<Void, Never>?
  private var roster: Task<Void, Never>?

  /// Starts watching registration and keeps the voice channel open. Safe to call twice.
  func begin() {
    guard loop == nil else { return }
    state = "Waiting for Bluetooth"
    loop = Task { [weak self] in
      await GlassesToolkit.shared.waitUntilReady()
      var delay: UInt64 = 500_000_000
      while !Task.isCancelled {
        guard let self else { return }
        await self.waitUntilRegistered()
        if Task.isCancelled { return }
        let opened = self.open()
        // A healthy channel stays up until an error closes it.
        while self.stream != nil, !Task.isCancelled {
          try? await Task.sleep(nanoseconds: 300_000_000)
        }
        delay = opened ? 500_000_000 : min(delay * 2, 30_000_000_000)
        try? await Task.sleep(nanoseconds: delay)
      }
    }
  }

  /// Opens Meta AI so the wearer can approve Jarvis.
  func register() {
    guard GlassesToolkit.shared.isReady else {
      lastError = GlassesToolkit.shared.configureError ?? "Turn on Bluetooth first"
      return
    }
    Task {
      do {
        try await Wearables.shared.startRegistration()
      } catch {
        self.lastError = "Registration: \(String(reflecting: error))"
      }
    }
  }

  /// Meta AI returns to the app, and opens it for a voice launch, through the app's URL scheme.
  func handle(url: URL) {
    guard
      let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
      parts.queryItems?.contains(where: { $0.name == "metaWearablesAction" }) == true
    else { return }
    Task {
      await GlassesToolkit.shared.waitUntilReady()
      do {
        _ = try await Wearables.shared.handleUrl(url)
      } catch {
        self.lastError = "Open by link: \(String(reflecting: error))"
      }
    }
  }

  private func waitUntilRegistered() async {
    if case .registered = Wearables.shared.registrationState {
      state = "Registered"
      return
    }
    state = "Not registered: \(String(describing: Wearables.shared.registrationState))"
    for await value in Wearables.shared.registrationStateStream() {
      if case .registered = value {
        state = "Registered"
        return
      }
      state = "Not registered: \(String(describing: value))"
    }
  }

  /// Opens the channel and follows the list of glasses. Returns false when it could not open.
  private func open() -> Bool {
    let newStream: VoiceInvocationsStream
    do {
      newStream = try VoiceInvocationsStream(wearables: Wearables.shared)
    } catch {
      lastError = "Voice channel would not open: \(String(reflecting: error))"
      return false
    }
    stream = newStream
    state = "Registered, waiting for glasses"

    tokens.append(
      newStream.invocationsPublisher.listen { [weak self] invocation in
        guard let launch = invocation as? LaunchApp else { return }
        Task { @MainActor in
          // Meta AI waits for this answer, so it goes first.
          let delivered = await launch.responseHandle.sendSuccess(actionOutput: nil)
          guard let self else { return }
          self.lastInvocation =
            Date().formatted(date: .omitted, time: .standard) + (delivered ? "" : " (answer not delivered)")
          self.onInvoked?()
        }
      })
    tokens.append(
      newStream.errorPublisher.listen { [weak self] error in
        let text = String(reflecting: error)
        Task { @MainActor in
          self?.lastError = "Voice channel: \(text)"
          self?.close()
        }
      })

    roster = Task { [weak self] in
      for await identifiers in Wearables.shared.devicesStream() {
        guard let self else { return }
        await self.watchLinks(of: identifiers)
        self.startListening(on: identifiers)
      }
    }
    return true
  }

  /// A pair is listed a moment before its link is up, so each link change asks again.
  private func watchLinks(of identifiers: [DeviceIdentifier]) async {
    for token in linkTokens { await token.cancel() }
    linkTokens.removeAll()
    for identifier in identifiers {
      guard let device = Wearables.shared.deviceForIdentifier(identifier) else { continue }
      linkTokens.append(
        device.addLinkStateListener { [weak self] _ in
          Task { @MainActor in self?.startListening(on: identifiers) }
        })
    }
  }

  private func startListening(on identifiers: [DeviceIdentifier]) {
    guard let stream, listeningOn == nil else { return }
    for identifier in identifiers {
      do {
        try stream.start(deviceIdentifier: identifier)
        listeningOn = identifier
        state = "Listening for \"Hey Meta, start Jarvis\""
        return
      } catch {
        lastError = "Voice channel would not start: \(String(reflecting: error))"
      }
    }
  }

  private func close() {
    roster?.cancel()
    roster = nil
    if listeningOn != nil { stream?.stop() }
    stream = nil
    listeningOn = nil
    let old = tokens + linkTokens
    tokens.removeAll()
    linkTokens.removeAll()
    Task { for token in old { await token.cancel() } }
    state = "Voice channel closed, reopening"
  }
}
