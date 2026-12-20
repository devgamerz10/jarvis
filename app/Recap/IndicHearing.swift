// Gujarati speech to text with AI4Bharat's IndicConformer, run on the iPhone by
// sherpa-onnx. Apple's own Gujarati transcriber made too many mistakes. The model
// (about 137 MB) is fetched once, checked against its published checksum, and kept
// in Application Support. It reads a finished stretch of speech, not a live stream,
// so the recorder hands it the meeting a passage at a time.

import CryptoKit
import Foundation
import SherpaOnnx

final class IndicHearing: @unchecked Sendable {
  static let shared = IndicHearing()

  private struct ModelFile {
    let name: String
    let sha256: String
  }

  // The int8 CTC export published as udyogmandir/indicconformer-sherpa-onnx (MIT,
  // weights by AI4Bharat). The checksums are the ones its README lists.
  private static let source = "https://huggingface.co/udyogmandir/indicconformer-sherpa-onnx/resolve/main/gu/"
  private static let files = [
    ModelFile(name: "model.int8.onnx", sha256: "bf5799b637df57788bc72252195665757bf248b900aa696254dae8cd9db17995"),
    ModelFile(name: "tokens.txt", sha256: "9cee681162ec8fad9a5c359f2fb62e8f48b8a59917c3630b007cc84e2d9f5d0d"),
  ]

  private let queue = DispatchQueue(label: "jarvis.indic-hearing", qos: .userInitiated)
  private var recognizer: SherpaOnnxOfflineRecognizer?  // touched on `queue` only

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
    guard let folder = Self.folder, let base = URL(string: Self.source) else { throw CocoaError(.fileNoSuchFile) }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for file in Self.files {
      let place = folder.appendingPathComponent(file.name)
      if FileManager.default.fileExists(atPath: place.path) { continue }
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

  /// The passage as Gujarati text; empty when nothing was said or the model is not there.
  /// `samples` are mono, 16 kHz.
  func transcribe(_ samples: [Float]) async -> String {
    await withCheckedContinuation { (cont: CheckedContinuation<String, Never>) in
      queue.async { [self] in
        guard loaded(), let recognizer else {
          cont.resume(returning: "")
          return
        }
        let text = recognizer.decode(samples: samples, sampleRate: 16_000).text
        cont.resume(returning: text.trimmingCharacters(in: .whitespacesAndNewlines))
      }
    }
  }

  // MARK: - On the queue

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
