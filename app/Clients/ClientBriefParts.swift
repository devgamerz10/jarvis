// Pieces of the client brief: the header, the contact rows, the play button,
// the add-note field and the note rows.

import JarvisCore
import SwiftUI

/// The client's name, then their company and when they were added.
struct ClientBriefHeader: View {
  let client: Client
  let now: Date

  private var subtitle: String {
    var parts: [String] = []
    if let company = client.company { parts.append(company) }
    parts.append("Added " + Format.day(client.createdAt, now: now))
    return parts.joined(separator: ", ")
  }

  var body: some View {
    VStack(alignment: .leading, spacing: Theme.Space.x4) {
      Text(client.name)
        .textRole(.title)
        .foregroundStyle(Theme.text)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityAddTraits(.isHeader)
      Text(subtitle)
        .textRole(.label)
        .foregroundStyle(Theme.soft)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// One way to reach the client.
struct ClientContactLine: Identifiable {
  let id: String
  let icon: String
  let value: String
  let action: String      // "Call", "Write", "Map"
  let url: URL?

  static func lines(for client: Client) -> [ClientContactLine] {
    var lines: [ClientContactLine] = []
    if let phone = client.phone {
      let dialable = phone.filter { ($0.isASCII && $0.isNumber) || $0 == "+" }
      lines.append(ClientContactLine(
        id: "phone", icon: "phone.fill", value: phone, action: "Call",
        url: dialable.isEmpty ? nil : URL(string: "tel:" + dialable)))
    }
    if let email = client.email {
      let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
      lines.append(ClientContactLine(
        id: "email", icon: "envelope.fill", value: address, action: "Write",
        url: URL(string: "mailto:" + address)))
    }
    if let place = client.address {
      var maps = URLComponents(string: "https://maps.apple.com/")
      maps?.queryItems = [URLQueryItem(name: "q", value: place)]
      lines.append(ClientContactLine(
        id: "address", icon: "mappin.and.ellipse", value: place, action: "Map", url: maps?.url))
    }
    return lines
  }
}

/// A phone number, email or address; tapping it calls, opens Mail or opens Maps.
struct ClientContactRow: View {
  let line: ClientContactLine

  var body: some View {
    if let url = line.url {
      Link(destination: url) { label }
        .buttonStyle(PressStyle())
        .accessibilityLabel("\(line.action) \(line.value)")
    } else {
      label
    }
  }

  private var label: some View {
    HStack(spacing: Theme.Space.x12) {
      Image(systemName: line.icon)
        .font(.system(size: Theme.Size.controlIcon, weight: .medium))
        .foregroundStyle(Theme.accent)
        .frame(width: Theme.Size.touch, height: Theme.Size.touch)
        .background(Circle().fill(Theme.Glass.flat))
        .accessibilityHidden(true)
      Text(line.value)
        .textRole(.rowTitle)
        .foregroundStyle(Theme.text)
        // A long email or link shrinks a little, then wraps: it is never cut in the middle.
        .lineLimit(line.id == "address" ? 3 : 2)
        .minimumScaleFactor(line.id == "address" ? 1 : 0.8)
        .truncationMode(.tail)
      Spacer(minLength: Theme.Space.x8)
      if line.url != nil {
        Text(line.action)
          .textRole(.status)
          .foregroundStyle(Theme.accent)
          .fixedSize()
      }
    }
    .padding(.vertical, Theme.Space.x8)
    .padding(.horizontal, Theme.Space.x14)
    .contentShape(Rectangle())
  }
}

/// The accent button that reads the brief aloud.
struct ClientPlayButton: View {
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: Theme.Space.x8) {
        Image(systemName: "speaker.wave.2.fill")
          .font(.system(size: Theme.Size.controlIcon, weight: .semibold))
          .accessibilityHidden(true)
        Text("Play this brief")
          .textRole(.button)
      }
      .foregroundStyle(Theme.onAccent)
      .frame(maxWidth: .infinity, minHeight: Theme.Size.control)
      .background(
        RoundedRectangle(cornerRadius: Theme.Radius.inner, style: .continuous)
          .fill(Theme.accent))
      .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.inner, style: .continuous))
    }
    .buttonStyle(PressStyle())
  }
}

/// The field at the top of the notes card. Return or the arrow saves.
struct ClientNoteField: View {
  @Binding var text: String
  let onSave: () -> Void

  private var isEmpty: Bool {
    text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  var body: some View {
    HStack(spacing: Theme.Space.x8) {
      TextField(
        "Add a note",
        text: $text,
        prompt: Text("Add a note").foregroundStyle(Theme.muted))
        .textRole(.body)
        .foregroundStyle(Theme.text)
        .submitLabel(.done)
        .onSubmit(onSave)
      Button(action: onSave) {
        Image(systemName: "arrow.up.circle.fill")
          .font(.system(size: Theme.Size.talkIcon, weight: .regular))
          .foregroundStyle(isEmpty ? Theme.muted : Theme.accent)
          .frame(width: Theme.Size.touch, height: Theme.Size.touch)
          .contentShape(Rectangle())
      }
      .buttonStyle(PressStyle())
      .disabled(isEmpty)
      .accessibilityLabel("Save note")
    }
    .padding(.leading, Theme.Space.x14)
    .background(Capsule(style: .continuous).fill(Theme.Glass.flat))
    .padding(.horizontal, Theme.Space.x14)
    .padding(.vertical, Theme.Space.x8)
  }
}

/// One note: the text, and the day it was noted.
struct ClientNoteRow: View {
  let note: ClientNote
  let now: Date

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: Theme.Space.x12) {
      Text(Format.capitalized(note.text))
        .textRole(.body)
        .foregroundStyle(Theme.text)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
      Text(Format.capitalized(Format.day(note.createdAt, now: now)))
        .textRole(.status)
        .foregroundStyle(Theme.soft)
        .fixedSize()
    }
    .padding(.vertical, Theme.Space.x12)
    .padding(.horizontal, Theme.Space.x18)
    .accessibilityElement(children: .combine)
  }
}
