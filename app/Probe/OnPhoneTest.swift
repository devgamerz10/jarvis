// Throwaway test: do Flex (Gujarati hearing) and ZONOS (the Arjun voice) run on this
// iPhone, how fast, and in how much memory? The answers decide the meeting design.

import AVFoundation
import CryptoKit
import CTranscribe
import Foundation
import os
import SwiftUI
import Zonos3Core

// MARK: - Files

private struct TestFile {
  let address: String
  let place: String
  let sha256: String?
  let bytes: Int64

  static let flex = TestFile(
    address: "https://huggingface.co/paribompally/indic-transcribe-flex-gguf/resolve/63c619e5b16cca525294143a679a5a74b3c8f5b9/indic-transcribe-flex-Q8_0.gguf",
    place: "flex.gguf", sha256: "1084edcfe3abc21c413ae956580d761f844baf4d687d385c94b09a54fe57e2ab",
    bytes: 1_410_453_952)
  private static let voiceSource =
    "https://huggingface.co/mlx-community/ZONOS3-Mini-swift-ptq/resolve/a95067477f04c1feff6c3a16a431a7e409bee72a/"
  static let all = [
    flex,
    TestFile(
      address: voiceSource + "lm/model.safetensors", place: "zonos/lm/model.safetensors",
      sha256: "14f2e1a65447f88549176aa7bce4b6a73b621b6f3de199db5399731a8aaf2587", bytes: 777_626_853),
    TestFile(
      address: voiceSource + "codec/model.safetensors", place: "zonos/codec/model.safetensors",
      sha256: "e31dbebfa0ab00323a58c37545f3d6d2e0ad14dfbf03e468cf2cc7e6c1c892ad", bytes: 452_332_116),
    TestFile(address: voiceSource + "config.json", place: "zonos/config.json", sha256: nil, bytes: 8_720),
    TestFile(address: voiceSource + "tokenizer.json", place: "zonos/tokenizer.json", sha256: nil, bytes: 559_287),
  ]

  static var folder: URL {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("phone-test", isDirectory: true)
  }
  var url: URL { Self.folder.appendingPathComponent(place) }
  var isHere: Bool { FileManager.default.fileExists(atPath: url.path) }

  /// Checks a finished download and puts it in its place.
  func keep(_ temporary: URL) throws {
    if let sha256 {
      let handle = try FileHandle(forReadingFrom: temporary)
      defer { try? handle.close() }
      var hasher = SHA256()
      while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
      let found = hasher.finalize().map { String(format: "%02x", $0) }.joined()
      guard found == sha256 else { throw ProbeError(message: "\(place) arrived damaged, try again") }
    }
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    var folder = Self.folder
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try? folder.setResourceValues(values)
    try FileManager.default.moveItem(at: temporary, to: url)
  }
}

// MARK: - Flex

/// Used from one queue.
private final class FlexHearing {
  private var model: OpaquePointer?
  private var session: OpaquePointer?

  init(path: String) throws {
    _ = transcribe_init_backends_default()
    var load = transcribe_model_load_params()
    transcribe_model_load_params_init(&load)
    try Self.check(transcribe_model_load_file(path, &load, &model), "load")
    var settings = transcribe_session_params()
    transcribe_session_params_init(&settings)
    settings.n_threads = 4
    let status = transcribe_session_init(model, &settings, &session)
    if status.rawValue != 0 {
      transcribe_model_free(model)
      model = nil
    }
    try Self.check(status, "session")
  }

  deinit {
    if let session { transcribe_session_free(session) }
    if let model { transcribe_model_free(model) }
  }

  /// At most 30 seconds, mono, 16 kHz.
  func hear(_ samples: [Float]) throws -> String {
    var run = transcribe_run_params()
    transcribe_run_params_init(&run)
    let status = "gu".withCString { language in
      run.language = language
      return transcribe_run(session, samples, Int32(samples.count), &run)
    }
    try Self.check(status, "hear")
    return transcribe_full_text(session).map { String(cString: $0) } ?? ""
  }

  private static func check(_ status: transcribe_status, _ step: String) throws {
    guard status.rawValue != 0 else { return }
    let why = transcribe_status_string(Int32(status.rawValue)).map { String(cString: $0) } ?? "error"
    throw ProbeError(message: "Flex \(step): \(why)")
  }
}

