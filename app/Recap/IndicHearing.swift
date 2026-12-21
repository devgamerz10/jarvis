// Gujarati speech to text with AI4Bharat's IndicConformer, run on the iPhone by
// sherpa-onnx. Apple's own Gujarati transcriber made too many mistakes. The model
// (about 137 MB) is fetched once, checked against its published checksum, and kept
// in Application Support. It reads a finished stretch of speech, not a live stream,
// so the recorder hands it the meeting a passage at a time.

import CryptoKit
import Foundation
import JarvisCore
import SherpaOnnx

final class IndicHearing: @unchecked Sendable {
  static let shared = IndicHearing()

  private struct ModelFile {
    let name: String
    let sha256: String
    var source = IndicHearing.source
  }

  // The int8 CTC export published as udyogmandir/indicconformer-sherpa-onnx (MIT,
  // weights by AI4Bharat). The checksums are the ones its README lists.
  private static let source = "https://huggingface.co/udyogmandir/indicconformer-sherpa-onnx/resolve/main/gu/"
  private static let files = [
    ModelFile(name: "model.int8.onnx", sha256: "bf5799b637df57788bc72252195665757bf248b900aa696254dae8cd9db17995"),
    ModelFile(name: "tokens.txt", sha256: "9cee681162ec8fad9a5c359f2fb62e8f48b8a59917c3630b007cc84e2d9f5d0d"),
    // Whisper tiny, used only to tell which language was spoken.
    ModelFile(
      name: "tiny-encoder.int8.onnx", sha256: "d24fb083ae3b1041fc24e97971d60e280c9342201fbb67b0ab428a8b4a51a434",
      source: whisperSource),
    ModelFile(
      name: "tiny-decoder.int8.onnx", sha256: "d2fece8dd42771f1df975c6c0445770d0c292bf7547c2cae04a6c0cc57540925",
      source: whisperSource),
  ]
  private static let whisperSource = "https://huggingface.co/csukuangfj/sherpa-onnx-whisper-tiny/resolve/main/"
  /// Quiet put before and after the speech. Without it the model loses much of a
  /// sentence that starts or stops abruptly: of 14 recorded Gujarati sentences cut off
  /// after three seconds, seven came out nearly empty, and none with the quiet added.
  private static let quietBefore = [Float](repeating: 0, count: 16_000)
  private static let quietAfter = [Float](repeating: 0, count: 8_000)

  private let queue = DispatchQueue(label: "jarvis.indic-hearing", qos: .userInitiated)
  private var recognizer: SherpaOnnxOfflineRecognizer?  // touched on `queue` only
  private var teller: SherpaOnnxSpokenLanguageIdentificationWrapper?  // touched on `queue` only

  private static var folder: URL? {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
      .appendingPathComponent("gujarati-hearing", isDirectory: true)
  }

  /// True when both files are on the phone. They were checked when they were saved.
  var filesPresent: Bool {
    guard let folder = Self.folder else { return false }
    return Self.files.allSatisfy { FileManager.default.fileExists(atPath: folder.appendingPathComponent($0.name).path) }
  }

  /// Downloads whichever file is missing. Throws when a download fails or a file is
  /// not the one that was published.
  func fetchFiles() async throws {
    guard let folder = Self.folder else { throw CocoaError(.fileNoSuchFile) }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for file in Self.files {
      let place = folder.appendingPathComponent(file.name)
      if FileManager.default.fileExists(atPath: place.path) { continue }
      guard let base = URL(string: file.source) else { throw URLError(.badURL) }
      let (temporary, response) = try await URLSession.shared.download(from: base.appendingPathComponent(file.name))
      guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
      guard try Self.sha256(of: temporary) == file.sha256 else {
        try? FileManager.default.removeItem(at: temporary)
        throw URLError(.cannotDecodeContentData)
      }
      try FileManager.default.moveItem(at: temporary, to: place)
    }
  }

