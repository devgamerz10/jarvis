// Scanned business cards, kept as cards and not as clients: most come from
// booths and visits. A card becomes a client only when asked to.

import Combine
import Foundation
import JarvisCore
import UIKit

struct SavedCard: Codable, Equatable, Identifiable {
  var id = UUID()
  var fields: CardFields
  var scannedAt: Date

  /// The person, else the company, else "Card".
  var heading: String { fields.name ?? fields.company ?? "Card" }

  /// The company and role under the heading; empty when the heading is all there is.
  var detail: String {
    var parts: [String] = []
    if let title = fields.title { parts.append(title) }
    if let company = fields.company, fields.name != nil { parts.append(company) }
    return parts.joined(separator: ", ")
  }
}

@MainActor
final class CardStore: ObservableObject {
  @Published private(set) var cards: [SavedCard] = []

  private let file = JSONFile<SavedCard>(name: "cards")
  private let folder: URL

  init() {
    let base =
      FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    folder = base.appendingPathComponent("cards", isDirectory: true)
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    // Cards saved before the details were tidied: capitals and a stray symbol are put right.
    cards = file.load().map { card in
      var card = card
      card.fields = card.fields.tidied(lines: [])
      return card
    }
  }

  /// Newest first.
  var newestFirst: [SavedCard] { cards.sorted { $0.scannedAt > $1.scannedAt } }

  /// Returns the new card's id, for callers that point at it (Exhibition mode).
  @discardableResult
  func add(_ fields: CardFields, photo: Data?, back: Data? = nil, now: Date = Date()) -> UUID {
    let card = SavedCard(fields: fields, scannedAt: now)
    if let photo, !photo.isEmpty {
      try? photo.write(to: photoURL(card.id), options: .atomic)
    }
    if let back, !back.isEmpty {
      try? back.write(to: backURL(card.id), options: .atomic)
    }
    commit(cards + [card])
    return card.id
  }

  func delete(_ id: UUID) {
    try? FileManager.default.removeItem(at: photoURL(id))
    try? FileManager.default.removeItem(at: backURL(id))
    commit(cards.filter { $0.id != id })
  }

  /// The photo taken of the card, when one was kept.
  func photo(_ id: UUID) -> UIImage? {
    UIImage(contentsOfFile: photoURL(id).path)
  }

  /// The photo of the card's back, when one was taken.
  func backPhoto(_ id: UUID) -> UIImage? {
    UIImage(contentsOfFile: backURL(id).path)
  }

  private func backURL(_ id: UUID) -> URL {
    folder.appendingPathComponent(id.uuidString + "-back.jpg")
  }

  private func photoURL(_ id: UUID) -> URL {
    folder.appendingPathComponent(id.uuidString + ".jpg")
  }

  private func commit(_ next: [SavedCard]) {
    cards = next
    file.save(next)
  }
}
