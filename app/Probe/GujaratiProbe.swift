// Can this iPhone hear, understand and speak Gujarati offline? The answers decide
// whether Jarvis uses Apple's recogniser and voice or needs a local model.

import AVFoundation
import Foundation
import FoundationModels
import Speech

@MainActor
final class GujaratiProbe: ObservableObject {
  @Published private(set) var support = "Not run"
  @Published private(set) var heard = "Not run"
  @Published private(set) var voice = "Not run"
  @Published private(set) var busy = false

  private static let locale = Locale(identifier: "gu-IN")
  private let synthesizer = AVSpeechSynthesizer()

  var report: String {
    "Support:\n\(support)\n\nHeard:\n\(heard)\n\nVoice:\n\(voice)"
  }

  func checkSupport() async {
    busy = true
    defer { busy = false }
    support = "Checking. This may download Apple's Gujarati files..."
    var lines: [String] = []

    let recognizer = SFSpeechRecognizer(locale: Self.locale)
    lines.append("Recogniser: \(recognizer == nil ? "no" : "yes")")
    lines.append("Offline before download: \(Self.yes(recognizer?.supportsOnDeviceRecognition == true))")

    let general = await SpeechTranscriber.supportedLocales
    lines.append("New transcriber: \(Self.yes(general.contains(where: Self.isGujarati)))")
    let dictation = await DictationTranscriber.supportedLocales
    if let match = dictation.first(where: Self.isGujarati) {
      lines.append("Dictation transcriber: yes (\(match.identifier))")
      let module = DictationTranscriber(
        locale: match, contentHints: [], transcriptionOptions: [], reportingOptions: [], attributeOptions: [])
      do {
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
          try await request.downloadAndInstall()
          lines.append("Apple's Gujarati files: downloaded")
        } else {
          lines.append("Apple's Gujarati files: already here")
        }
      } catch {
        lines.append("Apple's Gujarati files: \(error.localizedDescription)")
      }
      let again = SFSpeechRecognizer(locale: Self.locale)
      lines.append("Offline after download: \(Self.yes(again?.supportsOnDeviceRecognition == true))")
    } else {
      lines.append("Dictation transcriber: no")
    }

    let languages = SystemLanguageModel.default.supportedLanguages
    lines.append("Apple's model: \(Self.yes(languages.contains { $0.languageCode?.identifier == "gu" }))")
    lines.append("Voices: \(Self.voices.isEmpty ? "none" : Self.voices.map(\.name).joined(separator: ", "))")
    support = lines.joined(separator: "\n")
  }

  func listen() async {
    busy = true
    defer { busy = false }
    // The old recogniser has no Gujarati on this iPhone; the new transcriber lists it.
    let supported = await SpeechTranscriber.supportedLocales
    guard let match = supported.first(where: Self.isGujarati) else {
      heard = "Listening for \(SpeechProbe.seconds) seconds. Speak Gujarati now..."
      heard = await SpeechProbe.run(locale: "gu-IN")
      return
    }
    heard = "Getting Apple's Gujarati files, then listening for \(SpeechProbe.seconds) seconds..."
    heard = await NewTranscriberProbe.run(locale: match, seconds: SpeechProbe.seconds) { [weak self] in
      self?.heard = "Listening for \(SpeechProbe.seconds) seconds. Speak Gujarati now..."
    }
  }

  func speak() {
    guard let found = Self.voices.first else {
      voice = "No Gujarati voice on this iPhone."
      return
    }
    _ = try? VoiceSession.open()
    let utterance = AVSpeechUtterance(string: "થઈ ગયું. ચાર વાગ્યે ક્લાયન્ટને ફોન કરવાનું યાદ કરાવીશ.")
    utterance.voice = found
    synthesizer.speak(utterance)
    voice = "Speaking with \(found.name)"
  }

  private static var voices: [AVSpeechSynthesisVoice] {
    AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("gu") }
  }

  private static func isGujarati(_ locale: Locale) -> Bool {
    locale.language.languageCode?.identifier == "gu"
  }

  private static func yes(_ value: Bool) -> String { value ? "yes" : "no" }
}

// MARK: - Apple's new transcriber

