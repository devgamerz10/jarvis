// History: meetings and reminders done in the last 7 days, newest first, as
// ticked rows. Opens as a sheet from Today. Tap a row to edit it.

import JarvisCore
import SwiftUI

struct HistoryScreen: View {
  @ObservedObject var store: ItemStore

  @State private var editing: Item?
  @State private var pendingDelete: Item?
  @Environment(\.dismiss) private var dismiss

  private static let days = 7

  var body: some View {
    TimelineView(.everyMinute) { context in
      content(now: context.date)
    }
    .background(Backdrop(layout: .notes))
    .preferredColorScheme(.dark)
    .sheet(item: $editing) { item in
      ItemEditor(
        item: item,
        onSave: { store.update($0) },
        onDelete: { store.remove(item.id) })
    }
    // A full swipe must not delete at once.
    .alert("Delete this item?", isPresented: deleteAsked, presenting: pendingDelete) { item in
      Button("Delete", role: .destructive) { store.remove(item.id) }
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

  private func done(now: Date) -> [Item] {
    let since = now.addingTimeInterval(-Double(Self.days) * 24 * 60 * 60)
    return store.items
      .filter { item in
        guard item.kind != .note, let doneAt = item.doneAt else { return false }
        return doneAt >= since
      }
      .sorted { ($0.doneAt ?? now) > ($1.doneAt ?? now) }
  }

  private func content(now: Date) -> some View {
    let items = done(now: now)
    return List {
      HStack(alignment: .center) {
        Text("History")
          .textRole(.title)
          .foregroundStyle(Theme.text)
          .accessibilityAddTraits(.isHeader)
        Spacer(minLength: Theme.Space.x8)
        Button { dismiss() } label: {
          Text("Close")
            .textRole(.button)
            .foregroundStyle(Theme.text)
            .padding(.horizontal, Theme.Space.x14)
            .frame(minHeight: Theme.Size.touch)
            .glassPill()
        }
        .buttonStyle(PressStyle())
      }
      .padding(.top, Theme.Space.x16)
      .bareRow(below: Theme.Space.x16)

      MascotLine(mood: items.isEmpty ? .calm : .happy, text: line(items.count))
        .bareRow(below: Theme.Space.x16)

      if items.isEmpty {
        Text("Nothing done in the last 7 days yet. Swipe a reminder on Today to mark it done.")
          .textRole(.body)
          .foregroundStyle(Theme.soft)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.vertical, Theme.Space.x16)
          .padding(.horizontal, Theme.Space.x18)
          .glassPanel()
          .bareRow(below: Theme.Space.x16)
      } else {
        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
          Button { editing = item } label: {
            DoneRow(item: item, now: now)
          }
          .buttonStyle(PressStyle())
          .cardRow(CardPart.of(index: index, count: items.count))
          .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            // No destructive role: the row must stay until the delete is confirmed.
            Button { pendingDelete = item } label: {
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

  private func line(_ count: Int) -> String {
    if count == 0 { return "Done items land here for 7 days." }
    return "\(Format.count(count, "item")) done in the last 7 days."
  }
}
