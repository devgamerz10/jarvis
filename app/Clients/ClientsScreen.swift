// Clients: A to Z in one glass card, a search over names, companies and notes,
// and a plus button to add one by hand. Tap a client for the brief; swipe to
// delete a client together with their notes.

import JarvisCore
import SwiftUI

struct ClientsScreen: View {
  @ObservedObject var store: ClientStore
  /// Speaks a sentence aloud; set by the integrator. Used by the brief's play button.
  let speak: (String) -> Void

  @State private var query = ""
  @State private var opened: UUID?
  @State private var adding = false
  @State private var pendingDelete: Client?

  init(store: ClientStore, speak: @escaping (String) -> Void = { _ in }) {
    _store = ObservedObject(wrappedValue: store)
    self.speak = speak
  }

  var body: some View {
    NavigationStack {
      TimelineView(.everyMinute) { context in
        content(now: context.date)
      }
      .background(Backdrop(layout: .notes))
      .navigationTitle("Clients")
      .toolbar(.hidden, for: .navigationBar)
      .navigationDestination(item: $opened) { id in
        ClientBriefScreen(store: store, clientID: id, speak: speak)
      }
    }
    .sheet(isPresented: $adding) {
      ClientEditor(title: "New client", draft: ClientDraft()) { draft in
        let client = store.add(
          name: draft.name, company: draft.company, phone: draft.phone, email: draft.email,
          address: draft.address, now: Date())
        opened = client?.id
      }
    }
    // An alert in the middle of the screen: a bottom dialog opened over the tab bar.
    .alert(deleteTitle, isPresented: deleteAsked, presenting: pendingDelete) { client in
      Button("Delete", role: .destructive) { store.remove(client.id) }
      Button("Cancel", role: .cancel) {}
    } message: { _ in
      Text("This cannot be undone.")
    }
  }

  // MARK: Content

  private func content(now: Date) -> some View {
    let shown = matches
    return List {
      ClientsHeader(count: store.clients.count, onAdd: { adding = true })
        .padding(.top, Theme.Space.x12)
        .bareRow(below: Theme.Space.x16)

      MascotLine(mood: store.clients.isEmpty ? .calm : .happy, text: line(now: now))
        .bareRow(below: Theme.Space.x16)

      if !store.clients.isEmpty {
        ClientSearchField(query: $query)
          .bareRow(below: Theme.Space.x16)
      }

      if store.clients.isEmpty {
        ClientsEmptyText(text: "No clients yet. Tap the plus button, or press the talk button and say \u{201C}add client Rao\u{201D}.")
          .bareRow(below: Theme.Space.x16)
      } else if shown.isEmpty {
        ClientsEmptyText(text: "No client matches \u{201C}\(trimmedQuery)\u{201D}.")
          .bareRow(below: Theme.Space.x16)
      } else {
        ForEach(Array(shown.enumerated()), id: \.element.id) { index, client in
          Button { opened = client.id } label: {
            ClientListRow(client: client, latest: store.notes(for: client.id).first, now: now)
          }
          .buttonStyle(PressStyle())
          .cardRow(CardPart.of(index: index, count: shown.count), below: Theme.Space.x16)
          .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            // No destructive role: the row must stay until the delete is confirmed.
            Button { pendingDelete = client } label: {
              Label("Delete", systemImage: "trash")
            }
            .tint(.red)
          }
          .accessibilityHint("Opens the brief. Swipe to delete.")
        }
      }
    }
    .bareList()
    .scrollDismissesKeyboard(.immediately)
  }

  // MARK: Search

  private var trimmedQuery: String {
    query.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// A to Z, narrowed to names, companies or notes containing the search words.
  private var matches: [Client] {
    let all = store.sortedClients
    let wanted = trimmedQuery
    if wanted.isEmpty { return all }
    let noted = Set(
      store.notes
        .filter { $0.text.localizedCaseInsensitiveContains(wanted) }
        .map { $0.clientID })
    return all.filter { client in
      client.name.localizedCaseInsensitiveContains(wanted)
        || (client.company ?? "").localizedCaseInsensitiveContains(wanted)
        || noted.contains(client.id)
    }
  }

  // MARK: Words

  private func line(now: Date) -> String {
    let total = store.clients.count
    if total == 0 { return "Clients you add, note or scan land here." }
    let newToday = store.clients.filter { Calendar.current.isDate($0.createdAt, inSameDayAs: now) }.count
    if newToday > 0 { return "\(newToday) new today, \(Format.count(total, "client")) in all." }
    return "Say \u{201C}brief me on\u{201D} and a name before you meet them."
  }

  private var deleteAsked: Binding<Bool> {
    Binding(
      get: { pendingDelete != nil },
      set: { if !$0 { pendingDelete = nil } })
  }

  private var deleteTitle: String {
    guard let client = pendingDelete else { return "Delete client?" }
    let count = store.notes(for: client.id).count
    if count == 0 { return "Delete \(client.name)?" }
    return "Delete \(client.name) and \(Format.count(count, "note"))?"
  }
}

