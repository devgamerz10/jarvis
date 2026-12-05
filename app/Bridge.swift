import Foundation
import JarvisCore

/// The phone's link to the Windows helper: pairing, a WebSocket that reconnects
/// by itself, and sending text, keys and commands.
@MainActor
final class Bridge: ObservableObject {
  @Published var host: String
  @Published var port: Int
  @Published var isPaired: Bool
  @Published var isConnected = false
  @Published var status = "not connected"
  /// Round-trip time of the last ping, in milliseconds.
  @Published var latencyMs: Double?
  /// What the helper said about the last thing sent, e.g. "typed" or "paused".
  @Published var lastResult = "-"
  /// Languages the laptop can turn from speech into text ("gu", "hi", "en").
  @Published var speechLangs: [String] = []
  /// What the laptop heard, newest first.
  @Published var transcripts: [Transcript] = []
  /// True from the end of a recording until the laptop answers.
  @Published var isTranscribing = false

  struct Transcript: Identifiable {
    let id = UUID()
    let text: String
    let detail: String
  }

  private let defaults = UserDefaults.standard
  private var token: String?
  private var socket: URLSessionWebSocketTask?
  private var loop: Task<Void, Never>?
  private var pinger: Task<Void, Never>?
  private var nextId = 1
  private var nextChunk = 0
  /// The last queued send. Each send waits for the one before it, so audio
  /// chunks reach the laptop in the order they were recorded.
  private var lastSend: Task<Void, Never>?
  /// True while the user wants the link up, so a drop triggers a reconnect.
  private var wanted = false

  init() {
    host = defaults.string(forKey: "bridge.host") ?? ""
    let savedPort = defaults.integer(forKey: "bridge.port")
    port = savedPort == 0 ? 8765 : savedPort
    token = defaults.string(forKey: "bridge.token")
    isPaired = token != nil
  }

  // MARK: Pairing and connecting

  /// First-time setup: trades the 6-digit code shown on the laptop for a token.
  func pair(code: String) {
    saveAddress()
    wanted = true
    open(firstMessage: BridgeProtocol.pair(code: code.filter(\.isNumber)))
  }

  func connect() {
    guard let token else {
      status = "pair with the laptop first"
      return
    }
    saveAddress()
    wanted = true
    open(firstMessage: BridgeProtocol.hello(token: token))
  }

  func disconnect() {
    wanted = false
    close(status: "not connected")
  }

  func forget() {
    disconnect()
    token = nil
    isPaired = false
    defaults.removeObject(forKey: "bridge.token")
  }

  private func saveAddress() {
    host = host.trimmingCharacters(in: .whitespaces)
    defaults.set(host, forKey: "bridge.host")
    defaults.set(port, forKey: "bridge.port")
  }

  private func open(firstMessage: String) {
    close(status: "connecting")
    guard !host.isEmpty, let url = URL(string: "ws://\(host):\(port)") else {
      wanted = false
      status = "enter the laptop address"
      return
    }
    let socket = URLSession.shared.webSocketTask(with: url)
    self.socket = socket
    socket.resume()
    loop = Task { [weak self] in
      do {
        try await socket.send(.string(firstMessage))
        while !Task.isCancelled {
          guard case .string(let raw) = try await socket.receive() else { continue }
          self?.received(raw)
        }
      } catch {
        guard !Task.isCancelled else { return }
        self?.dropped(error.localizedDescription)
      }
    }
  }

  private func close(status: String) {
    loop?.cancel()
    pinger?.cancel()
    socket?.cancel(with: .goingAway, reason: nil)
    socket = nil
    // A send still waiting on the old socket must not hold up the new one.
    lastSend = nil
    isConnected = false
    isTranscribing = false
    latencyMs = nil
    self.status = status
  }