// MARK: - The test

private struct TestClips: Decodable {
  struct Clip: Decodable {
    let start: Int
    let count: Int
    let text: String
  }
  let clips: [Clip]
  let arjun: [Float]
  /// Wrong words on the laptop with the same clips, in percent.
  let laptop: Int
}

/// Collects the microphone as 16 kHz mono; written on the audio thread.
private final class Collected {
  private let lock = NSLock()
  private var samples: [Float] = []
  func add(_ buffer: AVAudioPCMBuffer) {
    guard let channel = buffer.floatChannelData?[0] else { return }
    lock.withLock { samples += UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)) }
  }
  var all: [Float] { lock.withLock { samples } }
}

@MainActor
final class OnPhoneTest: ObservableObject {
  @Published private(set) var files = "Not downloaded"
  @Published private(set) var hearing = UserDefaults.standard.string(forKey: "phoneTestHearing") ?? "Not run"
  @Published private(set) var voice = UserDefaults.standard.string(forKey: "phoneTestVoice") ?? "Not run"
  @Published private(set) var own = "Not run"
  @Published private(set) var busy = false
  @Published private(set) var recording = false
  @Published private(set) var filesReady = false

  private static let stepKey = "phoneTestStep"
  private let queue = DispatchQueue(label: "jarvis.phone-test", qos: .userInitiated)
  private static var player: AVAudioPlayer?
  /// The rest of Jarvis leaves the audio session alone meanwhile, or the voice breaks up.
  static var isPlaying: Bool { player?.isPlaying ?? false }
  static let arjunFile = FileManager.default.temporaryDirectory.appendingPathComponent("arjun.wav")
  @Published private(set) var hasVoice = FileManager.default.fileExists(atPath: OnPhoneTest.arjunFile.path)
  private var recorder: MicRecorder?
  private var collected: Collected?
  private let stopWanted = OSAllocatedUnfairLock(initialState: false)

  var report: String {
    "Files: \(files)\n\nHearing:\n\(hearing)\n\nArjun:\n\(voice)\n\nOwn recording:\n\(own)"
  }

  /// If iOS closed the app during a test, says which step it was in.
  func appear() {
    filesReady = TestFile.all.allSatisfy(\.isHere)
    if filesReady { files = "All here" }
    if !busy, let step = UserDefaults.standard.string(forKey: Self.stepKey) {
      hearing = "THE APP CLOSED DURING: \(step)"
      UserDefaults.standard.removeObject(forKey: Self.stepKey)
    }
  }

  func stop() { stopWanted.withLock { $0 = true } }

  // MARK: Download

  func download() async {
    await whileAwake {
      let settings = URLSessionConfiguration.default
      settings.waitsForConnectivity = true
      let session = URLSession(configuration: settings)
      defer { session.finishTasksAndInvalidate() }
      for (index, file) in TestFile.all.enumerated() where !file.isHere {
        do {
          try await fetch(file, name: "File \(index + 1) of \(TestFile.all.count)", session: session)
        } catch {
          files = "Stopped: \(error.localizedDescription). Tap again."
          return
        }
      }
      filesReady = true
      files = "All here"
    }
  }

