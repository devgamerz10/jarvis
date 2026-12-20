// The editable result for each kind of capture, each one glass panel.

import JarvisCore
import SwiftUI

/// A business card: name, company, role, phone, email, website, address.
struct CardPanel: View {
  @Binding var form: CardForm

  var body: some View {
    VStack(spacing: 0) {
      CaptureRow(label: "Name") {
        CaptureTextField(label: "Name", text: $form.name, content: .name)
      }
      CaptureDivider()
      CaptureRow(label: "Company") {
        CaptureTextField(label: "Company", text: $form.company, content: .organizationName)
      }
      CaptureDivider()
      CaptureRow(label: "Role") {
        CaptureTextField(label: "Role", text: $form.title, content: .jobTitle, capitalization: .sentences)
      }
      CaptureDivider()
      CaptureRow(label: "Phone") {
        CaptureTextField(label: "Phone", text: $form.phone, keyboard: .numbersAndPunctuation, content: .telephoneNumber, capitalization: .never)
      }
      CaptureDivider()
      CaptureRow(label: "Email") {
        CaptureTextField(label: "Email", text: $form.email, keyboard: .emailAddress, content: .emailAddress, capitalization: .never)
      }
      CaptureDivider()
      CaptureRow(label: "Website") {
        CaptureTextField(label: "Website", text: $form.website, keyboard: .URL, content: .URL, capitalization: .never)
      }
      CaptureDivider()
      CaptureRow(label: "Address") {
        CaptureTextField(label: "Address", text: $form.address, content: .fullStreetAddress, capitalization: .words, wraps: true)
      }
    }
    .padding(.vertical, Theme.Space.x6)
    .padding(.horizontal, Theme.Space.x18)
    .glassPanel()
  }
}

/// A photo note: the text read from the photo, free to edit.
struct NotePanel: View {
  @Binding var text: String

  var body: some View {
    VStack(alignment: .leading, spacing: Theme.Space.x8) {
      Text("Text in the photo")
        .textRole(.label)
        .foregroundStyle(Theme.muted)
      TextField(
        "Note text",
        text: $text,
        prompt: Text("No text found. Add a line about this photo.").foregroundStyle(Theme.muted),
        axis: .vertical
      )
      .textRole(.body)
      .foregroundStyle(Theme.text)
      .lineLimit(3...14)
      .frame(minHeight: Theme.Size.touch, alignment: .topLeading)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, Theme.Space.x14)
    .padding(.horizontal, Theme.Space.x18)
    .glassPanel()
  }
}