  /// Loads the model if needed. False when the files are missing.
  func load() async -> Bool {
    await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
      queue.async { [self] in cont.resume(returning: loaded()) }
    }
  }

  /// Lets go of both models to make room; the next use loads them again.
  func release() async {
    await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
      queue.async { [self] in
        recognizer = nil
        teller = nil
        cont.resume()
      }
    }
  }

  /// Loads both models ahead of time, so the first Gujarati sentence does not wait for them.
  func warm() {
    queue.async { [self] in
      _ = loaded()
      _ = tellerLoaded()
    }
  }

  /// The passage as Gujarati text; empty when nothing was said or the model is not there.
  /// `samples` are mono, 16 kHz.
  func transcribe(_ samples: [Float]) async -> String {
    await hear(samples, start: 0).text
  }

  /// The passage as text, and when each word was said. `start` is when the passage began,
  /// in seconds from the start of the meeting.
  func hear(_ samples: [Float], start: Double) async -> (text: String, words: [HeardWord]) {
    await withCheckedContinuation { (cont: CheckedContinuation<(text: String, words: [HeardWord]), Never>) in
      queue.async { [self] in
        guard loaded(), let recognizer else {
          cont.resume(returning: (text: "", words: []))
          return
        }
        let padded = Self.quietBefore + samples + Self.quietAfter
        let heard = recognizer.decode(samples: padded, sampleRate: 16_000)
        let text = heard.text.trimmingCharacters(in: .whitespacesAndNewlines)
        var tokens: [String] = []
        if let list = heard.result.pointee.tokens_arr {
          tokens = (0..<heard.count).map { index in list[index].map { String(cString: $0) } ?? "" }
        }
        let words = HeardWord.words(
          text: text, tokens: tokens, times: heard.timestamps,
          offset: start - Double(Self.quietBefore.count) / 16_000,
          start: start, length: Double(samples.count) / 16_000)
        cont.resume(returning: (text: text, words: words))
      }
    }
  }

  /// True when the speech is not English. Whisper tiny takes short Gujarati for almost any
  /// language (Hindi, Telugu, Indonesian, Japanese) but hardly ever for English, so
  /// "not English" is the answer to trust: on 60 recorded sentences cut at three seconds
  /// it was right 59 times, against 48 for a list of Indian languages.
  /// False when it cannot tell, so English stays the default.
  func soundsGujarati(_ samples: [Float]) async -> Bool {
    await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
      queue.async { [self] in
        guard tellerLoaded(), let teller else {
          cont.resume(returning: false)
          return
        }
        let answer = teller.decode(samples: samples, sampleRate: 16_000)
        guard answer.result != nil else {
          cont.resume(returning: false)
          return
        }
        cont.resume(returning: !answer.lang.isEmpty && answer.lang != "en")
      }
    }
  }

  // MARK: - On the queue

  private func tellerLoaded() -> Bool {
    if teller != nil { return true }
    guard filesPresent, let folder = Self.folder else { return false }
    let whisper = sherpaOnnxSpokenLanguageIdentificationWhisperConfig(
      encoder: folder.appendingPathComponent("tiny-encoder.int8.onnx").path,
      decoder: folder.appendingPathComponent("tiny-decoder.int8.onnx").path)
    var config = sherpaOnnxSpokenLanguageIdentificationConfig(whisper: whisper, numThreads: 2)
    let made = SherpaOnnxSpokenLanguageIdentificationWrapper(config: &config)
    if made.slid != nil { teller = made }
    return teller != nil
  }

  private func loaded() -> Bool {
    if recognizer != nil { return true }
    // The library stops the app on a model it cannot read, so never hand it a missing file.
    guard filesPresent, let folder = Self.folder else { return false }
    let model = sherpaOnnxOfflineModelConfig(
      tokens: folder.appendingPathComponent("tokens.txt").path,
      nemoCtc: sherpaOnnxOfflineNemoEncDecCtcModelConfig(
        model: folder.appendingPathComponent("model.int8.onnx").path),
      numThreads: 4)
    var config = sherpaOnnxOfflineRecognizerConfig(
      featConfig: sherpaOnnxFeatureConfig(sampleRate: 16_000, featureDim: 80), modelConfig: model)
    recognizer = SherpaOnnxOfflineRecognizer(config: &config)
    return true
  }

  private static func sha256(of url: URL) throws -> String {
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    var hasher = SHA256()
    while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
      hasher.update(data: chunk)
    }
    return hasher.finalize().map { String(format: "%02x", $0) }.joined()
  }
}
