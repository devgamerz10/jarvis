// The words he has corrected, kept in word-fixes.json and put right in every later
// command and meeting. The rules are in JarvisCore (WordFixes).

import Combine
import Foundation
import JarvisCore

@MainActor
final class WordFixStore: ObservableObject {
  static let shared = WordFixStore()

  @Published private(set) var fixes: [WordFix]
  private let file = JSONFile<WordFix>(name: "word-fixes")

  private init() {
    fixes = file.load()
  }

  func apply(_ text: String) -> String {
    WordFixes.apply(fixes, to: text)
  }

  func learn(_ heard: String, meant: String) {
    commit(WordFixes.learned(heard, meant: meant, at: Date(), into: fixes))
  }

  func forget(_ fix: WordFix) {
    commit(fixes.filter { $0.id != fix.id })
  }

  private func commit(_ next: [WordFix]) {
    guard next != fixes else { return }
    fixes = next
    file.save(next)
  }
}