/// The text so far: finished parts, plus the part still being worked out.
private final class HeardText {
  private let lock = NSLock()
  private var finished = ""
  private var pending = ""
  private var problem: String?

  func take(_ text: String, isFinal: Bool) {
    lock.lock()
    if isFinal {
      finished += text
      pending = ""
    } else {
      pending = text
    }
    lock.unlock()
  }

  func fail(_ message: String) {
    lock.lock()
    problem = message
    lock.unlock()
  }

  var snapshot: (text: String, problem: String?) {
    lock.lock()
    defer { lock.unlock() }
    return (finished + pending, problem)
  }
}

/// Changes the microphone's audio into the format the transcriber asks for.
private final class Resampler {
  private let target: AVAudioFormat
  private var converter: AVAudioConverter?

  init(target: AVAudioFormat) { self.target = target }

  func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
    if buffer.format == target { return buffer }
    if converter == nil {
      converter = AVAudioConverter(from: buffer.format, to: target)
      // Without this the first samples of each buffer are held back.
      converter?.primeMethod = .none
    }
    guard let converter else { return nil }
    let ratio = target.sampleRate / buffer.format.sampleRate
    let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
    guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return nil }
    var given = false
    var failure: NSError?
    converter.convert(to: out, error: &failure) { _, status in
      if given {
        status.pointee = .noDataNow
        return nil
      }
      given = true
      status.pointee = .haveData
      return buffer
    }
    return failure == nil && out.frameLength > 0 ? out : nil
  }
}

/// Listens with SpeechAnalyzer and SpeechTranscriber, which work on the phone only.
enum NewTranscriberProbe {
  @MainActor
  static func run(locale: Locale, seconds: UInt64, onListening: @escaping () -> Void) async -> String {
    guard await Mic.requestPermission() else {
      return "Microphone permission denied (Settings > Jarvis > Microphone)."
    }
    var lines = ["New transcriber, \(locale.identifier)"]
    let transcriber = SpeechTranscriber(
      locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults], attributeOptions: [])
    do {
      if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
        try await request.downloadAndInstall()
        lines.append("Gujarati files: downloaded")
      } else {
        lines.append("Gujarati files: already here")
      }
    } catch {
      return (lines + ["Gujarati files: \(error.localizedDescription)"]).joined(separator: "\n")
    }
    guard let target = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
      return (lines + ["The transcriber gave no audio format."]).joined(separator: "\n")
    }

    let analyzer = SpeechAnalyzer(modules: [transcriber])
    let (stream, feed) = AsyncStream<AnalyzerInput>.makeStream()
    let text = HeardText()
    let reader = Task {
      do {
        for try await result in transcriber.results {
          text.take(String(result.text.characters), isFinal: result.isFinal)
        }
      } catch {
        text.fail(error.localizedDescription)
      }
    }

    let recorder = MicRecorder()
    let resampler = Resampler(target: target)
    do {
      try await analyzer.start(inputSequence: stream)
      let route = try Mic.openSession()
      lines.append("Input: \(route.name)")
      _ = try recorder.start { buffer in
        if let converted = resampler.convert(buffer) { feed.yield(AnalyzerInput(buffer: converted)) }
      }
    } catch {
      recorder.stop()
      feed.finish()
      reader.cancel()
      Mic.close()
      return (lines + ["Could not start: \(error.localizedDescription)"]).joined(separator: "\n")
    }

    onListening()
    try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
    recorder.stop()
    feed.finish()
    do {
      try await analyzer.finalizeAndFinishThroughEndOfInput()
    } catch {
      lines.append("Finishing: \(error.localizedDescription)")
    }
    // The results end by themselves once the input is finished; three seconds is the ceiling.
    let ceiling = Task {
      try? await Task.sleep(nanoseconds: 3_000_000_000)
      reader.cancel()
    }
    await reader.value
    ceiling.cancel()
    Mic.close()

    let result = text.snapshot
    lines.append("Frames: \(recorder.framesReceived), peak \(String(format: "%.3f", recorder.peak))")
    lines.append("Text: \(result.text.isEmpty ? "(nothing)" : result.text)")
    if let problem = result.problem { lines.append("Transcriber said: \(problem)") }
    return lines.joined(separator: "\n")
  }
}