  private func fetch(_ file: TestFile, name: String, session: URLSession) async throws {
    guard let url = URL(string: file.address) else { throw URLError(.badURL) }
    var resume: Data?
    for attempt in 1...20 {
      do {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
          let done: @Sendable (URL?, URLResponse?, Error?) -> Void = { temporary, response, error in
            if let error { return cont.resume(throwing: error) }
            // 206 is a download that was picked up where it stopped.
            guard let temporary, let status = (response as? HTTPURLResponse)?.statusCode, status == 200 || status == 206
            else { return cont.resume(throwing: URLError(.badServerResponse)) }
            // The temporary file is gone once this returns, so it is checked here.
            cont.resume(with: Result { try file.keep(temporary) })
          }
          let task = resume.map { session.downloadTask(withResumeData: $0, completionHandler: done) }
            ?? session.downloadTask(with: url, completionHandler: done)
          task.resume()
          Task { [weak self] in
            while task.state == .running {
              let part = Double(task.countOfBytesReceived) / Double(file.bytes)
              self?.files = "\(name): \(min(100, Int(part * 100)))% of \(file.bytes / 1_000_000) MB"
              try? await Task.sleep(nanoseconds: 500_000_000)
            }
          }
        }
        return
      } catch let error as URLError where attempt < 20 {
        resume = error.downloadTaskResumeData
        try await Task.sleep(nanoseconds: 2_000_000_000)
      }
    }
  }

  // MARK: Hearing

  /// Reads the test sentences `rounds` times over; eleven rounds are about 30 minutes.
  func hear(rounds: Int) async {
    await whileAwake {
      hearing = "Loading Flex\u{2026}"
      guard let (clips, samples) = Self.testClips() else {
        hearing = "The test clips are missing"
        return
      }
      stopWanted.withLock { $0 = false }
      let wanted = stopWanted
      let show = progress { self.hearing = $0 }
      hearing = await onQueue("hearing, \(rounds) round(s)") {
        let start = Date()
        let flex = try FlexHearing(path: TestFile.flex.url.path)
        let loaded = Date().timeIntervalSince(start)
        var heard = 0.0
        var lowest = Self.freeMB
        var wrong = 0, total = 0, stopped = false
        var lines: [String] = []
        let began = Date()
        reading: for round in 0..<rounds {
          for (index, clip) in clips.clips.enumerated() {
            if wanted.withLock({ $0 }) { stopped = true; break reading }
            let text = try flex.hear(Array(samples[clip.start..<clip.start + clip.count]))
            heard += Double(clip.count) / 16_000
            lowest = min(lowest, Self.freeMB)
            if round == 0 {
              let (errors, words) = Self.errors(clip.text, text)
              wrong += errors
              total += words
              if index < 4 { lines.append(text) }
            }
            show("Heard \(Int(heard)) s of speech in \(Int(Date().timeIntervalSince(began))) s, \(Self.heat)")
          }
        }
        let took = Date().timeIntervalSince(began)
        return """
          \(stopped ? "Stopped early\n" : "")Loading: \(Self.short(loaded)) s
          Speech: \(Self.short(heard)) s, worked out in \(Self.short(took)) s
          A 30-minute meeting: about \(Self.short(took / max(heard, 1) * 30)) minutes
          Wrong words: \(total == 0 ? 0 : wrong * 100 / total)% (laptop: \(clips.laptop)%)
          Free memory, lowest: \(lowest) MB
          Phone: \(Self.heat)

          \(lines.joined(separator: "\n"))
          """
      }
    }
  }

  // MARK: Arjun

  func speak() async {
    await whileAwake {
      voice = "Loading Arjun\u{2026}"
      guard let (clips, _) = Self.testClips() else {
        voice = "The test clips are missing"
        return
      }
      let show = progress { self.voice = $0 }
      let place = Self.arjunFile
      try? FileManager.default.removeItem(at: place)
      voice = await onQueue("Arjun's voice") {
        let start = Date()
        var lowest = Self.freeMB
        var pcm: [Float] = []
        var lines: [String] = []
        do {
          let engine = try PhoneVoice(directory: TestFile.folder.appendingPathComponent("zonos"))
          lines.append("Loading: \(Self.short(Date().timeIntervalSince(start))) s")
          lowest = min(lowest, Self.freeMB)
          for (index, sentence) in Self.sentences.enumerated() {
            show("Making sentence \(index + 1) of \(Self.sentences.count)\u{2026}")
            let made = try engine.speak(sentence, speaker: clips.arjun, seed: 7)
            pcm += made.pcm + [Float](repeating: 0, count: made.sampleRate / 3)
            lowest = min(lowest, Self.freeMB)
            let length = Double(made.pcm.count) / Double(made.sampleRate)
            lines.append(
              "Sentence \(index + 1): \(Self.short(length)) s of speech in \(Self.short(made.totalSeconds)) s, "
                + "first sound after \(Self.short(made.firstAudioSeconds)) s")
          }
        }
        PhoneVoice.clear()
        try WAV.write(pcm, sampleRate: 44_100, to: place)
        lines.append("Voice memory at most: \(PhoneVoice.peakBytes / 1_000_000) MB")
        lines.append("Free memory, lowest: \(lowest) MB")
        lines.append("Phone: \(Self.heat)")
        return lines.joined(separator: "\n")
      }
      hasVoice = FileManager.default.fileExists(atPath: place.path)
      play(place)
    }
  }

  func playAgain() {
    play(Self.arjunFile)
  }

  private func play(_ url: URL) {
    guard FileManager.default.fileExists(atPath: url.path) else { return }
    do {
      try AVAudioSession.sharedInstance().setCategory(.playback)
      try AVAudioSession.sharedInstance().setActive(true)
      let player = try AVAudioPlayer(contentsOf: url)
      Self.player = player
      player.play()
    } catch {
      voice += "\nCould not play: \(error.localizedDescription)"
    }
  }

  private nonisolated static let sentences = [
    "રમેશભાઈ સાથે બાર ડિસેમ્બરે મીટિંગ થઈ હતી.",
    "તેમણે દર મહિને દસ હજાર રૂપિયાની એસઆઈપી શરૂ કરવાનું નક્કી કર્યું.",
    "દીકરીના લગ્ન માટે પાંચ વર્ષમાં પંદર લાખ રૂપિયા ભેગા કરવા છે.",
  ]

  // MARK: Own recording

  func startRecording() async {
    guard await Mic.requestPermission() else {
      own = "Microphone permission denied"
      return
    }
    guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)
    else { return }
    let recorder = MicRecorder(), collected = Collected(), resampler = Resampler(target: format)
    do {
      _ = try Mic.openSession()
      _ = try recorder.start { buffer in
        if let changed = resampler.convert(buffer) { collected.add(changed) }
      }
    } catch {
      Mic.close()
      own = "Could not start: \(error.localizedDescription)"
      return
    }
    self.recorder = recorder
    self.collected = collected
    recording = true
    own = "Recording. Speak Gujarati, then tap Stop. Nothing is saved."
  }

  func stopRecording() async {
    recorder?.stop()
    Mic.close()
    recording = false
    let samples = collected?.all ?? []
    recorder = nil
    collected = nil
    guard samples.count > 8_000 else {
      own = "Nothing was recorded"
      return
    }
    await whileAwake {
      own = "Listening to it\u{2026}"
      own = await onQueue("own recording") {
        let start = Date()
        let flex = try FlexHearing(path: TestFile.flex.url.path)
        var lines: [String] = []
        for part in Self.passages(samples) { lines.append(try flex.hear(Array(samples[part]))) }
        return "\(samples.count / 16_000) s of speech, ready in \(Self.short(Date().timeIntervalSince(start))) s\n\n"
          + lines.joined(separator: "\n")
      }
    }
  }

  /// Cuts at the quietest moment between 7 and 15 seconds, as in the laptop test.
  private nonisolated static func passages(_ samples: [Float]) -> [Range<Int>] {
    let step = 1_600
    let loudness = stride(from: 0, to: samples.count, by: step).map { start in
      samples[start..<min(start + step, samples.count)].reduce(Float(0)) { $0 + $1 * $1 }
    }
    var cuts = [0]
    while let last = cuts.last, loudness.count - last > 150 {
      let next = (last + 70..<last + 150).min { loudness[$0] < loudness[$1] } ?? last + 150
      cuts.append(next)
    }
    let ends = cuts.dropFirst().map { $0 * step } + [samples.count]
    return zip(cuts, ends).map { $0 * step..<$1 }
  }

  // MARK: Helpers

  /// Runs one test with the screen on and Jarvis's own models out of memory.
  private func whileAwake(_ work: @MainActor () async -> Void) async {
    guard !busy else { return }
    busy = true
    UIApplication.shared.isIdleTimerDisabled = true
    await IndicHearing.shared.release()
    await NeuralVoice.shared.release()
    await ArjunVoice.shared.release()
    await work()
    UIApplication.shared.isIdleTimerDisabled = false
    // Kept for when the page is closed; his own recording is not.
    UserDefaults.standard.set(hearing, forKey: "phoneTestHearing")
    UserDefaults.standard.set(voice, forKey: "phoneTestVoice")
    busy = false
  }

  private func progress(_ show: @escaping @MainActor (String) -> Void) -> @Sendable (String) -> Void {
    { text in Task { @MainActor in if self.busy { show(text) } } }
  }

  private func onQueue(_ step: String, _ work: @escaping () throws -> String) async -> String {
    UserDefaults.standard.set(step, forKey: Self.stepKey)
    let answer: String = await withCheckedContinuation { cont in
      queue.async {
        do { cont.resume(returning: try work()) } catch { cont.resume(returning: "Failed: \(error.localizedDescription) \(error)") }
      }
    }
    UserDefaults.standard.removeObject(forKey: Self.stepKey)
    // A progress line already on its way must not replace the answer.
    try? await Task.sleep(nanoseconds: 100_000_000)
    return answer
  }

  private nonisolated static var freeMB: Int { Int(os_proc_available_memory()) / 1_000_000 }

  private nonisolated static var heat: String {
    switch ProcessInfo.processInfo.thermalState {
    case .nominal: return "cool"
    case .fair: return "warm"
    case .serious: return "hot"
    case .critical: return "too hot"
    @unknown default: return "unknown"
    }
  }

  private nonisolated static func short(_ number: Double) -> String { String(format: "%.1f", number) }

  private nonisolated static func testClips() -> (TestClips, [Float])? {
    guard let list = Bundle.main.url(forResource: "clips", withExtension: "json", subdirectory: "testclips"),
      let sound = Bundle.main.url(forResource: "gujarati", withExtension: "wav", subdirectory: "testclips"),
      let data = try? Data(contentsOf: list), let clips = try? JSONDecoder().decode(TestClips.self, from: data),
      let audio = try? WAV.read(sound)
    else { return nil }
    return (clips, audio.samples)
  }

  /// Wrong, missing and extra words, and how many words there should be.
  private nonisolated static func errors(_ right: String, _ heard: String) -> (Int, Int) {
    let a = words(right), b = words(heard)
    var row = Array(0...b.count)
    for (i, x) in a.enumerated() {
      var corner = row[0]
      row[0] = i + 1
      for (j, y) in b.enumerated() {
        let best = min(row[j + 1] + 1, row[j] + 1, corner + (x == y ? 0 : 1))
        corner = row[j + 1]
        row[j + 1] = best
      }
    }
    return (row[b.count], a.count)
  }

  private nonisolated static func words(_ text: String) -> [String] {
    String(String.UnicodeScalarView(text.lowercased().unicodeScalars.map { scalar in
      CharacterSet.alphanumerics.contains(scalar) || CharacterSet.nonBaseCharacters.contains(scalar) ? scalar : " "
    })).split(separator: " ").map(String.init)
  }
}

