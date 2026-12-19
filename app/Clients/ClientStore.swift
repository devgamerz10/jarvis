// Clients and what was noted about them, in two JSON files ("clients" and
// "client-notes"). Spoken commands, the screens and the card scanner all
// change them through this store.

import Combine
import Foundation
import JarvisCore

@MainActor
final class ClientStore: ObservableObject {
  @Published private(set) var clients: [Client]
  @Published private(set) var notes: [ClientNote]

  /// Titles of upcoming reminders or meetings that name the client, for the
  /// brief. Set by the integrator; until then the brief mentions none.
  var upcomingTitles: (Client) -> [String] = { _ in [] }

  private let clientFile: JSONFile<Client>
  private let noteFile: JSONFile<ClientNote>

  init() {
    let clientFile = JSONFile<Client>(name: "clients")
    let noteFile = JSONFile<ClientNote>(name: "client-notes")
    self.clientFile = clientFile
    self.noteFile = noteFile
    _clients = Published(initialValue: clientFile.load())
    _notes = Published(initialValue: noteFile.load())
  }

  // MARK: Reading

  /// Every client, A to Z.
  var sortedClients: [Client] {
    clients.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
  }

  func client(_ id: UUID) -> Client? {
    clients.first { $0.id == id }
  }

  /// The client's notes, newest first.
  func notes(for clientID: UUID) -> [ClientNote] {
    notes
      .filter { $0.clientID == clientID }
      .sorted { $0.createdAt > $1.createdAt }
  }

  /// The sentence Jarvis speaks for "brief me on ...".
  func brief(for client: Client) -> String {
    ClientPhrases.brief(client, notes: notes(for: client.id), upcoming: upcomingTitles(client))
  }

  // MARK: Spoken commands

  func handle(_ command: ClientCommand, now: Date) -> String {
    switch command {
    case .add(let name):
      if let existing = ClientMatch.close(name, in: clients) {
        return ClientPhrases.alreadyClient(existing)
      }
      let client = insert(Client(name: Self.displayName(name), createdAt: now))
      return ClientPhrases.added(client)

    case .note(let name, let text):
      if let client = ClientMatch.best(name, in: clients) {
        addNote(text, to: client.id, now: now)
        return ClientPhrases.noteSaved(client)
      }
      let client = insert(Client(name: Self.displayName(name), createdAt: now))
      addNote(text, to: client.id, now: now)
      return ClientPhrases.noteSavedNewClient(client)

    case .brief(let name):
      guard let client = ClientMatch.best(name, in: clients) else {
        return ClientPhrases.notFound(Self.displayName(name))
      }
      return brief(for: client)
    }
  }

  // MARK: Changing

  /// Adds a client typed in by hand.
  @discardableResult
  func add(name: String, company: String?, phone: String?, email: String?, address: String? = nil, now: Date) -> Client? {
    guard let cleanName = Self.clean(name) else { return nil }
    return insert(Client(
      name: cleanName,
      company: Self.clean(company),
      phone: Self.clean(phone),
      email: Self.clean(email),
      address: Self.clean(address),
      createdAt: now))
  }

  /// For the card scanner. When the card is for someone already saved, fills in
  /// the details that client is missing instead of making a second one.
  @discardableResult
  func addFromCard(name: String?, company: String?, phone: String?, email: String?, address: String? = nil) -> Client {
    let cardCompany = Self.clean(company)
    let cardPhone = Self.clean(phone)
    let cardEmail = Self.clean(email)
    let cardAddress = Self.clean(address)
    let cardName = Self.clean(name) ?? cardCompany ?? "New client"

    // A card with no name and no company is never merged: it would land on another nameless one.
    let named = Self.clean(name) != nil || cardCompany != nil
    if named, let index = clients.firstIndex(where: { Self.sameName(cardName, $0) }) {
      var client = clients[index]
      if client.company == nil { client.company = cardCompany }
      if client.phone == nil { client.phone = cardPhone }
      if client.email == nil { client.email = cardEmail }
      if client.address == nil { client.address = cardAddress }
      clients[index] = client
      clientFile.save(clients)
      return client
    }
    return insert(Client(
      name: cardName, company: cardCompany, phone: cardPhone, email: cardEmail, address: cardAddress,
      createdAt: Date()))
  }

  func update(_ client: Client) {
    guard let index = clients.firstIndex(where: { $0.id == client.id }) else { return }
    var cleaned = client
    cleaned.name = Self.clean(client.name) ?? clients[index].name
    cleaned.company = Self.clean(client.company)
    cleaned.phone = Self.clean(client.phone)
    cleaned.email = Self.clean(client.email)
    cleaned.address = Self.clean(client.address)
    clients[index] = cleaned
    clientFile.save(clients)
  }

  /// Deletes the client and everything noted about them.
  func remove(_ id: UUID) {
    clients.removeAll { $0.id == id }
    notes.removeAll { $0.clientID == id }
    clientFile.save(clients)
    noteFile.save(notes)
  }

  @discardableResult
  func addNote(_ text: String, to clientID: UUID, now: Date) -> ClientNote? {
    guard let cleanText = Self.clean(text), client(clientID) != nil else { return nil }
    let note = ClientNote(clientID: clientID, text: cleanText, createdAt: now)
    notes.append(note)
    noteFile.save(notes)
    return note
  }

  func removeNote(_ id: UUID) {
    notes.removeAll { $0.id == id }
    noteFile.save(notes)
  }

  // MARK: Helpers

  private func insert(_ client: Client) -> Client {
    clients.append(client)
    clientFile.save(clients)
    return client
  }

  /// The same words both ways ("Mr Rao Sharma" and "Rao Sharma"), so a card for
  /// "Rao Sharma" is not merged into "Rao family".
  private static func sameName(_ name: String, _ client: Client) -> Bool {
    // Exact words for cards: a near match would merge Rajesh into Ramesh and lose his details.
    func words(_ text: String) -> [String] {
      text.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    }
    return words(name) == words(client.name)
  }

  /// Trimmed, or nil when nothing is left.
  private static func clean(_ text: String?) -> String? {
    guard let text else { return nil }
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }

  /// "rao family" becomes "Rao Family"; a name with any capital is kept as said.
  private static func displayName(_ name: String) -> String {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed == trimmed.lowercased() else { return trimmed }
    return trimmed
      .split(separator: " ")
      .map { word -> String in String(word.prefix(1)).uppercased() + String(word.dropFirst()) }
      .joined(separator: " ")
  }
}
