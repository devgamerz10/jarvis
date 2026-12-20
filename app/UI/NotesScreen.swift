// Notes: newest first, each a glass card. Swipe to delete, tap to edit.

import JarvisCore
import SwiftUI

struct NotesScreen: View {
  @ObservedObject var store: ItemStore
  let onPhotoNote: () -> Void

  @State private var editing: Item?
  @State private var pendingDelete: Item?

  var body: some View {
    TimelineView(.everyMinute) { context in
      content(now: context.date)
    }
    .background(Backdrop(layout: .notes))
    .sheet(item: $editing) { item in
      ItemEditor(
        item: item,
        onSave: { store.update($0) },
        onDelete: { store.remove(item.id) })
    }
    // A full swipe must not delete at once.
    .alert("Delete this note?", isPresented: deleteAsked, presenting: pendingDelete) { note in
      Button("Delete", role: .destructive) { store.remove(note.id) }
      Button("Cancel", role: .cancel) {}
    } message: { _ in
      Text("This cannot be undone.")
    }
  }

  private var deleteAsked: Binding<Bool> {
    Binding(
      get: { pendingDelete != nil },
      set: { if !$0 { pendingDelete = nil } })
  }

  private var notes: [Item] {
    store.items
      .filter { $0.kind == .note }
      .sorted { $0.createdAt > $1.createdAt }
  }

  private func content(now: Date) -> some View {
    let notes = self.notes
    let todayCount = notes.filter { Calendar.current.isDate($0.createdAt, inSameDayAs: now) }.count
    return List {
      HStack(alignment: .center) {
        Text("Notes")
          .textRole(.title)
          .foregroundStyle(Theme.text)
          .accessibilityAddTraits(.isHeader)
        Spacer(minLength: Theme.Space.x8)
        GlassChip(text: "\(todayCount) today")
      }
      .padding(.top, Theme.Space.x12)
      .bareRow(below: Theme.Space.x12)

      Button(action: onPhotoNote) {
        CaptureButtonLabel(title: "Photo note", symbol: "camera", isMain: false)
      }
      .buttonStyle(PressStyle())
      .accessibilityHint("Saves a picture and the text in it as a note.")
      .bareRow(below: Theme.Space.x16)

      MascotLine(mood: notes.isEmpty ? .calm : .happy, text: line(total: notes.count, today: todayCount))
        .bareRow(below: Theme.Space.x16)

      if notes.isEmpty {
        Text("No notes yet. Press the talk button and say something like \u{201C}note that the Rao family wants a review in March\u{201D}.")
          .textRole(.body)
          .foregroundStyle(Theme.soft)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.vertical, Theme.Space.x16)
          .padding(.horizontal, Theme.Space.x18)
          .glassPanel()
          .bareRow(below: Theme.Space.x16)
      } else {
        ForEach(notes) { note in
          Button { editing = note } label: {
            NoteCard(note: note, now: now)
          }
          .buttonStyle(PressStyle())
          .bareRow(below: Theme.Space.x16)
          .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            // No destructive role: the row must stay until the delete is confirmed.
            Button { pendingDelete = note } label: {
              Label("Delete", systemImage: "trash")
            }
            .tint(.red)
          }
          .accessibilityHint("Opens the editor. Swipe to delete.")
        }
      }
    }
    .bareList()
  }

  private func line(total: Int, today: Int) -> String {
    if total == 0 { return "Anything you tell me to note lands here." }
    if today == 0 { return "No new notes today, \(Format.count(total, "note")) in all." }
    return "\(Format.count(today, "note")) today, \(total) in all."
  }
}

/// One note: when it was made, then the text.
private struct NoteCard: View {
  let note: Item
  let now: Date

  var body: some View {
    VStack(alignment: .leading, spacing: Theme.Space.x10) {
      Text(Format.dayTime(note.createdAt, now: now))
        .textRole(.meta)
        .foregroundStyle(Theme.muted)
      Text(Format.capitalized(note.title))
        .textRole(.body)
        .foregroundStyle(Theme.text)
        .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, Theme.Space.x14)
    .padding(.horizontal, Theme.Space.x18)
    .glassPanel()
    .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
  }
}
