// Probe logic for Part A: each function tries one Apple-side risk on the real
// phone and returns plain text for the probe screen. Temporary; removed in Task 13.

import AVFoundation
import Foundation
import FoundationModels
import os
import Security
import Speech
import UIKit
import UserNotifications

// MARK: - Microphone

/// Opens the audio session the way the old VoiceCapture.open() did.
enum Mic {
  struct Route {
    var name: String
    var isBluetooth: Bool
  }

  static func openSession() throws -> Route {
    let session = AVAudioSession.sharedInstance()
    try session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothHFP])
    try session.setActive(true)
    // Prefer the glasses (Bluetooth HFP) over the phone's own microphone.
    if let hfp = session.availableInputs?.first(where: { $0.portType == .bluetoothHFP }) {
      try session.setPreferredInput(hfp)
    }
    let input = session.currentRoute.inputs.first
    return Route(
      name: input?.portName ?? "no input",
      isBluetooth: input?.portType == .bluetoothHFP
    )
  }

  static func close() {
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
  }

  static func requestPermission() async -> Bool {
    await AVAudioApplication.requestRecordPermission()
  }
}

struct ProbeError: LocalizedError {
  var message: String
  var errorDescription: String? { message }
}

/// Taps AVAudioEngine's input. Call start() only after Mic.openSession(), so the
/// input format is read from the active session.
final class MicRecorder {
  private let engine = AVAudioEngine()
  private let lock = NSLock()
  private var frames: AVAudioFrameCount = 0
  private var peakLevel: Float = 0
  private var running = false

  /// Starts the tap; `onBuffer` is called on the audio thread.
  func start(onBuffer: ((AVAudioPCMBuffer) -> Void)? = nil) throws -> AVAudioFormat {
    let input = engine.inputNode
    let format = input.outputFormat(forBus: 0)
    guard format.sampleRate > 0, format.channelCount > 0 else {
      throw ProbeError(message: "Input has no audio format (no microphone route)")
    }
    input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
      self?.note(buffer)
      onBuffer?(buffer)
    }
    engine.prepare()
    try engine.start()
    running = true
    return format
  }

  func stop() {
    guard running else { return }
    running = false
    engine.inputNode.removeTap(onBus: 0)
    engine.stop()
  }

  var framesReceived: AVAudioFrameCount {
    lock.lock()
    defer { lock.unlock() }
    return frames
  }

  var peak: Float {
    lock.lock()
    defer { lock.unlock() }
    return peakLevel
  }

  private func note(_ buffer: AVAudioPCMBuffer) {
    var bufferPeak: Float = 0
    if let channel = buffer.floatChannelData?[0] {
      for i in 0..<Int(buffer.frameLength) {
        bufferPeak = max(bufferPeak, abs(channel[i]))
      }
    }
    lock.lock()
    frames += buffer.frameLength
    peakLevel = max(peakLevel, bufferPeak)
    lock.unlock()
  }
}

// MARK: - Model probe

/// The four kinds the classifier may answer with (guided generation).
@Generable
enum ProbeRequestKind {
  case reminder
  case meeting
  case note
  case question
}

@Generable
struct ProbeClassification {
  @Guide(description: "What kind of request the sentence is.")
  var kind: ProbeRequestKind
}

enum ModelProbe {
  static let sentence = "remind me to call the bank at 4 pm on Friday"

  static func run() async -> String {
    let model = SystemLanguageModel.default
    switch model.availability {
    case .available:
      break
    case .unavailable(let reason):
      // String(describing:) avoids depending on the reason enum being frozen.
      return "Unavailable: \(String(describing: reason))"
    @unknown default:
      return "Unavailable: unknown availability \(String(describing: model.availability))"
    }

    let session = LanguageModelSession(
      instructions: "Classify the user's sentence as a reminder, meeting, note or question."
    )
    let start = Date()
    do {
      let response = try await session.respond(
        to: sentence,
        generating: ProbeClassification.self
      )
      let seconds = Date().timeIntervalSince(start)
      return """
        Available
        Sentence: \(sentence)
        Answer: \(String(describing: response.content.kind))
        Time: \(String(format: "%.2f", seconds)) s
        """
    } catch {
      return "Available, but the request failed: \(error.localizedDescription)"
    }
  }
}

// MARK: - Speech probe

/// Thread-safe holder for the recogniser's latest output.
private final class TranscriptBox {
  private let lock = NSLock()
  private var text = ""
  private var done = false
  private var errorText: String?

  func update(text: String, isFinal: Bool) {
    lock.lock()
    self.text = text
    if isFinal { done = true }
    lock.unlock()
  }

  func fail(_ message: String) {
    lock.lock()
    errorText = message
    done = true
    lock.unlock()
  }

  var snapshot: (text: String, isFinal: Bool, error: String?) {
    lock.lock()
    defer { lock.unlock() }
    return (text, done, errorText)
  }
}

