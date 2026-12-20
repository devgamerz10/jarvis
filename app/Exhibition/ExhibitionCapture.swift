// The state behind one card being scanned at an exhibition: the photo, the
// reading, which runs in the background, and what the person types meanwhile.

import Combine
import Foundation
import JarvisCore
import UIKit

enum FollowUpPick: Equatable {
  case none, tomorrow, monday, date
}

@MainActor
final class ExhibitionCapture: ObservableObject {
  @Published private(set) var photo: UIImage?
  @Published private(set) var isReading = false
  /// True when the photo was read but no text was found in it.
  @Published private(set) var readNothing = false
  @Published var form = CardForm()
  @Published var note = ""
  @Published var pick: FollowUpPick = .none
  @Published var pickedDay = Date()

  private var reading: Task<Void, Never>?

  /// A photo is on screen, being read or read.
  var hasCard: Bool { photo != nil }

  var canSave: Bool { !form.fields.isEmpty }

  var choice: FollowUpChoice {
    switch pick {
    case .none: return .none
    case .tomorrow: return .tomorrow
    case .monday: return .monday
    case .date: return .day(pickedDay)
    }
  }

  /// Shows the photo straight away and reads it behind the screen. Whatever was
  /// typed while reading is kept; the reading only fills what is still empty.
  func use(_ picked: UIImage) {
    reading?.cancel()
    photo = picked
    isReading = true
    readNothing = false
    reading = Task { [weak self] in
      let upright = await Task.detached(priority: .userInitiated) { PhotoPrep.upright(picked) }.value
      guard !Task.isCancelled, let self else { return }
      self.photo = upright
      let lines = await TextReader.lines(in: upright, mergingRows: false)
      guard !Task.isCancelled else { return }
      let read = CardForm(await CardSorter.fields(from: lines))
      guard !Task.isCancelled else { return }
      self.merge(read)
      self.readNothing = lines.isEmpty
      self.isReading = false
    }
  }

  /// Ready for the next card.
  func reset() {
    reading?.cancel()
    reading = nil
    photo = nil
    isReading = false
    readNothing = false
    form = CardForm()
    note = ""
    pick = .none
    pickedDay = Date()
  }

  func photoData() -> Data? {
    guard let photo else { return nil }
    let data = PhotoPrep.jpeg(photo)
    return data.isEmpty ? nil : data
  }

  private func merge(_ read: CardForm) {
    if form.name.isEmpty { form.name = read.name }
    if form.company.isEmpty { form.company = read.company }
    if form.title.isEmpty { form.title = read.title }
    if form.phone.isEmpty { form.phone = read.phone }
    if form.email.isEmpty { form.email = read.email }
    if form.website.isEmpty { form.website = read.website }
    if form.address.isEmpty { form.address = read.address }
  }
}
