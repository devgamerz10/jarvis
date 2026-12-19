// Add or edit a client by hand: name, company, phone, email and address with the
// system fields and keyboards. Opens as a sheet from Clients and the brief.

import JarvisCore
import SwiftUI

/// The typed-in fields of a client.
struct ClientDraft {
  var name = ""
  var company = ""
  var phone = ""
  var email = ""
  var address = ""

  init() {}

  init(_ client: Client) {
    name = client.name
    company = client.company ?? ""
    phone = client.phone ?? ""
    email = client.email ?? ""
    address = client.address ?? ""
  }

  var trimmedName: String {
    name.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}

struct ClientEditor: View {
  let title: String
  let onSave: (ClientDraft) -> Void
  /// Set when editing a saved client: shows the Delete button.
  var onDelete: (() -> Void)?

  @State private var draft: ClientDraft
  @State private var confirmingDelete = false
  @Environment(\.dismiss) private var dismiss

  init(
    title: String, draft: ClientDraft, onDelete: (() -> Void)? = nil, onSave: @escaping (ClientDraft) -> Void
  ) {
    self.title = title
    self.onSave = onSave
    self.onDelete = onDelete
    _draft = State(initialValue: draft)
  }

  var body: some View {
    NavigationStack {
      Form {
        Section("Name") {
          TextField("Name", text: $draft.name)
            .textContentType(.name)
            .textInputAutocapitalization(.words)
        }
        Section("Company") {
          TextField("Company", text: $draft.company)
            .textContentType(.organizationName)
            .textInputAutocapitalization(.words)
        }
        Section("Contact") {
          TextField("Phone", text: $draft.phone)
            .textContentType(.telephoneNumber)
            .keyboardType(.phonePad)
          TextField("Email", text: $draft.email)
            .textContentType(.emailAddress)
            .keyboardType(.emailAddress)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
        }
        Section("Address") {
          TextField("Address", text: $draft.address, axis: .vertical)
            .textContentType(.fullStreetAddress)
            .textInputAutocapitalization(.words)
        }
        if onDelete != nil {
          Section {
            Button("Delete client", role: .destructive) { confirmingDelete = true }
          } footer: {
            Text("This also deletes the notes kept about them.")
          }
        }
      }
      .alert("Delete this client?", isPresented: $confirmingDelete) {
        Button("Delete", role: .destructive) {
          onDelete?()
          dismiss()
        }
        Button("Cancel", role: .cancel) {}
      }
      .scrollContentBackground(.hidden)
      .scrollDismissesKeyboard(.interactively)
      .background(Theme.ground)
      .navigationTitle(title)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") {
            onSave(draft)
            dismiss()
          }
          .disabled(draft.trimmedName.isEmpty)
        }
      }
    }
    .tint(Theme.accent)
    .presentationDetents([.medium, .large])
    .preferredColorScheme(.dark)
  }
}