enum SpeechProbe {
  static let seconds: UInt64 = 8

  static func run(locale: String = "en-US") async -> String {
    guard await Mic.requestPermission() else {
      return "Microphone permission denied (Settings > Jarvis > Microphone)."
    }
    let status = await withCheckedContinuation { (cont: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in
      SFSpeechRecognizer.requestAuthorization { cont.resume(returning: $0) }
    }
    guard status == .authorized else {
      return "Speech recognition not authorised (status \(status.rawValue))."
    }
    guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: locale)) else {
      return "No \(locale) speech recogniser on this phone."
    }
    // Nothing may leave the phone: stop if on-device recognition is not offered.
    guard recognizer.supportsOnDeviceRecognition else {
      return "On-device recognition NOT supported for \(locale); probe stopped (no network speech)."
    }

    let request = SFSpeechAudioBufferRecognitionRequest()
    request.shouldReportPartialResults = true
    request.requiresOnDeviceRecognition = true

    let box = TranscriptBox()
    let recorder = MicRecorder()
    var lines: [String] = []
    do {
      let route = try Mic.openSession()
      lines.append("Input: \(route.name)")
      lines.append("Bluetooth: \(route.isBluetooth)")
      let format = try recorder.start { buffer in request.append(buffer) }
      lines.append("Format: \(Int(format.sampleRate)) Hz, \(format.channelCount) ch")
    } catch {
      recorder.stop()
      Mic.close()
      return (lines + ["Mic error: \(error.localizedDescription)"]).joined(separator: "\n")
    }

    let task = recognizer.recognitionTask(with: request) { result, error in
      if let result = result {
        box.update(text: result.bestTranscription.formattedString, isFinal: result.isFinal)
      }
      if let error = error {
        box.fail(error.localizedDescription)
      }
    }

    try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
    recorder.stop()
    request.endAudio()
    // Give the recogniser up to 3 seconds to deliver the final text.
    for _ in 0..<30 where !box.snapshot.isFinal {
      try? await Task.sleep(nanoseconds: 100_000_000)
    }
    task.cancel()
    Mic.close()

    let result = box.snapshot
    lines.append("On-device: \(request.requiresOnDeviceRecognition) (supported: \(recognizer.supportsOnDeviceRecognition))")
    lines.append("Frames: \(recorder.framesReceived), peak \(String(format: "%.3f", recorder.peak))")
    lines.append("Text: \(result.text.isEmpty ? "(nothing)" : result.text)")
    if let error = result.error {
      lines.append("Recogniser said: \(error)")
    }
    return lines.joined(separator: "\n")
  }
}

// MARK: - Spoken alert probe

/// Writes AVSpeechSynthesizer output to a 16-bit linear PCM .caf file, a format
/// UNNotificationSound accepts (must be under 30 seconds).
final class SpeechFileWriter {
  private let synthesizer = AVSpeechSynthesizer()

  /// State shared with the synthesiser's callback (kept in a class so the
  /// callback mutates no captured local variables).
  private final class FileState {
    let url: URL
    let continuation: CheckedContinuation<Double, Error>
    var file: AVAudioFile?
    var finished = false
    var frames: AVAudioFramePosition = 0
    var sampleRate: Double = 0

    init(url: URL, continuation: CheckedContinuation<Double, Error>) {
      self.url = url
      self.continuation = continuation
    }

    func receive(_ buffer: AVAudioBuffer) {
      guard !finished, let pcm = buffer as? AVAudioPCMBuffer else { return }
      // A zero-length buffer marks the end of the utterance.
      if pcm.frameLength == 0 {
        finished = true
        file = nil  // closes the file
        if frames > 0, sampleRate > 0 {
          continuation.resume(returning: Double(frames) / sampleRate)
        } else {
          continuation.resume(throwing: ProbeError(message: "Synthesiser produced no audio"))
        }
        return
      }
      do {
        if file == nil {
          sampleRate = pcm.format.sampleRate
          // 16-bit integer linear PCM in a .caf container.
          let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: pcm.format.sampleRate,
            AVNumberOfChannelsKey: pcm.format.channelCount,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
          ]
          file = try AVAudioFile(
            forWriting: url,
            settings: settings,
            commonFormat: pcm.format.commonFormat,
            interleaved: pcm.format.isInterleaved
          )
        }
        try file?.write(from: pcm)
        frames += AVAudioFramePosition(pcm.frameLength)
      } catch {
        finished = true
        file = nil
        continuation.resume(throwing: error)
      }
    }
  }

  /// Returns the length of the written file in seconds.
  func write(_ text: String, to url: URL) async throws -> Double {
    try? FileManager.default.removeItem(at: url)
    let utterance = AVSpeechUtterance(string: text)
    utterance.voice = AVSpeechSynthesisVoice(language: "en-US")

    return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Double, Error>) in
      let state = FileState(url: url, continuation: cont)
      synthesizer.write(utterance) { buffer in
        state.receive(buffer)
      }
    }
  }
}

