import Combine
import Foundation
import JarvisCore

@MainActor
final class ItemStore: ObservableObject {
  @Published private(set) var items: [Item] = []
  var onChange: (([Item]) -> Void)?

  /// The last change made, so "cancel that" can undo it once.
  private var lastChange: ItemChange?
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
    let loaded = load()
    items = Recurrence.rollForward(loaded, now: Date(), calendar: .current)
    if items != loaded { write() }
  }

  // MARK: - Changes

  func apply(_ outcome: Outcome) {
    switch outcome {
    case .save(let item):
      var next = items
      next.removeAll { $0.id == item.id }
      next.append(item)
      lastChange = .saved(item)
      commit(next)
    case .update(let item):
      update(item)
    case .remove(let item):
      remove(item.id)
    case .cancelLast:
      cancelLast()
    case .askBack, .choose, .answer, .refuse:
      break
    }
  }

  func update(_ item: Item) {
    guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
    let previous = items[index]
    var changed = item
    // A snooze belongs to the occurrence it was made for.
    if changed.due != previous.due || changed.doneAt != nil {
      changed.snoozedUntil = nil
    }
    var next = items
    next[index] = changed
    lastChange = .updated(previous: previous)
    commit(next)
  }

  /// Moves several items in one step, so one "cancel that" puts them all back.
  func move(_ changed: [Item]) {
    let previous = items.filter { item in changed.contains { $0.id == item.id } }
    guard !previous.isEmpty else { return }
    lastChange = .moved(previous: previous)
    commit(items.map { item in changed.first { $0.id == item.id } ?? item })
  }

  func remove(_ id: UUID) {
    guard let item = items.first(where: { $0.id == id }) else { return }
    lastChange = .removed(item)
    commit(items.filter { $0.id != id })
  }

  /// Undoes the last change once: a saved item is removed, an updated item gets its
  /// previous version back, a removed item is put back. False when there is nothing to undo.
  @discardableResult
  func cancelLast() -> Bool {
    guard let change = lastChange else { return false }
    lastChange = nil
    commit(change.reverted(in: items))
    return true
  }

  /// A repeating item moves on to its next occurrence; any other item is done.
  func markDone(_ id: UUID) {
    guard let index = items.firstIndex(where: { $0.id == id }) else { return }
    let previous = items[index]
    var item = previous
    item.doneAt = Date()
    item.snoozedUntil = nil
    var next = items
    next[index] = item
    lastChange = .updated(previous: previous)
    commit(next)  // rolls a repeating item forward
  }

  /// The current occurrence alerts again `minutes` from now. `due` is not moved.
  func snooze(_ id: UUID, minutes: Int) {
    guard let index = items.firstIndex(where: { $0.id == id }) else { return }
    let previous = items[index]
    var item = previous
    item.snoozedUntil = Date().addingTimeInterval(Double(minutes) * 60)
    item.doneAt = nil
    var next = items
    next[index] = item
    lastChange = .updated(previous: previous)
    commit(next)
  }

  /// Moves repeating items whose occurrence is done or more than 15 minutes past on to
  /// their next occurrence. Saves, but does not call `onChange`: the caller (the runtime's
  /// resync) schedules the alerts itself.
  func rollForward(now: Date) {
    let next = Recurrence.rollForward(items, now: now, calendar: .current)
    guard next != items else { return }
    items = next
    write()
  }

  // MARK: - Disk

  private func commit(_ next: [Item]) {
    items = Recurrence.rollForward(next, now: Date(), calendar: .current)
    write()
    onChange?(items)
  }

  private func encoder() -> JSONEncoder {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return encoder
  }

  private func write() {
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
