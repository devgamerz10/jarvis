// The state behind CaptureScreen: the photo, the reading, and the editable
// fields for whichever of card, bill or photo note is being captured.

import Combine
import Foundation
import JarvisCore
import UIKit

/// A card's fields as editable text. Several phones or emails share one field, comma separated.
struct CardForm: Equatable {
  var name = ""
  var company = ""
  var title = ""
  var phone = ""
  var email = ""
  var website = ""
  var address = ""

  init() {}

  init(_ fields: CardFields) {
    name = fields.name ?? ""
    company = fields.company ?? ""
    title = fields.title ?? ""
    phone = fields.phones.joined(separator: ", ")
    email = fields.emails.joined(separator: ", ")
    website = fields.website ?? ""
    address = fields.address ?? ""
  }

  var fields: CardFields {
    CardFields(
      name: Self.optional(name),
      company: Self.optional(company),
      title: Self.optional(title),
      phones: Self.list(phone),
      emails: Self.list(email),
      website: Self.optional(website),
      address: Self.optional(address))
  }

  private static func optional(_ text: String) -> String? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }

  private static func list(_ text: String) -> [String] {
    text.split(separator: ",")
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
  }
}

/// A bill as editable values. The amount is typed rupees ("1,250.50").
struct BillForm: Equatable {
  var amount = ""
  var merchant = ""
  var date = Date()
  var isBusiness = false

  /// The typed amount in paise, read with the same rule as the bill itself.
  var paise: Int? { BillRules.amount(in: amount) }
}

@MainActor
final class CaptureModel: ObservableObject {
  enum Phase: Equatable {
    case waiting, reading, ready
  }

  let mode: CaptureCommand

  @Published private(set) var phase: Phase = .waiting
  @Published private(set) var photo: UIImage?
  /// True when the photo was read but no text was found in it.
  @Published private(set) var readNothing = false
  /// The photo of the card's back, once it was added.
  @Published private(set) var backPhoto: UIImage?
  @Published var card = CardForm()
  @Published var bill = BillForm()
  @Published var noteText = ""

  private var reading: Task<Void, Never>?

  init(mode: CaptureCommand) {
    self.mode = mode
  }

  /// Shows the photo straight away, then reads it.
  func use(_ picked: UIImage) {
    reading?.cancel()
    photo = picked
    phase = .reading
    readNothing = false
    let mergingRows = mode == .bill
    reading = Task { [weak self] in
      let upright = await Task.detached(priority: .userInitiated) { PhotoPrep.upright(picked) }.value
      guard !Task.isCancelled, let self else { return }
      self.photo = upright
      let lines = await TextReader.lines(in: upright, mergingRows: mergingRows)
      guard !Task.isCancelled else { return }
      await self.fill(from: lines)
    }
  }

  /// Reads the card's back and adds what the front did not have. What is already
  /// in the form, typed corrections included, stays.
  func useBack(_ picked: UIImage) {
    reading?.cancel()
    phase = .reading
    reading = Task { [weak self] in
      let upright = await Task.detached(priority: .userInitiated) { PhotoPrep.upright(picked) }.value
      guard !Task.isCancelled, let self else { return }
      let lines = await TextReader.lines(in: upright, mergingRows: false)
      guard !Task.isCancelled else { return }
      let back = await CardSorter.fields(from: lines)
      guard !Task.isCancelled else { return }
      self.backPhoto = upright
      self.card = CardForm(self.card.fields.adding(back: back))
      self.phase = .ready
    }
  }

  /// The back's photo as a JPEG.
  func backData() -> Data? {
    guard let backPhoto else { return nil }
    let data = PhotoPrep.jpeg(backPhoto)
    return data.isEmpty ? nil : data
  }

  /// Back to no photo, keeping nothing that was read.
  func clear() {
    reading?.cancel()
    reading = nil
    photo = nil
    backPhoto = nil
    phase = .waiting
    readNothing = false
    card = CardForm()
    bill = BillForm()
    noteText = ""
  }

  var canSave: Bool {
    guard phase == .ready else { return false }
    switch mode {
    case .card: return !card.fields.isEmpty
    case .bill: return (bill.paise ?? 0) > 0
    case .photoNote: return photo != nil
    }
  }

  /// The photo as a JPEG for a photo note.
  func photoData() -> Data? {
    guard let photo else { return nil }
    let data = PhotoPrep.jpeg(photo)
    return data.isEmpty ? nil : data
  }

  private func fill(from lines: [String]) async {
    switch mode {
    case .card:
      let fields = await CardSorter.fields(from: lines)
      guard !Task.isCancelled else { return }
      card = CardForm(fields)
    case .bill:
      let draft = BillReader.read(lines: lines, now: Date())
      bill.amount = draft.totalPaise.map { BillRules.rupees($0, symbol: false) } ?? ""
      bill.merchant = draft.merchant
      bill.date = draft.date
    case .photoNote:
      noteText = lines.joined(separator: "\n")
    }
    readNothing = lines.isEmpty
    phase = .ready
  }
}
