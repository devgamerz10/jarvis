import AVFoundation

/// Records speech from the glasses' microphone and streams it to the laptop,
/// which turns it into text and types it.
///
/// The microphone arrives over Bluetooth hands-free (HFP). Opening that link
/// takes about a second, so the microphone stays open between recordings and
/// only `close()` lets it go. While it is open and nothing is being recorded,
/// the audio is measured for the level meter and then thrown away.
@MainActor
final class VoiceCapture: ObservableObject {
  /// A recording stops by itself after this long.
  static let maxSeconds = 60.0

  @Published var isOpen = false
  @Published var isOpening = false
  @Published var isRecording = false
  /// Name of the active input, e.g. the glasses or "iPhone Microphone".
  @Published var inputName = "-"
  @Published var isBluetoothInput = false
  /// Level of the last piece of audio in dBFS (0 is full scale).
  @Published var levelDb = -160.0
  /// Length of the current recording.
  @Published var seconds = 0.0
  @Published var lastError: String?

  private let engine = AVAudioEngine()
  private var pump: Task<Void, Never>?
  private var isFinishing = false
  /// True once the open microphone has delivered any audio.
  private var gotAudio = false
  private weak var bridge: Bridge?

  // MARK: Recording

  /// Starts a recording in `lang` ("gu", "hi" or "en").
  func start(lang: String, bridge: Bridge) {
    guard !isRecording, !isOpening else { return }
    lastError = nil
    self.bridge = bridge
    isOpening = true
    Task {
      defer { isOpening = false }
      guard await AVAudioApplication.requestRecordPermission() else {
        lastError = "Microphone permission was denied. Allow it in Settings > Jarvis."
        return
      }
      do {
        // Reopen if the audio route changed under us, e.g. the glasses reconnected.
        if !isOpen || !engine.isRunning { try open() }
        seconds = 0
        bridge.sendAudioStart(lang: lang)
        isRecording = true
      } catch {
        lastError = "Mic: \(error.localizedDescription)"
        close()
      }
    }
  }

  /// Ends the recording and asks the laptop to type it. `enter` presses Enter after.
  func stop(enter: Bool) {
    guard isRecording, !isFinishing else { return }
    isFinishing = true
    Task {
      // The last word is still on its way from the glasses; give it a moment.
      try? await Task.sleep(for: .milliseconds(250))
      isFinishing = false
      guard isRecording else { return }
      isRecording = false
      bridge?.sendAudioEnd(enter: enter)
    }
  }

  /// Lets go of the microphone, so the glasses go back to normal audio.
  func close() {
    // Touch the engine only if it was opened: asking for its input before the
    // audio session is set up fixes it to the wrong microphone format.
    if isOpen {
      engine.inputNode.removeTap(onBus: 0)
      engine.stop()
    }
    pump?.cancel()
    pump = nil
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    isOpen = false
    isRecording = false
    isFinishing = false
    levelDb = -160
  }

  // MARK: Microphone

  private func open() throws {
    close()
    let audio = AVAudioSession.sharedInstance()
    // .allowBluetoothHFP is the hands-free profile, the only one that carries a mic.
    try audio.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothHFP])
    try audio.setActive(true)
    if let bluetooth = audio.availableInputs?.first(where: { $0.portType == .bluetoothHFP }) {
      try audio.setPreferredInput(bluetooth)
    }
    let input = audio.currentRoute.inputs.first
    inputName = input?.portName ?? "none"
    isBluetoothInput = input?.portType == .bluetoothHFP

    let node = engine.inputNode
    let format = node.inputFormat(forBus: 0)
    guard
      format.sampleRate > 0, format.channelCount > 0,
      // What the laptop expects: 16 kHz, one channel, signed 16-bit.
      let target = AVAudioFormat(
        commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true)
    else {
      throw NSError(
        domain: "Jarvis", code: 1,
        userInfo: [NSLocalizedDescriptionKey: "No audio input is available"])
    }

    // The tap runs on the audio thread. It only converts and hands the audio
    // over; this stream carries it to the main thread in the order recorded.
    let (stream, feed) = AsyncStream<Data>.makeStream(bufferingPolicy: .bufferingNewest(200))
    // Touched only on the audio thread. Built from the first buffer, so it
    // always matches the format the microphone really delivers.
    var converter: AVAudioConverter?
    node.removeTap(onBus: 0)
    node.installTap(
      onBus: 0, bufferSize: AVAudioFrameCount(format.sampleRate / 10), format: nil
    ) { buffer, _ in
      if converter == nil || converter?.inputFormat != buffer.format {
        converter = AVAudioConverter(from: buffer.format, to: target)
      }
      guard let converter else { return }
      if let pcm = Self.convert(buffer, with: converter, to: target) { feed.yield(pcm) }
    }
    pump = Task { [weak self] in
      for await pcm in stream { self?.received(pcm) }
    }
    engine.prepare()
    try engine.start()
    isOpen = true
    gotAudio = false
    Task { [weak self] in
      try? await Task.sleep(for: .seconds(2))
      guard let self, self.isOpen, !self.gotAudio else { return }
      self.lastError = "The microphone is open but no audio is arriving."
    }
  }

  private func received(_ pcm: Data) {
    gotAudio = true
    levelDb = Self.levelDb(of: pcm)
    guard isRecording else { return }
    bridge?.sendAudioChunk(pcm)
    seconds += Double(pcm.count) / 32000
    if seconds >= Self.maxSeconds { stop(enter: false) }
  }

  /// One microphone buffer -> 16 kHz mono 16-bit samples.
  private nonisolated static func convert(
    _ buffer: AVAudioPCMBuffer, with converter: AVAudioConverter, to target: AVAudioFormat
  ) -> Data? {
    let ratio = target.sampleRate / buffer.format.sampleRate
    let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
    guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else {
      return nil
    }
    var given = false
    var failure: NSError?
    converter.convert(to: output, error: &failure) { _, status in
      if given {
        status.pointee = .noDataNow
        return nil
      }
      given = true
      status.pointee = .haveData
      return buffer
    }
    guard failure == nil, output.frameLength > 0, let samples = output.int16ChannelData?[0] else {
      return nil
    }
    return Data(bytes: samples, count: Int(output.frameLength) * 2)
  }

  /// Root-mean-square level of 16-bit samples, in dBFS.
  private nonisolated static func levelDb(of pcm: Data) -> Double {
    let count = pcm.count / 2
    guard count > 0 else { return -160 }
    var sum = 0.0
    pcm.withUnsafeBytes { raw in
      for sample in raw.bindMemory(to: Int16.self) {
        let s = Double(sample) / 32768
        sum += s * s
      }
    }
    let rms = (sum / Double(count)).squareRoot()
    return rms > 0 ? max(-160, 20 * log10(rms)) : -160
  }
}
