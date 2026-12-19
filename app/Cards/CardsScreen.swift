// Cards: every business card scanned, newest first, with its photo. Tap one to
// see the details, call, write or open the address. Swipe left to delete.

import JarvisCore
import SwiftUI

struct CardsScreen: View {
  @ObservedObject var store: CardStore
  let onScan: () -> Void
  /// Makes the card's person a client; returns the sentence to show.
  let onMakeClient: (SavedCard) -> String

  @State private var opened: SavedCard?

  var body: some View {
    TimelineView(.everyMinute) { context in
      content(now: context.date)
    }
    .background(Backdrop(layout: .notes))
    .sheet(item: $opened) { card in
      CardDetail(
        card: card, photo: store.photo(card.id), back: store.backPhoto(card.id),
        onMakeClient: { onMakeClient(card) },
        onDelete: { store.delete(card.id) })
    }
  }

  private func content(now: Date) -> some View {
    let cards = store.newestFirst
    return List {
      HStack(spacing: Theme.Space.x8) {
        Text("Cards")
          .textRole(.title)
          .foregroundStyle(Theme.text)
          .accessibilityAddTraits(.isHeader)
        Spacer(minLength: Theme.Space.x8)
        GlassChip(text: cards.count == 1 ? "1 card" : "\(cards.count) cards")
      }
      .padding(.top, Theme.Space.x12)
      .bareRow(below: Theme.Space.x16)

      Button(action: onScan) {
        CaptureButtonLabel(title: "Scan a card", symbol: "camera", isMain: true)
      }
      .buttonStyle(PressStyle())
      .bareRow(below: Theme.Space.x16)

      if cards.isEmpty {
        Text("No cards yet. Scan one and it stays here with its photo. Cards are not added to Clients unless you ask.")
          .textRole(.body)
          .foregroundStyle(Theme.soft)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.vertical, Theme.Space.x16)
          .padding(.horizontal, Theme.Space.x18)
          .glassPanel()
          .bareRow(below: Theme.Space.x16)
      }

      ForEach(cards) { card in
        Button { opened = card } label: {
          CardRow(card: card, photo: store.photo(card.id), now: now)
        }
        .buttonStyle(PressStyle())
        .bareRow(below: Theme.Space.x12)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
          Button(role: .destructive) { store.delete(card.id) } label: {
            Label("Delete", systemImage: "trash")
          }
        }
        .accessibilityHint("Opens the card. Swipe left to delete.")
      }
    }
    .bareList()
  }
}

private struct CardRow: View {
  let card: SavedCard
  let photo: UIImage?
  let now: Date

  var body: some View {
    HStack(spacing: Theme.Space.x12) {
      CardThumb(photo: photo)
      VStack(alignment: .leading, spacing: Theme.Space.x4) {
        Text(card.heading)
          .textRole(.rowTitle)
          .foregroundStyle(Theme.text)
          .lineLimit(1)
        if !card.detail.isEmpty {
          Text(card.detail)
            .textRole(.meta)
            .foregroundStyle(Theme.soft)
            .lineLimit(1)
        }
        Text("Scanned " + Format.day(card.scannedAt, now: now))
          .textRole(.meta)
          .foregroundStyle(Theme.muted)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(Theme.Space.x12)
    .glassPanel()
    .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
    .accessibilityElement(children: .combine)
  }
}

private struct CardThumb: View {
  let photo: UIImage?

  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: Theme.Radius.inner, style: .continuous)
        .fill(Theme.Glass.flat)
      if let photo {
        Image(uiImage: photo)
          .resizable()
          .scaledToFill()
      } else {
        Image(systemName: "person.text.rectangle")
          .font(.system(size: Theme.Size.controlIcon, weight: .medium))
          .foregroundStyle(Theme.muted)
      }
    }
    .frame(width: 80, height: 52)
    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.inner, style: .continuous))
    .accessibilityHidden(true)
  }
}

/// One card: its photo, every detail read from it, and what can be done with it.
private struct ZoomedPhoto: Identifiable {
  let id = UUID()
  let image: UIImage
}

/// One side of the card in a card-shaped frame, filled from the middle of the
/// photo, where the card is. The whole photo opens on a tap.
private struct CardPhoto: View {
  let image: UIImage
  let label: String
  let onOpen: () -> Void

  var body: some View {
    Button(action: onOpen) {
      Color.clear
        .aspectRatio(1.6, contentMode: .fit)
        .overlay(
          Image(uiImage: image)
            .resizable()
            .scaledToFill())
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay(alignment: .bottomLeading) {
          Text(label)
            .textRole(.meta)
            .foregroundStyle(Theme.text)
            .padding(.horizontal, Theme.Space.x8)
            .padding(.vertical, Theme.Space.x4)
            .background(Capsule().fill(Color.black.opacity(0.55)))
            .padding(Theme.Space.x8)
        }
        .contentShape(Rectangle())
    }
    .buttonStyle(PressStyle())
    .accessibilityLabel("\(label) of the card. Opens the whole photo.")
  }
}

