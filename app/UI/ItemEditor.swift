// Edit one item by hand: its title, and for reminders and meetings the date and
// time with the system pickers. Opens as a sheet from Today and Notes.

import JarvisCore
import SwiftUI

struct ItemEditor: View {
  let onSave: (Item) -> Void
  let onDelete: () -> Void

  @State private var draft: Item
  @State private var askDelete = false
  @FocusState private var titleFocused: Bool
  @Environment(\.dismiss) private var dismiss

  init(item: Item, onSave: @escaping (Item) -> Void, onDelete: @escaping () -> Void) {
    self.onSave = onSave
    self.onDelete = onDelete
    _draft = State(initialValue: item)
  }

  private var kindName: String {
    switch draft.kind {
    case .reminder: return "Reminder"
    case .meeting: return "Meeting"
    case .note: return "Note"
    }
  }

  private var trimmedTitle: String {
    draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private var due: Binding<Date> {
    Binding(
      get: { draft.due ?? Date() },
      set: { draft.due = $0 })
  }

  private var leadChoices: [Int] {
    Array(Set([0, 5, 10, 15, 30, draft.leadMinutes])).sorted()
  }

  private static func leadText(_ minutes: Int) -> String {
    minutes == 0 ? "At the start" : "\(minutes) min before"
  }

  var body: some View {
    NavigationStack {
      Form {
        Section("Title") {
          TextField("Title", text: $draft.title, axis: .vertical)
            .focused($titleFocused)
        }
        if draft.due != nil {
          Section("When") {
            DatePicker("Date", selection: due, displayedComponents: .date)
            DatePicker("Time", selection: due, displayedComponents: .hourAndMinute)
            if let rule = draft.repeatRule {
              LabeledContent("Repeats", value: Format.capitalized(Format.repeatWords(rule)))
            }
          }
        }
        if draft.kind == .meeting {
          Section {
            Picker("Alert", selection: $draft.leadMinutes) {
              ForEach(leadChoices, id: \.self) { minutes in
                Text(verbatim: Self.leadText(minutes)).tag(minutes)
              }
            }
          }
        }
        Section {
          Button("Delete", role: .destructive) { askDelete = true }
        }
      }
      .scrollContentBackground(.hidden)
      .background(Theme.ground)
      .navigationTitle(kindName)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") {
            var saved = draft
            saved.title = trimmedTitle
            onSave(saved)
            dismiss()
          }
          .disabled(trimmedTitle.isEmpty)
        }
        ToolbarItemGroup(placement: .keyboard) {
          Spacer()
          Button("Done") { titleFocused = false }
        }
      }
      .alert("Delete this \(kindName.lowercased())?", isPresented: $askDelete) {
        Button("Delete", role: .destructive) {
          onDelete()
          dismiss()
        }
        Button("Cancel", role: .cancel) {}
      } message: {
        Text("This cannot be undone.")
      }
    }
    .tint(Theme.accent)
    .presentationDetents([.medium, .large])
    .preferredColorScheme(.dark)
  }
}
