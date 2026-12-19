import Foundation

// MARK: - Stored types

public struct Client: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var company: String?
    public var phone: String?
    public var email: String?
    /// Absent in files written before addresses were kept; decodes as nil.
    public var address: String?
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        company: String? = nil,
        phone: String? = nil,
        email: String? = nil,
        address: String? = nil,
        createdAt: Date
    ) {
        self.id = id
        self.name = name
        self.company = company
        self.phone = phone
        self.email = email
        self.address = address
        self.createdAt = createdAt
    }
}

public struct ClientNote: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var clientID: UUID
    public var text: String
    public var createdAt: Date

    public init(id: UUID = UUID(), clientID: UUID, text: String, createdAt: Date) {
        self.id = id
        self.clientID = clientID
        self.text = text
        self.createdAt = createdAt
    }
}

// MARK: - Spoken commands

public enum ClientCommand: Equatable, Sendable {
    /// "add client Rao", "new client Lumen Foods", "add Rao as a client"
    case add(name: String)
    /// "note for Rao: wants monthly review", "client note Rao wants monthly review"
    case note(name: String, text: String)
    /// "brief me on Rao", "what do I know about Rao"
    case brief(name: String)

    private static let leadWords = ["hey jarvis", "okay jarvis", "ok jarvis", "jarvis", "please"]

    private static let addTriggers = [
        "add a new client ", "add new client ", "add a client ", "add client ",
        "create a new client ", "create a client ", "create client ",
        "save a new client ", "save new client ", "save client ", "new client ",
    ]
    private static let addSuffixes = [" as a new client", " as new client", " as a client", " as client"]

    /// "client note" is explicit, so a missing separator is allowed: the first word is the name.
    private static let clientNoteTriggers = [
        "client note for ", "client note on ", "client note about ", "client note ",
        "add a client note for ", "add client note for ",
    ]
    /// "note for" is close to everyday speech, so these need a separator after the name.
    private static let noteForTriggers = [
        "add a note for client ", "add a note for ", "add note for ",
        "note for client ", "note for ", "note on client ", "note about client ",
    ]

    private static let briefTriggers = [
        "give me a brief on ", "give me the brief on ", "give me a brief about ",
        "brief me on ", "brief me about ", "brief me for ",
        "client brief for ", "client brief on ", "client brief ",
        "what do i know about ", "what do we know about ",
    ]

    /// Words that mean the sentence is about the day or the assistant, not a client.
    private static let refusedWords: Set<String> = [
        "today", "tomorrow", "tonight", "yesterday", "morning", "afternoon", "evening",
        "day", "week", "month", "schedule", "calendar", "agenda",
        "meeting", "meetings", "reminder", "reminders", "note", "notes",
        "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
        "me", "my", "myself", "it", "this", "that", "everything", "everyone", "later",
    ]

    /// Reads a client command by rule. Case-insensitive; nil for anything else.
    public static func parse(_ text: String) -> ClientCommand? {
        let sentence = clean(text)
        if sentence.isEmpty { return nil }

        // Notes first: "add client note for Rao: ..." must not read as adding a client.
        if let rest = after(clientNoteTriggers, in: sentence) {
            return note(from: rest, needsSeparator: false)
        }
        if let rest = after(noteForTriggers, in: sentence) {
            return note(from: rest, needsSeparator: true)
        }
        for suffix in addSuffixes {
            if sentence.range(of: suffix, options: [.caseInsensitive, .anchored, .backwards]) != nil,
               let rest = after(["add "], in: sentence) {
                let body = String(rest.dropLast(suffix.count))
                guard let name = clientName(body) else { return nil }
                return .add(name: name)
            }
        }
        if let rest = after(addTriggers, in: sentence) {
            // "add client Rao, phone 98..." keeps only the name.
            let head = rest.split(whereSeparator: { $0 == "," || $0 == ":" }).first.map(String.init) ?? rest
            guard let name = clientName(head) else { return nil }
            return .add(name: name)
        }
        if let rest = after(briefTriggers, in: sentence) {
            guard let name = clientName(rest) else { return nil }
            return .brief(name: name)
        }
        return nil
    }

    // MARK: Parsing helpers

