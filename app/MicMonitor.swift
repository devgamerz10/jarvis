import AVFoundation

/// Opens the microphone over Bluetooth hands-free (HFP), which is how the
/// glasses' mic reaches the phone, and reports where the audio comes from,
/// its sample rate, and its level.
///
/// Phase 0 only checks that audio arrives. Nothing is recorded or sent.
@MainActor
final class MicMonitor: ObservableObject {
  @Published var isRunning = false
  /// Name of the active input, e.g. the glasses or "iPhone Microphone".
  @Published var inputName = "-"
  /// True when the input is a Bluetooth hands-free device.
  @Published var isBluetoothInput = false
  /// Sample rate the system says the input delivers.
  @Published var formatHz = 0.0
  /// Sample rate measured from the frames that really arrived.
  @Published var measuredHz = 0.0
  /// Level of the last buffer in dBFS (0 is full scale, -160 is silence).
  @Published var levelDb = -160.0
  @Published var lastError: String?

  private let engine = AVAudioEngine()

  func start() {
    lastError = nil
    Task {
      guard await AVAudioApplication.requestRecordPermission() else {
        lastError = "Microphone permission was denied. Allow it in Settings > Jarvis."
        return
      }
      do {
        try openMic()
      } catch {
        lastError = "Mic: \(error.localizedDescription)"
        stop()
      }
    }
  }

  func stop() {
    engine.inputNode.removeTap(onBus: 0)
    engine.stop()
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    isRunning = false
    measuredHz = 0
    levelDb = -160
  }

  private func openMic() throws {
    let audio = AVAudioSession.sharedInstance()
    // .allowBluetoothHFP is the hands-free profile, the only one that carries a mic.
    try audio.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothHFP])
    try audio.setActive(true)

    // Prefer a Bluetooth hands-free input when one is connected.
    if let bluetooth = audio.availableInputs?.first(where: { $0.portType == .bluetoothHFP }) {
      try audio.setPreferredInput(bluetooth)
    }
    let input = audio.currentRoute.inputs.first
    inputName = input?.portName ?? "none"
    isBluetoothInput = input?.portType == .bluetoothHFP

    let node = engine.inputNode
    let format = node.outputFormat(forBus: 0)
    guard format.sampleRate > 0, format.channelCount > 0 else {
      throw NSError(
        domain: "Jarvis", code: 1,
        userInfo: [NSLocalizedDescriptionKey: "No audio input is available"])
    }
    formatHz = format.sampleRate

    // These three are touched only on the audio thread.
    var frames = 0
    var windowStart = Date()
    node.removeTap(onBus: 0)
    node.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
      let level = Self.levelDb(of: buffer)
      frames += Int(buffer.frameLength)
      let elapsed = Date().timeIntervalSince(windowStart)
      var rate: Double?
      if elapsed >= 1 {
        rate = Double(frames) / elapsed
        frames = 0
        windowStart = Date()
      }
      Task { @MainActor in
        guard let self, self.isRunning else { return }
        self.levelDb = level
        if let rate { self.measuredHz = rate }
      }
    }
    engine.prepare()
    try engine.start()
    isRunning = true
  }

  /// Root-mean-square level of the first channel, in dBFS.
  private static func levelDb(of buffer: AVAudioPCMBuffer) -> Double {
    guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return -160 }
    var sum = 0.0
    for i in 0..<Int(buffer.frameLength) {
      let s = Double(samples[i])
      sum += s * s
    }
    let rms = (sum / Double(buffer.frameLength)).squareRoot()
    return rms > 0 ? max(-160, 20 * log10(rms)) : -160
  }
}