// MARK: - Parts

/// "Clients", the count and the add button.
private struct ClientsHeader: View {
  let count: Int
  let onAdd: () -> Void

  var body: some View {
    HStack(alignment: .center, spacing: Theme.Space.x10) {
      Text("Clients")
        .textRole(.title)
        .foregroundStyle(Theme.text)
        .accessibilityAddTraits(.isHeader)
      Spacer(minLength: Theme.Space.x8)
      GlassChip(text: Format.count(count, "client"))
      Button(action: onAdd) {
        Image(systemName: "plus")
          .font(.system(size: Theme.Size.controlIcon, weight: .semibold))
          .foregroundStyle(Theme.text)
          .frame(width: Theme.Size.touch, height: Theme.Size.touch)
          .background(GlassSurface(shape: Circle()))
          .contentShape(Circle())
      }
      .buttonStyle(PressStyle())
      .accessibilityLabel("Add client")
    }
  }
}

/// The glass search pill.
private struct ClientSearchField: View {
  @Binding var query: String

  var body: some View {
    HStack(spacing: Theme.Space.x10) {
      Image(systemName: "magnifyingglass")
        .font(.system(size: Theme.Size.controlIcon, weight: .medium))
        .foregroundStyle(Theme.soft)
        .accessibilityHidden(true)
      TextField(
        "Search",
        text: $query,
        prompt: Text("Name, company or note").foregroundStyle(Theme.muted))
        .textRole(.button)
        .foregroundStyle(Theme.text)
        .autocorrectionDisabled()
        .submitLabel(.search)
      if !query.isEmpty {
        Button { query = "" } label: {
          Image(systemName: "xmark.circle.fill")
            .font(.system(size: Theme.Size.controlIcon, weight: .medium))
            .foregroundStyle(Theme.muted)
            .frame(width: Theme.Size.touch, height: Theme.Size.touch)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("Clear search")
      }
    }
    .padding(.leading, Theme.Space.x18)
    .padding(.trailing, query.isEmpty ? Theme.Space.x18 : Theme.Space.x4)
    .frame(minHeight: Theme.Size.control)
    .glassPill()
  }
}

/// One client: name, one line of detail, and "New" or the day of the last note.
private struct ClientListRow: View {
  let client: Client
  let latest: ClientNote?
  let now: Date

  private var isNew: Bool {
    Calendar.current.isDate(client.createdAt, inSameDayAs: now)
  }

  private var detail: String {
    var parts: [String] = []
    if let company = client.company { parts.append(company) }
    if let latest { parts.append(Format.capitalized(latest.text)) }
    if parts.isEmpty { return "No notes yet" }
    return parts.joined(separator: " \u{00B7} ")
  }

  var body: some View {
    HStack(alignment: .center, spacing: Theme.Space.x12) {
      VStack(alignment: .leading, spacing: Theme.Space.x4) {
        Text(client.name)
          .textRole(.rowTitle)
          .foregroundStyle(Theme.text)
          .lineLimit(2)
        Text(detail)
          .textRole(.meta)
          .foregroundStyle(Theme.muted)
          .lineLimit(1)
      }
      Spacer(minLength: 0)
      trailing
    }
    .padding(.vertical, Theme.Space.x12)
    .padding(.horizontal, Theme.Space.x18)
    .contentShape(Rectangle())
  }

  @ViewBuilder
  private var trailing: some View {
    if isNew {
      Text("New")
        .textRole(.status)
        .foregroundStyle(Theme.good)
        .fixedSize()
    } else if let latest {
      Text(Format.capitalized(Format.day(latest.createdAt, now: now)))
        .textRole(.status)
        .foregroundStyle(Theme.soft)
        .fixedSize()
    }
  }
}

/// Plain words on a glass card, for empty lists.
struct ClientsEmptyText: View {
  let text: String

  var body: some View {
    Text(text)
      .textRole(.body)
      .foregroundStyle(Theme.soft)
      .frame(maxWidth: .infinity, alignment: .leading)
      .fixedSize(horizontal: false, vertical: true)
      .padding(.vertical, Theme.Space.x16)
      .padding(.horizontal, Theme.Space.x18)
      .glassPanel()
  }
}