    /// "note for" needs a separator after the name; "client note" may take the
    /// first word as the name. " that " only separates after "note for", where
    /// "note for Rao that he wants a review" is how people say it.
    private static func note(from rest: String, needsSeparator: Bool) -> ClientCommand? {
        if let parts = split(rest, allowThat: needsSeparator) {
            guard let name = clientName(parts.head) else { return nil }
            let body = trimmed(parts.tail)
            return body.isEmpty ? nil : .note(name: name, text: body)
        }
        guard !needsSeparator else { return nil }
        let words = rest.split(separator: " ", omittingEmptySubsequences: true)
        guard words.count >= 2 else { return nil }
        guard let name = clientName(String(words[0])) else { return nil }
        let body = trimmed(words.dropFirst().joined(separator: " "))
        return body.isEmpty ? nil : .note(name: name, text: body)
    }

    /// Splits "Rao: wants a review" at whichever colon, dash, comma or " that " comes first.
    private static func split(_ text: String, allowThat: Bool) -> (head: String, tail: String)? {
        var separators = [":", " - ", " \u{2013} ", " \u{2014} ", ","]
        if allowThat { separators.append(" that ") }
        var first: Range<String.Index>?
        for separator in separators {
            guard let range = text.range(of: separator, options: .caseInsensitive) else { continue }
            if let current = first, current.lowerBound <= range.lowerBound { continue }
            first = range
        }
        guard let range = first else { return nil }
        return (String(text[..<range.lowerBound]), String(text[range.upperBound...]))
    }

    /// A usable client name, or nil when the words point somewhere else.
    static func clientName(_ raw: String) -> String? {
        var name = trimmed(raw)
        for lead in ["my client ", "the client ", "client ", "called ", "named ", "the "] {
            if let range = name.range(of: lead, options: [.caseInsensitive, .anchored]) {
                name = trimmed(String(name[range.upperBound...]))
            }
        }
        let words = name.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        guard !words.isEmpty, words.count <= 5 else { return nil }
        if words.contains(where: { refusedWords.contains($0) }) { return nil }
        return name
    }

    /// Text after the first trigger that starts the sentence.
    private static func after(_ triggers: [String], in sentence: String) -> String? {
        for trigger in triggers {
            if let range = sentence.range(of: trigger, options: [.caseInsensitive, .anchored]) {
                return String(sentence[range.upperBound...])
            }
        }
        return nil
    }

    /// One line, single spaces, no closing punctuation, no "Jarvis" or "please" in front.
    private static func clean(_ text: String) -> String {
        var sentence = text
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        var changed = true
        while changed {
            changed = false
            for lead in leadWords {
                guard let range = sentence.range(of: lead, options: [.caseInsensitive, .anchored]) else { continue }
                let rest = sentence[range.upperBound...]
                guard rest.first == " " || rest.first == "," else { continue }
                sentence = String(rest.drop(while: { $0 == " " || $0 == "," }))
                changed = true
            }
        }
        return trimmed(sentence)
    }

    static func trimmed(_ text: String) -> String {
        let edges = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".,:;!?\"'-\u{2013}\u{2014}"))
        return text.trimmingCharacters(in: edges)
    }
}

// MARK: - Name matching

public enum ClientMatch: Sendable {
    /// Titles and filler that do not tell clients apart.
    private static let ignored: Set<String> = [
        "the", "a", "an", "and", "of", "s", "family", "client",
        "mr", "mrs", "ms", "miss", "dr", "shri", "smt", "ji", "sir", "madam",
        "co", "ltd", "pvt", "private", "limited", "llp", "inc",
    ]

    /// The client the spoken name most likely means, or nil. Tolerates a missing
    /// title or surname, "the ... family", a company name, and one slip of the ear
    /// in longer words ("Mehra" for "Mehta").
    public static func best(_ name: String, in clients: [Client]) -> Client? {
        let wanted = words(name)
        if wanted.isEmpty { return nil }
        var winner: (client: Client, points: Int, extra: Int)?
        for client in clients {
            guard let points = score(wanted, client) else { continue }
            let extra = words(client.name).count
            if let current = winner {
                if points > current.points || (points == current.points && extra < current.extra) {
                    winner = (client, points, extra)
                }
            } else {
                winner = (client, points, extra)
            }
        }
        return winner?.client
    }

    /// True when every spoken word is in the client's name, so adding the name
    /// again would make a duplicate ("Rao" when "Rao family" is saved).
    public static func isClose(_ name: String, to client: Client) -> Bool {
        let wanted = words(name)
        let have = words(client.name)
        if wanted.isEmpty || have.isEmpty { return false }
        return wanted.allSatisfy { word in have.contains { similar(word, $0) } }
    }

    /// The first saved client that `isClose` to the name.
    public static func close(_ name: String, in clients: [Client]) -> Client? {
        clients.first { isClose(name, to: $0) }
    }