  private func dropped(_ reason: String) {
    let retry = wanted && isPaired
    close(status: retry ? "reconnecting (\(reason))" : "disconnected: \(reason)")
    guard retry else { return }
    loop = Task { [weak self] in
      try? await Task.sleep(for: .seconds(3))
      guard !Task.isCancelled else { return }
      self?.connect()
    }
  }

  // MARK: Replies

  private func received(_ raw: String) {
    guard let reply = BridgeReply.parse(raw) else { return }
    switch reply.type {
    case "paired":
      guard let newToken = reply.token else { return }
      token = newToken
      isPaired = true
      defaults.set(newToken, forKey: "bridge.token")
      speechLangs = reply.stt ?? []
      becameConnected()
    case "pong":
      if let sent = reply.t {
        latencyMs = Date().timeIntervalSince1970 * 1000 - sent
      }
    case "transcript":
      isTranscribing = false
      let heard = reply.text ?? ""
      let took = reply.seconds.map { String(format: "%.1f s", $0) } ?? ""
      let outcome = reply.status ?? "?"
      lastResult = outcome
      transcripts.insert(
        Transcript(
          text: heard.isEmpty ? "(nothing heard)" : heard,
          detail: [outcome, took].filter { !$0.isEmpty }.joined(separator: " · ")),
        at: 0)
      if transcripts.count > 30 { transcripts.removeLast() }
    case "ack":
      switch reply.status {
      case "ok" where !isConnected:
        speechLangs = reply.stt ?? []
        becameConnected()
      case "bad_token":
        // The laptop no longer knows this phone. Pair again.
        forget()
        status = "laptop refused the saved pairing, pair again"
      case "bad_code":
        wanted = false
        close(status: "wrong or expired code")
      case let result?:
        lastResult = result
      case nil:
        break
      }
    default:
      break
    }
  }

  private func becameConnected() {
    isConnected = true
    status = "connected"
    pinger?.cancel()
    pinger = Task { [weak self] in
      while !Task.isCancelled {
        self?.send(BridgeProtocol.ping(t: Date().timeIntervalSince1970 * 1000))
        try? await Task.sleep(for: .seconds(2))
      }
    }
  }

  // MARK: Sending

  func sendText(_ text: String, lang: String? = nil, enter: Bool = false) {
    send(BridgeProtocol.text(id: takeId(), text, lang: lang, enter: enter))
  }

  func sendKey(_ key: String) {
    send(BridgeProtocol.key(id: takeId(), key))
  }

  func sendCommand(_ name: String, confidence: Double? = nil) {
    send(BridgeProtocol.command(id: takeId(), name: name, confidence: confidence))
  }

  // Voice: start, chunks of 16 kHz mono 16-bit audio, then end.

  func sendAudioStart(lang: String) {
    nextChunk = 0
    send(BridgeProtocol.audioStart(lang: lang))
  }

  func sendAudioChunk(_ pcm: Data) {
    send(BridgeProtocol.audioChunk(seq: nextChunk, pcm))
    nextChunk += 1
  }

  func sendAudioEnd(enter: Bool) {
    guard isConnected else { return }
    isTranscribing = true
    send(BridgeProtocol.audioEnd(id: takeId(), enter: enter))
  }

  /// Copies one silent-mode example to the laptop, for study there.
  func sendRecording(_ recording: Recording) {
    guard let data = try? JSONEncoder().encode(recording) else { return }
    let body = String(decoding: data, as: UTF8.self)
    send("{\"type\":\"recording\",\"id\":\(takeId()),\"recording\":\(body)}")
  }

  private func takeId() -> Int {
    defer { nextId += 1 }
    return nextId
  }

  private func send(_ message: String) {
    guard isConnected, let socket else {
      lastResult = "not sent, laptop not connected"
      return
    }
    let previous = lastSend
    lastSend = Task { [weak self] in
      await previous?.value
      do {
        try await socket.send(.string(message))
      } catch {
        // Only the socket still in use may report a drop.
        if self?.socket === socket { self?.dropped(error.localizedDescription) }
      }
    }
  }
}
