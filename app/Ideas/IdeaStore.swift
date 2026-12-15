// The idea inbox: ideas spoken or typed, kept until they are done, and exported
// as a markdown checklist through the share sheet.

import Combine
import Foundation
import JarvisCore

@MainActor
final class IdeaStore: ObservableObject {
  @Published private(set) var ideas: [Idea] = []

  private let file = JSONFile<Idea>(name: "ideas")

  init() {
    ideas = file.load()
  }

  var openCount: Int { ideas.filter { !$0.done }.count }

  /// Applies a spoken idea (the text `IdeaCommand.parse` returned) and gives back the sentence to speak.
  func handle(_ text: String, now: Date) -> String {
    add(text, now: now)
    return IdeaPhrases.saved(openCount: openCount)
  }

  func add(_ text: String, now: Date = Date()) {
    let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !clean.isEmpty else { return }
    commit(ideas + [Idea(text: clean, createdAt: now)])
  }

  func toggleDone(_ id: UUID) {
    guard let index = ideas.firstIndex(where: { $0.id == id }) else { return }
    var next = ideas
    next[index].done.toggle()
    commit(next)
  }

  func delete(_ id: UUID) {
    guard ideas.contains(where: { $0.id == id }) else { return }
    commit(ideas.filter { $0.id != id })
  }

  /// Changes the wording. An empty text is ignored.
  func edit(_ id: UUID, text: String) {
    let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !clean.isEmpty, let index = ideas.firstIndex(where: { $0.id == id }) else { return }
    var next = ideas
    next[index].text = clean
    commit(next)
  }

  /// Writes the checklist into the temporary folder and returns its address, for ShareLink.
  /// Nil when there is nothing to share or the file cannot be written.
  func exportFile(now: Date) -> URL? {
    guard !ideas.isEmpty else { return nil }
    let calendar = Calendar.current
    let name = IdeaExport.fileName(now: now, calendar: calendar)
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
    let text = IdeaExport.markdown(ideas, now: now, calendar: calendar)
    do {
      try text.write(to: url, atomically: true, encoding: .utf8)
      return url
    } catch {
      return nil
    }
  }

  private func commit(_ next: [Idea]) {
    ideas = next
    file.save(next)
  }
}