    /// Higher is better; nil when the client is not a match at all.
    private static func score(_ wanted: [String], _ client: Client) -> Int? {
        let nameWords = words(client.name)
        let companyWords = words(client.company ?? "")
        let all = nameWords + companyWords
        if all.isEmpty { return nil }

        var total = 0
        var matched = 0
        for word in wanted {
            if all.contains(word) {
                total += 3
                matched += 1
            } else if all.contains(where: { similar(word, $0) }) {
                total += 2
                matched += 1
            }
        }
        if matched == 0 { return nil }

        if matched == wanted.count {
            if wanted == nameWords || wanted == companyWords { total += 100 }
            return total + 10
        }
        // The spoken name says more than the saved one ("Anika Shah" for "Anika").
        let nameCovered = !nameWords.isEmpty && nameWords.allSatisfy { saved in wanted.contains { similar($0, saved) } }
        return nameCovered ? total : nil
    }

    /// Lowercased words with filler removed, in order, without repeats.
    static func words(_ text: String) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        let parts = text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty && !ignored.contains($0) }
        for part in parts where !seen.contains(part) {
            seen.insert(part)
            result.append(part)
        }
        return result
    }

    /// Same word, or one letter off in words of four letters or more,
    /// or two letters off in words of seven or more.
    static func similar(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        let shorter = min(a.count, b.count)
        if shorter < 4 { return false }
        let allowed = shorter >= 7 ? 2 : 1
        if abs(a.count - b.count) > allowed { return false }
        return editDistance(a, b) <= allowed
    }

    static func editDistance(_ a: String, _ b: String) -> Int {
        let x = Array(a)
        let y = Array(b)
        if x.isEmpty { return y.count }
        if y.isEmpty { return x.count }
        var previous = Array(0...y.count)
        var current = Array(repeating: 0, count: y.count + 1)
        for i in 1...x.count {
            current[0] = i
            for j in 1...y.count {
                let cost = x[i - 1] == y[j - 1] ? 0 : 1
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + cost)
            }
            swap(&previous, &current)
        }
        return previous[y.count]
    }
}

// MARK: - What Jarvis says

public enum ClientPhrases: Sendable {
    public static let noName = "Which client? Say the name."

    /// "Added Rao as a client."
    public static func added(_ client: Client) -> String {
        "Added \(client.name) as a client."
    }

    /// "Rao family is already a client."
    public static func alreadyClient(_ client: Client) -> String {
        "\(client.name) is already a client."
    }

    /// "Noted for Rao family."
    public static func noteSaved(_ client: Client) -> String {
        "Noted for \(client.name)."
    }

    /// Said when a note named someone who was not yet a client.
    public static func noteSavedNewClient(_ client: Client) -> String {
        "\(client.name) wasn't a client, so I added them and saved the note."
    }

    /// "I don't have a client called Rao."
    public static func notFound(_ name: String) -> String {
        "I don't have a client called \(name)."
    }

    /// Who the client is, the newest notes and anything coming up that names them.
    /// "Rao family, Lumen Foods. 2 notes, newest first: wants monthly review; prefers calls after 6 pm. Coming up: Rao review."
    public static func brief(_ client: Client, notes: [ClientNote], upcoming: [String]) -> String {
        var parts: [String] = []

        let company = ClientCommand.trimmed(client.company ?? "")
        if !company.isEmpty && company.lowercased() != client.name.lowercased() {
            parts.append("\(client.name), \(company).")
        } else {
            parts.append("\(client.name).")
        }

        let texts = notes
            .filter { $0.clientID == client.id }
            .sorted { $0.createdAt > $1.createdAt }
            .map { ClientCommand.trimmed($0.text) }
            .filter { !$0.isEmpty }
        let readLimit = 3
        switch texts.count {
        case 0:
            parts.append("No notes yet.")
        case 1:
            parts.append("One note: \(texts[0]).")
        default:
            let read = texts.prefix(readLimit).joined(separator: "; ")
            parts.append("\(texts.count) notes, newest first: \(read).")
            if texts.count > readLimit {
                parts.append("And \(texts.count - readLimit) more.")
            }
        }

        let coming = upcoming
            .map { ClientCommand.trimmed($0) }
            .filter { !$0.isEmpty }
        if !coming.isEmpty {
            parts.append("Coming up: \(list(Array(coming.prefix(readLimit)))).")
        }
        return parts.joined(separator: " ")
    }

    /// "a", "a and b", "a, b and c".
    private static func list(_ items: [String]) -> String {
        guard let last = items.last else { return "" }
        if items.count == 1 { return last }
        return items.dropLast().joined(separator: ", ") + " and " + last
    }
}
