// Exhibitions: a trade-fair visit with the cards scanned at it, each with a
// note and a follow-up day. Kept in Application Support. The cards themselves
// live in CardStore and never become clients from here.

import Combine
import Foundation
import JarvisCore

@MainActor
final class ExhibitionStore: ObservableObject {
  @Published private(set) var exhibitions: [Exhibition] = []

  private let file = JSONFile<Exhibition>(name: "exhibitions")

  init() {
    exhibitions = file.load()
  }

  /// The one still open, so it is waiting when the app is opened again.
  var active: Exhibition? { exhibitions.first { $0.endedAt == nil } }

  /// Finished ones, newest first.
  var past: [Exhibition] {
    exhibitions.filter { $0.endedAt != nil }.sorted { $0.startedAt > $1.startedAt }
  }

  func exhibition(_ id: UUID) -> Exhibition? {
    exhibitions.first { $0.id == id }
  }

  /// Opens a new exhibition; one that is still open is returned instead of a second.
  @discardableResult
  func start(name: String, now: Date = Date()) -> Exhibition {
    if let active { return active }
    let show = Exhibition(name: ExhibitionRules.name(name, now: now, calendar: .current), startedAt: now)
    commit(exhibitions + [show])
    return show
  }

  func add(_ entry: ExhibitionEntry, to id: UUID) {
    change(id) { $0.entries.append(entry) }
  }

  /// Closes it. One with nobody in it is dropped, so empty visits do not pile up.
  func finish(_ id: UUID, now: Date = Date()) {
    guard let show = exhibition(id) else { return }
    if show.entries.isEmpty {
      delete(id)
    } else {
      change(id) { $0.endedAt = now }
    }
  }

  func markReminded(entry entryID: UUID, reminder reminderID: UUID, in id: UUID) {
    change(id) { show in
      guard let index = show.entries.firstIndex(where: { $0.id == entryID }) else { return }
      show.entries[index].reminderID = reminderID
    }
  }

  func delete(_ id: UUID) {
    commit(exhibitions.filter { $0.id != id })
  }

  private func change(_ id: UUID, _ edit: (inout Exhibition) -> Void) {
    guard let index = exhibitions.firstIndex(where: { $0.id == id }) else { return }
    var next = exhibitions
    edit(&next[index])
    commit(next)
  }

  private func commit(_ next: [Exhibition]) {
    exhibitions = next
    file.save(next)
  }
}
