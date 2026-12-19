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
    heard = "Listening for \(SpeechProbe.seconds) seconds. Speak Gujarati now..."
    heard = await SpeechProbe.run(locale: "gu-IN")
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
