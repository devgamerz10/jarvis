// The big language model's place in the app: its one download (2.5 GB, over Wi-Fi or mobile data,
// continues while Jarvis is in the background), and the Gujarati meeting notes it writes.

import Combine
import CryptoKit
import Foundation
import JarvisCore
import UIKit
import os

@MainActor
final class Brain: NSObject, ObservableObject {
  static let shared = Brain()

  enum State: Equatable {
    case missing, checking, ready
    case downloading(Double)
    case failed(String)
  }

  @Published private(set) var state: State = .missing

  private nonisolated static let address =
    "https://huggingface.co/Qwen/Qwen3-4B-GGUF/resolve/main/Qwen3-4B-Q4_K_M.gguf"
  private nonisolated static let sha256 = "7485fe6f11af29433bc51cab58009521f205840f5b4ae3a32fa7f92e8534fdf5"
  private nonisolated static let bytes: Int64 = 2_497_280_256
  private nonisolated static let sessionName = "jarvis.brain"
  /// The memory the model's working space needs, with a little left for the app.
  private nonisolated static let neededMemory = 1_300_000_000

  private let queue = DispatchQueue(label: "jarvis.brain", qos: .userInitiated)
  private var session: URLSession?
  private var resumeData: Data?

  private nonisolated static var folder: URL? {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
      .appendingPathComponent("brain", isDirectory: true)
  }
  private nonisolated static var file: URL? { folder?.appendingPathComponent("qwen3-4b-q4.gguf") }
  private nonisolated static var unchecked: URL? { folder?.appendingPathComponent("unchecked.gguf") }

  var isReady: Bool { state == .ready }

  var detail: String {
    switch state {
    case .missing: return "Qwen3 4B, for Gujarati meeting notes. 2.5 GB, once, on Wi-Fi or 5G"
    case .downloading(let part): return "Downloading, \(Int(part * 100))% of 2.5 GB"
    case .checking: return "Checking the file\u{2026}"
    case .ready: return "Ready. Writes notes from Gujarati meetings"
    case .failed(let why): return why
    }
  }

  /// Called when Jarvis opens: picks up a finished file, or a download still running.
  func resume() {
    guard session == nil else { return }
    if let file = Self.file, FileManager.default.fileExists(atPath: file.path) {
      state = .ready
      return
    }
    if let unchecked = Self.unchecked, FileManager.default.fileExists(atPath: unchecked.path) {
      check()
      return
    }
    let session = openSession()
    session.getAllTasks { tasks in
      let running = !tasks.isEmpty
      Task { @MainActor in
        if running, self.state == .missing { self.state = .downloading(0) }
      }
    }
  }

  func download() {
    switch state {
    case .missing, .failed: break
    case .downloading, .checking, .ready: return
    }
    guard let url = URL(string: Self.address) else { return }
    let session = openSession()
    let task = resumeData.map { session.downloadTask(withResumeData: $0) } ?? session.downloadTask(with: url)
    resumeData = nil
    state = .downloading(0)
    task.resume()
  }

  private func openSession() -> URLSession {
    if let session { return session }
    let settings = URLSessionConfiguration.background(withIdentifier: Self.sessionName)
    settings.isDiscretionary = false
    let made = URLSession(configuration: settings, delegate: self, delegateQueue: nil)
    session = made
    return made
  }

  /// Compares the file with its published checksum before it is ever loaded.
  private func check() {
    guard state != .checking, let unchecked = Self.unchecked, let file = Self.file else { return }
    state = .checking
    Task.detached(priority: .userInitiated) {
      let good = (try? Self.digest(of: unchecked)) == Self.sha256
      var saved = false
      if good {
        saved = (try? FileManager.default.moveItem(at: unchecked, to: file)) != nil
      } else {
        try? FileManager.default.removeItem(at: unchecked)
      }
      // A model that can be fetched again has no place in the iCloud backup.
      if saved {
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var place = file
        try? place.setResourceValues(values)
      }
      let done = saved
      await MainActor.run {
        self.state = done ? .ready : .failed("The file was damaged. Download it again")
      }
    }
  }

  private nonisolated static func digest(of url: URL) throws -> String {
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    var hasher = SHA256()
    while try autoreleasepool(invoking: {
      guard let chunk = try handle.read(upToCount: 4 << 20), !chunk.isEmpty else { return false }
      hasher.update(data: chunk)
      return true
    }) {}
    return hasher.finalize().map { String(format: "%02x", $0) }.joined()
  }

  // MARK: - Meeting notes