enum Notifications {
  static func ensurePermission() async -> String? {
    let center = UNUserNotificationCenter.current()
    do {
      let granted = try await center.requestAuthorization(options: [.alert, .sound])
      return granted ? nil : "Notifications not allowed (Settings > Jarvis > Notifications)."
    } catch {
      return "Notification permission error: \(error.localizedDescription)"
    }
  }

  static func schedule(id: String, title: String, body: String, sound: UNNotificationSound, after seconds: TimeInterval) async throws {
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = body
    content.sound = sound
    let trigger = UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)
    let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
    try await UNUserNotificationCenter.current().add(request)
  }

  static func pendingCount() async -> Int {
    await UNUserNotificationCenter.current().pendingNotificationRequests().count
  }
}

enum AlertProbe {
  static let soundFileName = "client-call.caf"

  /// Library/Sounds inside the app container: one of the places
  /// UNNotificationSound(named:) looks.
  static func soundsDirectory() throws -> URL {
    let library = try FileManager.default.url(
      for: .libraryDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    let sounds = library.appendingPathComponent("Sounds", isDirectory: true)
    try FileManager.default.createDirectory(at: sounds, withIntermediateDirectories: true)
    return sounds
  }

  static func runSpoken(writer: SpeechFileWriter) async -> String {
    if let problem = await Notifications.ensurePermission() { return problem }
    do {
      let url = try soundsDirectory().appendingPathComponent(soundFileName)
      let seconds = try await writer.write("Client call now", to: url)
      let sound = UNNotificationSound(named: UNNotificationSoundName(rawValue: soundFileName))
      try await Notifications.schedule(
        id: "probe.alert.spoken", title: "Client call", body: "Spoken alert probe",
        sound: sound, after: 60)
      return """
        Wrote Library/Sounds/\(soundFileName) (\(String(format: "%.1f", seconds)) s)
        Spoken alert scheduled for 60 s from now.
        Close Jarvis and wait.
        """
    } catch {
      return "Spoken alert failed: \(error.localizedDescription)"
    }
  }

  static func runDefault() async -> String {
    if let problem = await Notifications.ensurePermission() { return problem }
    do {
      try await Notifications.schedule(
        id: "probe.alert.default", title: "Client call", body: "Default sound probe",
        sound: .default, after: 60)
      return "Default-sound alert scheduled for 60 s from now.\nClose Jarvis and wait."
    } catch {
      return "Default alert failed: \(error.localizedDescription)"
    }
  }
}

// MARK: - Renewal marker

enum RenewalProbe {
  static func markerURL() throws -> URL {
    let support = try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    return support.appendingPathComponent("renewal-marker.txt")
  }

  static func write() async -> String {
    if let problem = await Notifications.ensurePermission() { return problem }
    do {
      let stamp = ISO8601DateFormatter().string(from: Date())
      try stamp.write(to: try markerURL(), atomically: true, encoding: .utf8)
      try await Notifications.schedule(
        id: "probe.renewal", title: "Jarvis renewal check",
        body: "Scheduled \(stamp). Open Jarvis and check the Renewal row.",
        sound: .default, after: 8 * 24 * 60 * 60)
      return await status()
    } catch {
      return "Renewal marker failed: \(error.localizedDescription)"
    }
  }

  static func status() async -> String {
    var lines: [String] = []
    if let url = try? markerURL(), let text = try? String(contentsOf: url, encoding: .utf8) {
      lines.append("Marker file: exists, written \(text)")
    } else {
      lines.append("Marker file: missing")
    }
    lines.append("Pending notifications: \(await Notifications.pendingCount())")
    return lines.joined(separator: "\n")
  }
}

// MARK: - Header facts

enum AppFacts {
  static var bundleID: String { Bundle.main.bundleIdentifier ?? "unknown" }

  /// The Team ID prefix of the signed app, read from the default keychain
  /// access group ("TEAMID.bundle.id") of a throwaway keychain item.
  static func teamIDPrefix() -> String? {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "jarvis.probe",
      kSecAttrAccount as String: "team-id",
      kSecReturnAttributes as String: true,
    ]
    var result: CFTypeRef?
    var status = SecItemCopyMatching(query as CFDictionary, &result)
    if status == errSecItemNotFound {
      status = SecItemAdd(query as CFDictionary, &result)
    }
    guard status == errSecSuccess,
      let attributes = result as? [String: Any],
      let group = attributes[kSecAttrAccessGroup as String] as? String,
      let prefix = group.split(separator: ".").first
    else { return nil }
    return String(prefix)
  }

  static var availableMemoryMB: Int {
    Int(os_proc_available_memory()) / 1_048_576
  }
}
