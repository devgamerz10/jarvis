// One client before a meeting: who they are, how to reach them (tap to call or
// write), a button that reads the brief aloud, and everything noted about
// them, newest first, with a field to add a note. Swipe a note to delete it.

import JarvisCore
import SwiftUI

struct ClientBriefScreen: View {
  @ObservedObject var store: ClientStore
  let clientID: UUID
  /// Speaks a sentence aloud; set by the integrator.
  let speak: (String) -> Void

  @State private var newNote = ""
  @State private var editing = false
  @Environment(\.dismiss) private var leave

  init(store: ClientStore, clientID: UUID, speak: @escaping (String) -> Void) {
    _store = ObservedObject(wrappedValue: store)
    self.clientID = clientID
    self.speak = speak
  }

  var body: some View {
    Group {
      if let client = store.client(clientID) {
        TimelineView(.everyMinute) { context in
          content(client, now: context.date)
        }
      } else {
        ClientsEmptyText(text: "This client was deleted.")
          .padding(.horizontal, Theme.Space.gutter)
          .frame(maxHeight: .infinity, alignment: .top)
          .padding(.top, Theme.Space.x12)
      }
    }
    .background(Backdrop(layout: .today))
    .toolbar(.visible, for: .navigationBar)
    .toolbarBackground(.hidden, for: .navigationBar)
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        if store.client(clientID) != nil {
          Button("Edit") { editing = true }
        }
      }
    }
    .sheet(isPresented: $editing) {
      if let client = store.client(clientID) {
        ClientEditor(
          title: "Edit client", draft: ClientDraft(client),
          onDelete: {
            store.remove(clientID)
            leave()
          }
        ) { draft in
          var changed = client
          changed.name = draft.name
          changed.company = draft.company
          changed.phone = draft.phone
          changed.email = draft.email
          changed.address = draft.address
          store.update(changed)
        }
      }
    }
  }

  // MARK: Content

  private func content(_ client: Client, now: Date) -> some View {
    let notes = store.notes(for: client.id)
    let upcoming = store.upcomingTitles(client)
    return List {
      ClientBriefHeader(client: client, now: now)
        .padding(.top, Theme.Space.x4)
        .bareRow(below: Theme.Space.x16)

      MascotLine(mood: notes.isEmpty && upcoming.isEmpty ? .calm : .happy,
                 text: line(notes: notes, upcoming: upcoming))
        .bareRow(below: Theme.Space.x16)

      contact(client)

      ClientPlayButton { speak(store.brief(for: client)) }
        .bareRow(below: Theme.Space.x16)

      notesCard(client, notes: notes, now: now)
    }
    .bareList()
    .scrollDismissesKeyboard(.interactively)
  }

  // MARK: Contact card

  @ViewBuilder
  private func contact(_ client: Client) -> some View {
    let rows = ClientContactLine.lines(for: client)
    if rows.isEmpty {
      ClientsEmptyText(text: "No phone or email yet. Tap Edit to add them.")
        .bareRow(below: Theme.Space.x16)
    } else {
      ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
        ClientContactRow(line: row)
          .cardRow(CardPart.of(index: index, count: rows.count), below: Theme.Space.x16)
      }
    }
  }

  // MARK: Notes card

  @ViewBuilder
  private func notesCard(_ client: Client, notes: [ClientNote], now: Date) -> some View {
    let count = notes.count + 2
    Text("What you noted")
      .textRole(.status)
      .foregroundStyle(Theme.soft)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.top, Theme.Space.x12)
      .padding(.bottom, Theme.Space.x8)
      .padding(.horizontal, Theme.Space.x18)
      .accessibilityAddTraits(.isHeader)
      .cardRow(.first)
    ClientNoteField(text: $newNote) { save(client) }
      .cardRow(CardPart.of(index: 1, count: count), below: Theme.Space.x16)
    ForEach(Array(notes.enumerated()), id: \.element.id) { index, note in
      ClientNoteRow(note: note, now: now)
        .cardRow(CardPart.of(index: index + 2, count: count), below: Theme.Space.x16)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
          Button(role: .destructive) { store.removeNote(note.id) } label: {
            Label("Delete", systemImage: "trash")
          }
        }
        .accessibilityHint("Swipe to delete.")
    }
  }

  // MARK: Actions and words

  private func save(_ client: Client) {
    if store.addNote(newNote, to: client.id, now: Date()) != nil {
      newNote = ""
    }
  }

  private func line(notes: [ClientNote], upcoming: [String]) -> String {
    if let first = upcoming.first { return "Coming up: \(first)." }
    if let latest = notes.first {
      let text = latest.text
      return "Last noted: " + text + (text.hasSuffix(".") || text.hasSuffix("?") || text.hasSuffix("!") ? "" : ".")
    }
    return "Nothing noted yet. Add the first note below."
  }
}