struct OnPhoneTestSection: View {
  @ObservedObject var test: OnPhoneTest

  var body: some View {
    Section("New voice test") {
      Button("1. Download (2.6 GB, Wi-Fi or 5G, keep open)") { Task { await test.download() } }
        .disabled(test.busy || test.filesReady)
      line(test.files)
      Button("2. Test hearing") { Task { await test.hear(rounds: 1) } }
        .disabled(!ready)
      Button("3. Test a 30-minute meeting") { Task { await test.hear(rounds: 11) } }
        .disabled(!ready)
      if test.busy && test.filesReady { Button("Stop hearing test") { test.stop() } }
      line(test.hearing)
      Button("4. Hear Arjun") { Task { await test.speak() } }
        .disabled(!ready)
      Button("Play Arjun again") { test.playAgain() }
        .disabled(test.busy || test.recording)
      if test.hasVoice { ShareLink("Send Arjun's sound file", item: OnPhoneTest.arjunFile) }
      line(test.voice)
      Button(test.recording ? "Stop and read it" : "5. Record yourself") {
        Task { if test.recording { await test.stopRecording() } else { await test.startRecording() } }
      }
      .disabled(test.busy || !test.filesReady)
      line(test.own)
    }
    .onAppear { test.appear() }
  }

  private var ready: Bool { test.filesReady && !test.busy && !test.recording }

  private func line(_ text: String) -> some View {
    Text(text).font(.footnote.monospaced()).textSelection(.enabled)
  }
}
