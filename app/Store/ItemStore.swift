import Combine
import Foundation
import JarvisCore

@MainActor
final class ItemStore: ObservableObject {
  @Published private(set) var items: [Item] = []
  private(set) var lastSavedID: UUID?
  var onChange: (([Item]) -> Void)?

  private let fileURL: URL

  init(fileURL: URL? = nil) {
    if let fileURL {
      self.fileURL = fileURL
    } else {
      let support =
        (try? FileManager.default.url(
          for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil,
          create: true)) ?? FileManager.default.temporaryDirectory
      self.fileURL = support.appendingPathComponent("items.json")
    }
    try? FileManager.default.createDirectory(
      at: self.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    items = load()
  }

  // MARK: - Changes

  func apply(_ outcome: Outcome) {
    switch outcome {
    case .save(let item):
      var next = items
      next.removeAll { $0.id == item.id }
      next.append(item)
      lastSavedID = item.id
      commit(next)
    case .update(let item):
      update(item)
    case .remove(let item):
      remove(item.id)
    case .askBack, .choose, .answer, .refuse:
      break
    }
  }

  func update(_ item: Item) {
    guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
    var next = items
    next[index] = item
    commit(next)
  }

  func remove(_ id: UUID) {
    guard items.contains(where: { $0.id == id }) else { return }
    if lastSavedID == id { lastSavedID = nil }
    commit(items.filter { $0.id != id })
  }

  /// Removes the item saved last, if it is still there.
  func cancelLast() {
    guard let id = lastSavedID else { return }
    lastSavedID = nil
    remove(id)
  }

  func markDone(_ id: UUID) {
    guard let index = items.firstIndex(where: { $0.id == id }) else { return }
    var item = items[index]
    if let rule = item.repeatRule, let due = item.due {
      item.due = rule.next(after: due, calendar: Calendar.current)
      item.doneAt = nil
    } else {
      item.doneAt = Date()
    }
    var next = items
    next[index] = item
    commit(next)
  }

  /// The alert (due minus lead) fires `minutes` from now.
  func snooze(_ id: UUID, minutes: Int) {
    guard let index = items.firstIndex(where: { $0.id == id }) else { return }
    var item = items[index]
    item.due = Date().addingTimeInterval(Double(minutes + item.leadMinutes) * 60)
    item.doneAt = nil
    var next = items
    next[index] = item
    commit(next)
  }

  // MARK: - Disk

  private func commit(_ next: [Item]) {
    items = next
    save()
    onChange?(next)
  }

  private func encoder() -> JSONEncoder {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return encoder
  }

  private func save() {
    do {
      let data = try encoder().encode(items)
      try data.write(to: fileURL, options: .atomic)
    } catch {
      print("ItemStore: save failed: \(error)")
    }
  }

  private func load() -> [Item] {
    guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
    do {
      let data = try Data(contentsOf: fileURL)
      let decoder = JSONDecoder()
      decoder.dateDecodingStrategy = .iso8601
      return try decoder.decode([Item].self, from: data)
    } catch {
      // Keep the unreadable file; never overwrite it.
      let stamp = Int(Date().timeIntervalSince1970)
      let backup = fileURL.deletingLastPathComponent()
        .appendingPathComponent("items.corrupt-\(stamp).json")
      try? FileManager.default.moveItem(at: fileURL, to: backup)
      return []
    }
  }
}