  /// Notes in English from a Gujarati transcript. Nil when the model is not there, the
  /// phone is short of memory, or Jarvis is not on screen (iOS stops the graphics chip
  /// for apps in the background).
  func notes(from transcript: String) async -> (points: [String], tasks: [String])? {
    guard isReady, let path = Self.file?.path, UIApplication.shared.applicationState == .active else { return nil }
    let chunks = Chunker.chunks(of: transcript, maxCharacters: LocalNotes.chunkCharacters)
    guard !chunks.isEmpty else { return nil }
    return await working { Self.write(chunks, path: path, shouldStop: $0) }
  }

  /// The model's plain answer to each prompt. Nil when it could not answer them all.
  func answers(to prompts: [String]) async -> [String]? {
    guard !prompts.isEmpty, isReady, let path = Self.file?.path,
      UIApplication.shared.applicationState == .active
    else { return nil }
    return await working { shouldStop in
      guard os_proc_available_memory() > Self.neededMemory, let model = LocalModel(path: path) else { return nil }
      var answers: [String] = []
      for prompt in prompts {
        guard let answer = model.answer(prompt, longest: 200, shouldStop: shouldStop) else { return nil }
        answers.append(answer)
      }
      return answers
    }
  }

  /// Runs the model's work with the screen kept on and the speech models out of memory.
  /// The work is told to stop when Jarvis leaves the screen.
  private func working<Answer: Sendable>(
    _ work: @escaping @Sendable (_ shouldStop: () -> Bool) -> Answer?
  ) async -> Answer? {
    let left = OSAllocatedUnfairLock(initialState: false)
    let watch = NotificationCenter.default.addObserver(
      forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil
    ) { _ in left.withLock { $0 = true } }
    let wasAwake = UIApplication.shared.isIdleTimerDisabled
    UIApplication.shared.isIdleTimerDisabled = true
    // Make room: the speech models load again by themselves when next needed.
    await IndicHearing.shared.release()
    await NeuralVoice.shared.release()
    await ArjunVoice.shared.release()
    defer {
      NotificationCenter.default.removeObserver(watch)
      UIApplication.shared.isIdleTimerDisabled = wasAwake
      NeuralVoice.shared.prepare()
      GujaratiPack.shared.prepare()
    }
    return await withCheckedContinuation { cont in
      queue.async {
        cont.resume(returning: work { left.withLock { $0 } })
      }
    }
  }

  private nonisolated static func write(
    _ chunks: [String], path: String, shouldStop: () -> Bool
  ) -> (points: [String], tasks: [String])? {
    guard os_proc_available_memory() > neededMemory, let model = LocalModel(path: path) else { return nil }
    var points: [String] = []
    var tasks: [String] = []
    for chunk in chunks {
      guard let answer = model.answer(LocalNotes.prompt(transcript: chunk), longest: 400, shouldStop: shouldStop)
      else { return nil }
      let notes = LocalNotes.read(answer)
      points += notes.points
      tasks += notes.tasks
    }
    // Merge a group at a time until one short list is left.
    var rounds = 0
    while chunks.count > 1, points.count > 6, rounds < 4 {
      var shorter: [String] = []
      for start in stride(from: 0, to: points.count, by: 18) {
        let group = Array(points[start..<min(start + 18, points.count)])
        guard let answer = model.answer(LocalNotes.prompt(points: group, tasks: []), longest: 400, shouldStop: shouldStop)
        else { return nil }
        shorter += LocalNotes.read(answer).points.prefix(6)
      }
      guard !shorter.isEmpty, shorter.count < points.count else { break }
      points = shorter
      rounds += 1
    }
    return points.isEmpty ? nil : (points, RecapMerge.dedupe(tasks))
  }
}

extension Brain: URLSessionDownloadDelegate {
  nonisolated func urlSession(
    _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
  ) {
    let part = min(1, Double(totalBytesWritten) / Double(Self.bytes))
    Task { @MainActor in
      // A whole percent at a time: more would redraw the screen for nothing.
      if case .downloading(let shown) = self.state, Int(shown * 100) == Int(part * 100) { return }
      self.state = .downloading(part)
    }
  }

  nonisolated func urlSession(
    _ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL
  ) {
    // The file is deleted when this returns, so it is moved here and checked after.
    let code = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
    var moved = false
    if code == 200 || code == 206, let folder = Self.folder, let unchecked = Self.unchecked {
      try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try? FileManager.default.removeItem(at: unchecked)
      moved = (try? FileManager.default.moveItem(at: location, to: unchecked)) != nil
    }
    let saved = moved
    Task { @MainActor in
      if saved { self.check() } else { self.state = .failed("The download failed. Try again") }
    }
  }

  nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    guard let error else { return }
    let data = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data
    Task { @MainActor in
      self.resumeData = data
      self.state = .failed("The download stopped. Tap to continue")
    }
  }
}
