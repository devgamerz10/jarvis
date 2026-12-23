// Arjun: the Gujarati voice (ZONOS3-Mini, through MLX on the iPhone's graphics chip).
// He needs about 1.5 GB while he speaks and makes speech about as fast as he says it,
// so the sound is played as it is made. His files (1.2 GB) are the ones the phone test
// page downloads. Speaker uses the small Gujarati voice whenever he cannot speak.

import Foundation
import JarvisCore
import os
import UIKit
import Zonos3Core

final class ArjunVoice: @unchecked Sendable {
  static let shared = ArjunVoice()

  static let rate: Double = 44_100
  static let enabledKey = "arjunVoice"

  static var isEnabled: Bool {
    UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
  }

  /// Where the phone test page puts his files.
  static var folder: URL {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("phone-test/zonos", isDirectory: true)
  }

  static var filesPresent: Bool {
    ["lm/model.safetensors", "codec/model.safetensors", "config.json", "tokenizer.json"].allSatisfy {
      FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path)
    }
  }

  /// True when he may speak now. Not in the background: iOS closes an app that uses
  /// the graphics chip there. Not on a phone that is already too hot.
  @MainActor static var isUsable: Bool {
    isEnabled && filesPresent && UIApplication.shared.applicationState == .active
      && ProcessInfo.processInfo.thermalState != .critical
  }

  /// For the Status screen.
  @MainActor static var detail: String {
    if !filesPresent { return "Not on this iPhone yet. Get his files on the test page" }
    if !isEnabled { return "Off. The small Gujarati voice speaks" }
    return "Ready. Speaks all Gujarati while Jarvis is on screen"
  }

  /// What he needs free before loading: he held 1.5 GB at most in the phone test.
  private static let roomNeeded = 2_000_000_000

  private let queue = DispatchQueue(label: "jarvis.arjun", qos: .userInitiated)
  private var engine: PhoneVoice?  // touched on `queue` only
  private var speaker: [Float]?  // touched on `queue` only
  /// Goes up at every stop; a sentence made under an older number is abandoned.
  private let stops = OSAllocatedUnfairLock(initialState: 0)
  private var watch: NSObjectProtocol?

  private init() {
    // Leaving the screen: stop at once and give the memory back.
    watch = NotificationCenter.default.addObserver(
      forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil
    ) { [weak self] _ in
      self?.stop()
      self?.queue.async { self?.letGo() }
    }
  }

  /// Makes `text` as sound. `onChunk` and `done` are called on his own queue, in order;
  /// `done` hears whether any sound was made.
  func speak(_ text: String, onChunk: @escaping ([Float]) -> Void, done: @escaping (Bool) -> Void) {
    let turn = stops.withLock { $0 }
    queue.async { [self] in
      guard stops.withLock({ $0 }) == turn, let engine = loaded(), let speaker else { return done(false) }
      var heard = false
      do {
        _ = try engine.speak(Self.spoken(text), speaker: speaker, seed: 7) { chunk in
          guard stops.withLock({ $0 }) == turn else { return false }
          heard = true
          onChunk(chunk)
          return true
        }
      } catch {
        // A voice that broke is loaded afresh next time.
        letGo()
      }
      done(heard)
    }
  }

  /// Stops the sentence being made.
  func stop() { stops.withLock { $0 += 1 } }

  /// Gives his memory back; he loads again by himself the next time he speaks.
  func release() async {
    stop()
    await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
      queue.async { [self] in
        letGo()
        cont.resume()
      }
    }
  }

  // MARK: - On the queue

  private func loaded() -> PhoneVoice? {
    if let engine { return engine }
    guard Self.filesPresent, Int(os_proc_available_memory()) > Self.roomNeeded else { return nil }
    if speaker == nil { speaker = Self.readSpeaker() }
    guard speaker != nil else { return nil }
    engine = try? PhoneVoice(directory: Self.folder)
    return engine
  }

  private func letGo() {
    guard engine != nil else { return }
    engine = nil
    PhoneVoice.clear()
  }

  /// What makes the voice Arjun's: 192 numbers, kept with the test clips.
  private static func readSpeaker() -> [Float]? {
    struct Clips: Decodable { let arjun: [Float] }
    guard let url = Bundle.main.url(forResource: "clips", withExtension: "json", subdirectory: "testclips"),
      let data = try? Data(contentsOf: url), let clips = try? JSONDecoder().decode(Clips.self, from: data),
      clips.arjun.count == 192
    else { return nil }
    return clips.arjun
  }

  /// The model reads text exactly as written, so numbers become Gujarati words
  /// ("10,000" is "દસ હજાર") and HDFC is one word.
  static func spoken(_ text: String) -> String {
    var result = ""
    var digits = ""
    func flush() {
      guard !digits.isEmpty else { return }
      // A number too long to be a count (a phone number) is left as it is.
      if digits.count <= 9, let number = Int(digits) {
        result += Gujarati.spokenNumber(number)
      } else {
        result += digits
      }
      digits = ""
    }
    let characters = Array(text)
    for (index, character) in characters.enumerated() {
      if let value = character.wholeNumberValue, character.isASCII || (0x0AE6...0x0AEF).contains(character.unicodeScalars.first!.value) {
        digits += String(value)
        continue
      }
      // The comma inside "10,000".
      if character == ",", !digits.isEmpty, index + 1 < characters.count, characters[index + 1].isNumber { continue }
      flush()
      result.append(character)
    }
    flush()
    return result
      .replacingOccurrences(of: "HDFC", with: "એચડીએફસી")
      .replacingOccurrences(of: "એચ ડી એફ સી", with: "એચડીએફસી")
  }
}