private struct CardDetail: View {
  let card: SavedCard
  let photo: UIImage?
  let back: UIImage?
  let onMakeClient: () -> String
  let onDelete: () -> Void

  @State private var clientLine: String?
  @State private var zoomed: ZoomedPhoto?
  @State private var contactLine: String?
  @State private var savingContact = false
  @State private var contactProblem: String?
  @State private var confirmingDelete = false
  @Environment(\.dismiss) private var dismiss

  private var lines: [ClientContactLine] {
    var lines: [ClientContactLine] = []
    for (index, phone) in card.fields.phones.enumerated() {
      let dialable = phone.filter { ($0.isASCII && $0.isNumber) || $0 == "+" }
      lines.append(ClientContactLine(
        id: "phone\(index)", icon: "phone.fill", value: phone, action: "Call",
        url: dialable.isEmpty ? nil : URL(string: "tel:" + dialable)))
    }
    for (index, email) in card.fields.emails.enumerated() {
      lines.append(ClientContactLine(
        id: "email\(index)", icon: "envelope.fill", value: email, action: "Write",
        url: URL(string: "mailto:" + email)))
    }
    if let site = card.fields.website {
      let link = site.lowercased().hasPrefix("http") ? site : "https://" + site
      lines.append(ClientContactLine(id: "site", icon: "globe", value: site, action: "Open", url: URL(string: link)))
    }
    if let place = card.fields.address {
      var maps = URLComponents(string: "https://maps.apple.com/")
      maps?.queryItems = [URLQueryItem(name: "q", value: place)]
      lines.append(ClientContactLine(
        id: "address", icon: "mappin.and.ellipse", value: place, action: "Map", url: maps?.url))
    }
    return lines
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Theme.Space.x16) {
        if photo != nil || back != nil {
          // Card-shaped frames side by side; a tap shows the whole photo.
          HStack(spacing: Theme.Space.x10) {
            if let photo { CardPhoto(image: photo, label: "Front") { zoomed = ZoomedPhoto(image: photo) } }
            if let back { CardPhoto(image: back, label: "Back") { zoomed = ZoomedPhoto(image: back) } }
          }
        }
        VStack(alignment: .leading, spacing: Theme.Space.x4) {
          Text(card.heading)
            .textRole(.title)
            .foregroundStyle(Theme.text)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
          if !card.detail.isEmpty {
            Text(card.detail)
              .textRole(.label)
              .foregroundStyle(Theme.soft)
          }
        }
        if !lines.isEmpty {
          VStack(spacing: 0) {
            ForEach(lines) { line in
              ClientContactRow(line: line)
            }
          }
          .padding(.vertical, Theme.Space.x6)
          .glassPanel()
        }
        if let contactLine {
          Text(contactLine)
            .textRole(.body)
            .foregroundStyle(Theme.good)
        } else {
          Button {
            savingContact = true
            Task {
              let answer = await ContactSaver.save(card.fields)
              savingContact = false
              // Only success replaces the button; after a problem it stays to try again.
              if answer.hasPrefix("Saved") {
                contactLine = answer
                contactProblem = nil
              } else {
                contactProblem = answer
              }
            }
          } label: {
            CaptureButtonLabel(
              title: "Save to iPhone contacts", symbol: "person.crop.circle.badge.plus", isMain: true,
              isEnabled: !savingContact)
          }
          .buttonStyle(PressStyle())
          .disabled(savingContact)
          if let contactProblem {
            Text(contactProblem)
              .textRole(.label)
              .foregroundStyle(Theme.warning)
          }
        }
        if let clientLine {
          Text(clientLine)
            .textRole(.body)
            .foregroundStyle(Theme.good)
        } else {
          Button { clientLine = onMakeClient() } label: {
            CaptureButtonLabel(title: "Add to Clients", symbol: "person.badge.plus", isMain: false)
          }
          .buttonStyle(PressStyle())
        }
        Button(role: .destructive) {
          confirmingDelete = true
        } label: {
          CaptureButtonLabel(title: "Delete card", symbol: "trash", isMain: false)
        }
        .buttonStyle(PressStyle())
      }
      .padding(Theme.Space.gutter)
      .padding(.top, Theme.Space.x16)
    }
    .background(Theme.ground)
    .presentationDragIndicator(.visible)
    .alert("Delete this card?", isPresented: $confirmingDelete) {
      Button("Delete", role: .destructive) {
        onDelete()
        dismiss()
      }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("The details and both photos are removed from this phone.")
    }
    .sheet(item: $zoomed) { photo in
      Image(uiImage: photo.image)
        .resizable()
        .scaledToFit()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .presentationDragIndicator(.visible)
        .accessibilityLabel("The whole photo of the card")
    }
  }
}
