import Foundation

/// One thing Jarvis knows, flattened so every kind of stored data is searched the same way.
public struct Fact: Equatable, Identifiable, Sendable {
    public enum Kind: String, Sendable {
        case client, clientNote, card
        case recapPoint, recapAction, recapPassage
        case note, idea, reminder, meeting, money
    }

    /// Unique per fact; one recap gives many facts.
    public var id: String
    public var kind: Kind
    /// The stored thing this came from, so the app can open it.
    public var sourceID: UUID
    public var title: String
    public var text: String
    public var date: Date
    /// The person and company this belongs to, when the data says so.
    public var names: [String]
    /// A ticked action, a finished idea or a done reminder.
    public var isDone: Bool

    public init(
        id: String,
        kind: Kind,
        sourceID: UUID,
        title: String,
        text: String,
        date: Date,
        names: [String] = [],
        isDone: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.sourceID = sourceID
        self.title = title
        self.text = text
        self.date = date
        self.names = names
        self.isDone = isDone
    }
}

/// Answers questions about what is stored. Totals, contact details and counts are
/// worked out here by rule; everything else is found by plain word matching, so
/// every answer can be traced to the facts it came from.
public enum Knowledge: Sendable {

    // MARK: - What is searched

    /// A scanned business card, as the app keeps it.
    public struct Card: Equatable, Sendable {
        public var id: UUID
        public var fields: CardFields
        public var scannedAt: Date

        public init(id: UUID, fields: CardFields, scannedAt: Date) {
            self.id = id
            self.fields = fields
            self.scannedAt = scannedAt
        }
    }

    /// Everything stored, in one value.
    public struct Library: Sendable {
        public var clients: [Client]
        public var notes: [ClientNote]
        public var cards: [Card]
        public var recaps: [Recap]
        public var items: [Item]
        public var ideas: [Idea]
        public var entries: [MoneyEntry]

        public init(
            clients: [Client] = [],
            notes: [ClientNote] = [],
            cards: [Card] = [],
            recaps: [Recap] = [],
            items: [Item] = [],
            ideas: [Idea] = [],
            entries: [MoneyEntry] = []
        ) {
            self.clients = clients
            self.notes = notes
            self.cards = cards
            self.recaps = recaps
            self.items = items
            self.ideas = ideas
            self.entries = entries
        }
    }

    public struct Match: Equatable, Sendable {
        public var fact: Fact
        public var score: Double

        public init(fact: Fact, score: Double) {
            self.fact = fact
            self.score = score
        }
    }

    /// A sentence made by rule, with the stored things it was worked out from.
    public struct RuleAnswer: Equatable, Sendable {
        public var sentence: String
        public var sources: [Fact]

        public init(sentence: String, sources: [Fact]) {
            self.sentence = sentence
            self.sources = sources
        }
    }

    /// A transcript is cut into passages of about this many characters, so one can be found and read out.
    static let passageCharacters = 280

    // MARK: - Facts

    /// Every stored thing as facts. A recap gives one fact per summary point, one per
    /// action and one per transcript passage.
    public static func facts(from library: Library) -> [Fact] {
        var facts: [Fact] = []
        var owners: [UUID: Client] = [:]
        for client in library.clients {
            owners[client.id] = client
            facts.append(fact(for: client))
        }
        for note in library.notes {
            guard let client = owners[note.clientID] else { continue }
            facts.append(Fact(
                id: "client-note-\(note.id.uuidString)", kind: .clientNote, sourceID: client.id,
                title: "Note on \(client.name)", text: note.text, date: note.createdAt,
                names: names(client.name, client.company)))
        }
        for card in library.cards {
            facts.append(fact(for: card))
        }
        for recap in library.recaps {
            let key = recap.id.uuidString
            for (index, point) in recap.summary.enumerated() {
                facts.append(Fact(
                    id: "recap-\(key)-point-\(index)", kind: .recapPoint, sourceID: recap.id,
                    title: recap.title, text: point, date: recap.startedAt))
            }
            for (index, action) in recap.actions.enumerated() {
                facts.append(Fact(
                    id: "recap-\(key)-action-\(index)", kind: .recapAction, sourceID: recap.id,
                    title: recap.title, text: action, date: recap.startedAt,
                    isDone: recap.doneActions.contains(index)))
            }
            let passages = Chunker.chunks(of: recap.transcript, maxCharacters: passageCharacters)
            for (index, passage) in passages.enumerated() {
                facts.append(Fact(
                    id: "recap-\(key)-passage-\(index)", kind: .recapPassage, sourceID: recap.id,
                    title: recap.title, text: passage, date: recap.startedAt))
            }
        }
        for item in library.items {
            let key = item.id.uuidString
            switch item.kind {
            case .note:
                facts.append(Fact(
                    id: "note-\(key)", kind: .note, sourceID: item.id,
                    title: "Note", text: item.title, date: item.createdAt))
            case .reminder:
                facts.append(Fact(
                    id: "reminder-\(key)", kind: .reminder, sourceID: item.id,
                    title: "Reminder", text: item.title, date: item.due ?? item.createdAt,
                    isDone: item.doneAt != nil))
            case .meeting:
                facts.append(Fact(
                    id: "meeting-\(key)", kind: .meeting, sourceID: item.id,
                    title: "Meeting", text: item.title, date: item.due ?? item.createdAt,
                    isDone: item.doneAt != nil))
            }
        }
        for idea in library.ideas {
            facts.append(Fact(
                id: "idea-\(idea.id.uuidString)", kind: .idea, sourceID: idea.id,
                title: "Idea", text: idea.text, date: idea.createdAt, isDone: idea.done))
        }
        for entry in library.entries {
            facts.append(fact(for: entry))
        }
        return facts
    }

    private static func fact(for client: Client) -> Fact {
        Fact(
            id: "client-\(client.id.uuidString)", kind: .client, sourceID: client.id,
            title: client.name,
            text: contactLine(
                name: client.name, role: nil, company: client.company,
                phones: [client.phone ?? ""], emails: [client.email ?? ""],
                website: nil, address: client.address),
            date: client.createdAt, names: names(client.name, client.company))
    }

    private static func fact(for card: Card) -> Fact {
        let fields = card.fields
        let heading = fields.name ?? fields.company ?? "Card"
        return Fact(
            id: "card-\(card.id.uuidString)", kind: .card, sourceID: card.id,
            title: heading,
            text: contactLine(
                name: heading, role: fields.title, company: fields.name == nil ? nil : fields.company,
                phones: fields.phones, emails: fields.emails,
                website: fields.website, address: fields.address),
            date: card.scannedAt, names: names(fields.name, fields.company))
    }

    private static func fact(for entry: MoneyEntry) -> Fact {
        let amount = MoneyPhrases.rupees(entry.paise)
        var text: String
        if entry.isIncome {
            text = entry.note.isEmpty ? "Received \(amount)" : "Received \(amount) from \(entry.note)"
        } else {
            text = entry.note.isEmpty ? "Spent \(amount)" : "Spent \(amount) on \(entry.note)"
        }
        text += ". Category: \(entry.category.name)."
        return Fact(
            id: "money-\(entry.id.uuidString)", kind: .money, sourceID: entry.id,
            title: entry.isIncome ? "Received" : "Spent", text: text, date: entry.date)
    }

    /// "Rao family. Company: Lumen Foods. Phone: 98250 12345." The labels are words
    /// a question would use, so "Rao's company" finds this line.
    private static func contactLine(
        name: String, role: String?, company: String?, phones: [String], emails: [String],
        website: String?, address: String?
    ) -> String {
        var parts = [flat(name)]
        func add(_ label: String, _ value: String?) {
            let clean = flat(value ?? "")
            if !clean.isEmpty { parts.append("\(label): \(clean)") }
        }
        add("Role", role)
        add("Company", company)
        add("Phone", phones.map(flat).filter { !$0.isEmpty }.joined(separator: ", "))
        add("Email", emails.map(flat).filter { !$0.isEmpty }.joined(separator: ", "))
        add("Website", website)
        add("Address", address)
        return parts.joined(separator: ". ") + "."
    }

    private static func names(_ name: String?, _ company: String?) -> [String] {
        [name, company].compactMap { $0 }.map(flat).filter { !$0.isEmpty }
    }

    /// One line, single spaces, no full stop at the end.
    private static func flat(_ text: String) -> String {
        let line = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
        return line.trimmingCharacters(in: CharacterSet(charactersIn: " ."))
    }

    // MARK: - Search

    /// Words that say nothing about what is being asked.
    private static let stopWords: Set<String> = [
        "what", "whats", "who", "whos", "whom", "whose", "when", "where", "wheres", "which", "how",
        "why", "s", "t", "is", "are", "was", "were", "be", "been", "am", "do", "does", "did", "done",
        "have", "has", "had", "i", "me", "my", "mine", "we", "us", "our", "you", "your", "he", "she",
        "they", "them", "his", "her", "their", "it", "its", "this", "that", "these", "those", "there",
        "the", "a", "an", "and", "or", "but", "of", "on", "in", "at", "for", "to", "from", "with",
        "by", "as", "about", "regarding", "into", "any", "anything", "something", "everything",
        "some", "all", "much", "many", "say", "says", "said", "saying", "tell", "told", "know",
        "known", "mention", "mentioned", "talk", "talked", "discuss", "discussed", "speak", "spoke",
        "ask", "asked", "decide", "decided", "agree", "agreed", "happen", "happened",
        "note", "noted", "notes", "idea", "ideas", "client",
        "clients", "get", "got", "give", "show", "find", "can", "could", "would", "will", "please",
        "jarvis", "hey", "ok", "okay", "ever", "yet", "so", "then", "just",
        "last", "latest", "recent", "recently", "previous", "meeting", "meetings", "recap", "recaps",
        "follow", "up", "ups", "followup", "followups", "action", "actions", "item", "items", "open",
        "today", "yesterday", "week", "month", "time",
    ]

    /// The facts that answer a question, best first. Scoring, in points:
    /// 6 when a person or company named in the question owns the fact and 5 when the
    /// name is only written in it; 2 for each other content word they share; up to 1
    /// for being recent; half a point off a transcript passage, since a summary line
    /// says the same thing shorter. A question that names someone only gets facts
    /// about them. One that names nobody needs two thirds of its content words in the
    /// fact, so nothing is returned on a weak overlap. "The last meeting" means the
    /// newest recap, and "follow-ups" means recap actions not yet ticked.
    public static func search(_ question: String, in facts: [Fact], now: Date, limit: Int = 4) -> [Match] {
        let asked = words(question)
        let content = asked.filter { !stopWords.contains($0) }
        let wantsActions = asksForActions(asked)
        let wantsLatest = asksForLatestRecap(asked)
        if content.isEmpty && !wantsActions && !wantsLatest { return [] }

        var directory: Set<String> = []
        for fact in facts {
            for name in fact.names { directory.formUnion(ClientMatch.words(name)) }
        }
        // Each named word with the saved spellings it may stand for ("Mehra" for "Mehta").
        var named: [(spoken: String, saved: Set<String>)] = []
        var topics: Set<String> = []
        for word in content {
            let saved = directory.filter { ClientMatch.similar(word, $0) }
            if saved.isEmpty {
                topics.insert(stem(word))
            } else {
                named.append((word, saved))
            }
        }
        let needed = max(1, (topics.count * 2 + 2) / 3)

        var found: [(match: Match, order: Int)] = []
        for (order, fact) in facts.enumerated() {
            let isRecap = fact.kind == .recapPoint || fact.kind == .recapAction || fact.kind == .recapPassage
            if wantsActions && (fact.kind != .recapAction || fact.isDone) { continue }
            if wantsLatest && !isRecap { continue }

            let written = Set(words(fact.title + " " + fact.text))
            var score = 0.0
            if !named.isEmpty {
                var owner: Set<String> = []
                for name in fact.names { owner.formUnion(ClientMatch.words(name)) }
                for name in named {
                    if !owner.isDisjoint(with: name.saved) {
                        score += 6
                    } else if written.contains(name.spoken) || !written.isDisjoint(with: name.saved) {
                        score += 5
                    }
                }
                if score == 0 { continue }
            }
            let shared = topics.intersection(written.map(stem)).count
            if named.isEmpty && !wantsActions && !wantsLatest && shared < needed { continue }
            // Without a matching word, a passage of the last meeting says nothing the summary does not.
            if wantsLatest && fact.kind == .recapPassage && shared == 0 { continue }

            score += Double(shared) * 2
            score += recency(of: fact.date, now: now)
            switch fact.kind {
            case .recapPoint where wantsLatest: score += 4
            case .recapAction where wantsLatest || wantsActions: score += 3
            case .recapPassage: score -= 0.5
            default: break
            }
            found.append((Match(fact: fact, score: score), order))
        }

        if wantsLatest, let newest = found.map({ $0.match.fact }).max(by: { $0.date < $1.date }) {
            found = found.filter { $0.match.fact.sourceID == newest.sourceID }
        }
        found.sort { a, b in
            if a.match.score != b.match.score { return a.match.score > b.match.score }
            return a.order < b.order
        }
        return found.prefix(max(0, limit)).map { $0.match }
    }

    /// 1 for now or later, falling to 0 at ninety days old.
    private static func recency(of date: Date, now: Date) -> Double {
        let days = now.timeIntervalSince(date) / 86_400
        return min(1, max(0, 1 - days / 90))
    }

    private static func asksForActions(_ asked: [String]) -> Bool {
        if asked.contains("followup") || asked.contains("followups") { return true }
        if asked.contains("actions") || containsPair(asked, "action", "items") { return true }
        return containsPair(asked, "follow", "up") || containsPair(asked, "follow", "ups")
    }

    private static func asksForLatestRecap(_ asked: [String]) -> Bool {
        let latest = asked.contains { ["last", "latest", "recent", "previous"].contains($0) }
        let recap = asked.contains { ["meeting", "recap", "discussion"].contains($0) }
        return latest && recap
    }

    private static func containsPair(_ asked: [String], _ first: String, _ second: String) -> Bool {
        for index in asked.indices.dropLast() where asked[index] == first && asked[index + 1] == second {
            return true
        }
        return false
    }

    /// Lowercased words in order; "Rao's" gives "rao" and "s".
    static func words(_ text: String) -> [String] {
        text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }

    /// A rough root, so "pricing", "prices" and "price" meet, and "decided" meets "decide".
    static func stem(_ word: String) -> String {
        var root = word
        for ending in ["ing", "ed", "es", "s"] where root.hasSuffix(ending) && root.count - ending.count >= 3 {
            if ending == "s" && root.hasSuffix("ss") { break }
            root = String(root.dropLast(ending.count))
            break
        }
        if root.count >= 4 && root.hasSuffix("e") { root.removeLast() }
        return root
    }

    // MARK: - Answers by rule

    /// A ready sentence for the questions the model must never touch: a money total
    /// for a period, how many of something there are, and a phone number, email or
    /// address for a named person. Nil for every other question.
    public static func ruleAnswer(
        _ question: String,
        in library: Library,
        now: Date,
        calendar: Calendar
    ) -> RuleAnswer? {
        let asked = words(question)
        if let answer = moneyAnswer(question, asked: asked, entries: library.entries, now: now, calendar: calendar) {
            return answer
        }
        if let answer = countAnswer(asked, in: library) { return answer }
        return contactAnswer(asked, in: library)
    }

    private static let spendWords: Set<String> = ["spend", "spent", "spending", "expense", "expenses"]
    private static let receiveWords: Set<String> = [
        "receive", "received", "earn", "earned", "earning", "earnings", "income",
    ]
    /// Words a total may carry besides its category and its period.
    private static let totalFiller: Set<String> = [
        "total", "altogether", "overall", "far", "money", "rupees", "amount", "till", "now", "other",
    ]

    /// "This month you spent ₹4,200 on travel." / "Nothing received last month."
    /// Periods: today, yesterday, this week, last week, this month, last month.
    private static func moneyAnswer(
        _ question: String, asked: [String], entries: [MoneyEntry], now: Date, calendar: Calendar
    ) -> RuleAnswer? {
        let spent = asked.contains { spendWords.contains($0) }
        let received = asked.contains { receiveWords.contains($0) }
        guard spent != received else { return nil }
        let asks = asked.contains("what") || asked.contains("whats") || asked.contains("total")
            || containsPair(asked, "how", "much")
        // A sentence with an amount in it is an entry being saved, not a question.
        guard asks, MoneyRules.amount(in: question) == nil else { return nil }
        // Any other word ("Rao", "December", "year") asks for something a plain total
        // would answer wrongly, so the question goes to the search instead.
        let plain = asked.allSatisfy { word in
            stopWords.contains(word) || spendWords.contains(word) || receiveWords.contains(word)
                || totalFiller.contains(word) || MoneyRules.category(for: word, isIncome: received) != .other
        }
        guard plain else { return nil }

        let span = period(asked, now: now, calendar: calendar)
        let category = MoneyRules.category(for: question, isIncome: received)
        let wholePeriod = category == .other && !asked.contains("other")
        // "on chocolate" is that word alone, not all of Food.
        let named = asked.filter {
            !stopWords.contains($0) && !totalFiller.contains($0) && MoneyRules.category(for: $0) != .other
        }
        let topic: String? = received || named.isEmpty || named.contains(category.rawValue)
            ? nil : named.joined(separator: " ")
        let counted = entries
            .filter { $0.isIncome == received && $0.date >= span.interval.start && $0.date < span.interval.end }
            .filter { entry in
                if let topic { return MoneyWords.covers(topic, entry.note) }
                return wholePeriod || entry.category == category
            }
            .sorted { $0.paise > $1.paise }
        let total = counted.reduce(0) { $0 + $1.paise }

        let verb = received ? "received" : "spent"
        let link = received ? "from" : "on"
        let about = wholePeriod ? "" : " \(link) \(topic ?? category.name.lowercased())"
        let sentence = total == 0
            ? "Nothing \(verb)\(about) \(span.name)."
            : "\(capitalized(span.name)) you \(verb) \(MoneyPhrases.rupees(total))\(about)."
        return RuleAnswer(sentence: sentence, sources: counted.prefix(4).map { fact(for: $0) })
    }

    /// The days a money question covers. With no period said, this month.
    private static func period(_ asked: [String], now: Date, calendar: Calendar) -> (name: String, interval: DateInterval) {
        let today = calendar.startOfDay(for: now)
        func days(from start: Date, _ count: Int) -> DateInterval {
            DateInterval(start: start, end: calendar.date(byAdding: .day, value: count, to: start) ?? start)
        }
        if asked.contains("today") { return ("today", days(from: today, 1)) }
        if asked.contains("yesterday") {
            return ("yesterday", days(from: calendar.date(byAdding: .day, value: -1, to: today) ?? today, 1))
        }
        if asked.contains("week") {
            // The week runs Monday to Sunday, whatever the phone's region says.
            let last = containsPair(asked, "last", "week") || containsPair(asked, "previous", "week")
            let sinceMonday = (calendar.component(.weekday, from: today) + 5) % 7 + (last ? 7 : 0)
            let monday = calendar.date(byAdding: .day, value: -sinceMonday, to: today) ?? today
            return (last ? "last week" : "this week", days(from: monday, 7))
        }
        let last = containsPair(asked, "last", "month") || containsPair(asked, "previous", "month")
        let start = MoneyMath.month(last ? -1 : 0, from: now, calendar: calendar)
        let end = calendar.date(byAdding: .month, value: 1, to: start) ?? start
        return (last ? "last month" : "this month", DateInterval(start: start, end: end))
    }

    /// "You have 12 clients." / "You have one scanned card." / "You have no open ideas yet."
    private static func countAnswer(_ asked: [String], in library: Library) -> RuleAnswer? {
        guard containsPair(asked, "how", "many") else { return nil }
        let count: Int
        let noun: String
        if asked.contains("clients") || asked.contains("client") {
            count = library.clients.count
            noun = "client"
        } else if asked.contains("cards") || asked.contains("card") {
            count = library.cards.count
            noun = "scanned card"
        } else if asked.contains("ideas") || asked.contains("idea") {
            count = library.ideas.filter { !$0.done }.count
            noun = "open idea"
        } else if asksForActions(asked) {
            count = library.recaps.reduce(0) { sum, recap in
                sum + recap.actions.indices.filter { !recap.doneActions.contains($0) }.count
            }
            noun = "open follow-up"
        } else if asked.contains("recaps") || asked.contains("recorded") {
            count = library.recaps.count
            noun = "recorded meeting"
        } else {
            return nil
        }
        switch count {
        case 0: return RuleAnswer(sentence: "You have no \(noun)s yet.", sources: [])
        case 1: return RuleAnswer(sentence: "You have one \(noun).", sources: [])
        default: return RuleAnswer(sentence: "You have \(count) \(noun)s.", sources: [])
        }
    }

    /// Words a contact question is made of besides the name. Anything else in the
    /// sentence ("say", "about") means it is not a plain lookup.
    private static let contactFiller: Set<String> = [
        "what", "whats", "where", "wheres", "s", "is", "are", "the", "a", "of", "for", "does", "do",
        "i", "have", "my", "me", "give", "tell", "get", "show", "find", "please", "jarvis", "hey",
        "can", "you", "his", "her", "their", "work", "live", "based", "located",
    ]
    private static let phoneWords: Set<String> = ["number", "phone", "mobile", "whatsapp", "contact"]
    private static let emailWords: Set<String> = ["email", "mail", "e", "id"]
    private static let addressWords: Set<String> = ["address", "office", "location"]

    /// "Dharmesh Patel's number is 98250 12345." / "I don't have an email for Rao family."
    /// Clients are looked in first, then scanned cards. Nil when nobody saved is named.
    private static func contactAnswer(_ asked: [String], in library: Library) -> RuleAnswer? {
        let field: String
        if asked.contains("email") || asked.contains("mail") {
            field = "email"
        } else if asked.contains(where: { ["number", "phone", "mobile"].contains($0) }) {
            field = "number"
        } else if asked.first == "where" || asked.first == "wheres" || !addressWords.isDisjoint(with: asked) {
            field = "address"
        } else {
            return nil
        }
        let rest = asked.filter {
            !contactFiller.contains($0) && !phoneWords.contains($0) && !emailWords.contains($0)
                && !addressWords.contains($0)
        }
        // Titles such as "Mr" are dropped, as they are when a client is matched.
        let spoken = ClientMatch.words(rest.joined(separator: " "))
        guard !spoken.isEmpty else { return nil }

        let fromCards = library.cards.map { card in
            Client(
                id: card.id, name: card.fields.name ?? card.fields.company ?? "",
                company: card.fields.company, phone: card.fields.phones.first,
                email: card.fields.emails.first, address: card.fields.address, createdAt: card.scannedAt)
        }
        let cardFacts = Dictionary(library.cards.map { ($0.id, fact(for: $0)) }, uniquingKeysWith: { first, _ in first })

        var people: [Client] = []
        var everyone: [Client] = []
        for group in [library.clients, fromCards] {
            // Every word left must belong to the person's name or company.
            let fitting = group.filter { person in
                let known = ClientMatch.words(person.name) + ClientMatch.words(person.company ?? "")
                return spoken.allSatisfy { word in known.contains { ClientMatch.similar(word, $0) } }
            }
            everyone += fitting
            if let best = ClientMatch.best(spoken.joined(separator: " "), in: fitting) { people.append(best) }
        }
        guard let first = people.first else { return nil }
        // Reading out the wrong Patel's number is worse than asking.
        let rivals = ReachRules.rivals(spoken.joined(separator: " "), among: everyone)
        if !rivals.isEmpty { return RuleAnswer(sentence: ReachRules.whichOne(rivals), sources: []) }

        func value(_ person: Client) -> String {
            switch field {
            case "email": return flat(person.email ?? "")
            case "number": return flat(person.phone ?? "")
            default: return flat(person.address ?? "")
            }
        }
        func source(_ person: Client) -> Fact {
            cardFacts[person.id] ?? fact(for: person)
        }
        if let person = people.first(where: { !value($0).isEmpty }) {
            return RuleAnswer(sentence: "\(person.name)'s \(field) is \(value(person)).", sources: [source(person)])
        }
        let article = field == "number" ? "a" : "an"
        return RuleAnswer(sentence: "I don't have \(article) \(field) for \(first.name).", sources: [source(first)])
    }

    // MARK: - Telling a question from a command

    private static let leadFillers: Set<String> = ["hey", "ok", "okay", "jarvis", "please", "so", "and"]

    /// Openings of a question about stored knowledge, as whole words.
    private static let questionLeads = [
        "what", "whats", "who", "whos", "whose", "where", "wheres", "which",
        "when did", "when was", "when were", "how much", "how many",
        "did", "do i", "do we", "does", "have i", "have we", "has",
        "is there", "are there", "was there",
        "tell me about", "tell me what", "tell me who", "tell me how much", "anything about",
    ]

    /// Openings that ask about the day, the clock or the assistant; the reminder flow answers those.
    private static let otherLeads = [
        "what s next", "whats next", "what is next", "what s on", "whats on", "what is on",
        "what do i have", "what have i got", "what s up", "whats up",
        "what time", "what s the time", "whats the time", "what is the time",
        "what day", "what date", "what s the date", "whats the date", "what is the date",
        "what s today", "what is today", "what s tomorrow", "what is tomorrow",
        "what meetings", "what reminders", "which meetings", "which reminders",
        "how many meetings", "how many reminders",
        "do i have anything", "do i have a meeting", "do i have any meeting", "do i have any meetings",
        "do i have meetings", "do i have reminders", "do i have a call", "do i have any calls", "do we have",
        "have i got", "is there anything", "is there a meeting", "are there any", "what s happening",
        "whats happening", "what is happening", "what am i doing", "what s due", "whats due", "what is due",
        "what s my first", "what is my first", "what s my next", "what is my next", "whats my next",
        "do i have a reminder", "do i have any reminder", "do i have any reminders", "do i have time",
        "where am i", "who am i", "who are you", "what are you", "what can you",
        "what s your", "whats your", "what is your", "what s the weather", "what is the weather",
    ]

    /// True only for a sentence that clearly asks about stored knowledge. A command
    /// ("remind me...", "add client...", "call Rao", "start meeting") is never a question,
    /// and neither is a question about the schedule, which `Query` answers.
    public static func isQuestion(_ text: String) -> Bool {
        if isCommand(text) { return false }
        var asked = words(text.replacingOccurrences(of: "\u{2019}", with: "'"))
        while let first = asked.first, leadFillers.contains(first) { asked.removeFirst() }
        guard asked.count >= 3 else { return false }
        if asked.contains("remind") || asked.contains("schedule") || asked.contains("calendar")
            || asked.contains("agenda")
        {
            return false
        }
        if containsPair(asked, "next", "meeting") || containsPair(asked, "next", "reminder") { return false }

        let line = asked.joined(separator: " ")
        func opens(_ lead: String) -> Bool { line == lead || line.hasPrefix(lead + " ") }
        // "How many meetings have I recorded" is about recaps, not the day.
        if !asked.contains("recorded") && otherLeads.contains(where: opens) { return false }
        return questionLeads.contains(where: opens)
    }

    /// True when one of the command parsers claims the sentence. A client brief and
    /// the month's money total are questions, so those two do not count.
    private static func isCommand(_ text: String) -> Bool {
        if RecapCommand.parse(text) != nil || CaptureCommand.parse(text) != nil { return true }
        if PlaceCommand.parse(text) != nil || IdeaCommand.parse(text) != nil { return true }
        if ReachCommand.parse(text) != nil { return true }
        if let money = MoneyCommand.parse(text), money != .monthTotal { return true }
        guard let client = ClientCommand.parse(text) else { return false }
        if case .brief = client { return false }
        return true
    }

    // MARK: - Wording

    private static let monthNames = [
        "January", "February", "March", "April", "May", "June",
        "July", "August", "September", "October", "November", "December",
    ]

    /// "today", "yesterday", "tomorrow", "12 December", and "12 December 2025" in another year.
    public static func datePhrase(_ date: Date, now: Date, calendar: Calendar) -> String {
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)
        ).day ?? 0
        switch days {
        case 0: return "today"
        case -1: return "yesterday"
        case 1: return "tomorrow"
        default: break
        }
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let month = monthNames[((parts.month ?? 1) - 1) % 12]
        let phrase = "\(parts.day ?? 1) \(month)"
        if parts.year == calendar.component(.year, from: now) { return phrase }
        return "\(phrase) \(parts.year ?? 0)"
    }

    /// When a fact is from: its day, and the clock too for a reminder or a meeting.
    public static func whenPhrase(for fact: Fact, now: Date, calendar: Calendar) -> String {
        let day = datePhrase(fact.date, now: now, calendar: calendar)
        guard fact.kind == .reminder || fact.kind == .meeting else { return day }
        return "\(day) at \(Phrases.clockPhrase(fact.date, calendar: calendar))"
    }

    /// One fact as a line for the model, its date written out here so the model never works one out.
    /// "Note on Rao family, 12 December: wants monthly review."
    public static func line(for fact: Fact, now: Date, calendar: Calendar) -> String {
        switch fact.kind {
        case .client: return "Client: \(fact.text)"
        case .card: return "Business card: \(fact.text)"
        default: return "\(fact.title), \(whenPhrase(for: fact, now: now, calendar: calendar)): \(closed(fact.text))"
        }
    }

    /// One fact read aloud as it stands, for when the model cannot word an answer.
    /// "From your note on Rao family, 12 December: wants monthly review."
    public static func readOut(_ fact: Fact, now: Date, calendar: Calendar) -> String {
        let when = whenPhrase(for: fact, now: now, calendar: calendar)
        let lead: String
        switch fact.kind {
        case .client, .card:
            return closed(fact.text)
        case .clientNote:
            lead = "From your note on \(fact.names.first ?? "a client")"
        case .recapPoint:
            lead = "From \(fact.title)"
        case .recapAction:
            lead = "A follow-up from \(fact.title)"
        case .recapPassage:
            lead = "Said in \(fact.title)"
        case .note:
            lead = "From your note"
        case .idea:
            lead = "From your idea"
        case .reminder:
            lead = "Your reminder"
        case .meeting:
            lead = "Your meeting"
        case .money:
            lead = "From your money entries"
        }
        return "\(lead), \(when): \(closed(fact.text))"
    }

    /// At most `limit` words, so a spoken answer stays short.
    public static func shortened(_ sentence: String, words limit: Int = 40) -> String {
        let parts = sentence.split(whereSeparator: { $0.isWhitespace })
        guard parts.count > limit else { return parts.joined(separator: " ") }
        let cut = parts.prefix(max(1, limit)).joined(separator: " ")
        return closed(cut.trimmingCharacters(in: CharacterSet(charactersIn: ",;:-")))
    }

    /// True when every number in `sentence` is written in `source`, digit for digit.
    /// A model's answer that fails this is not spoken.
    public static func numbersHold(in sentence: String, from source: String) -> Bool {
        Set(numbers(in: sentence)).isSubset(of: Set(numbers(in: source)))
    }

    /// Runs of digits, with the commas of "1,25,000" taken out first.
    private static func numbers(in text: String) -> [String] {
        var runs: [String] = []
        var current = ""
        let characters = Array(text)
        for (index, character) in characters.enumerated() {
            if character.isASCII && character.isNumber {
                current.append(character)
                continue
            }
            let betweenDigits = character == "," && !current.isEmpty && index + 1 < characters.count
                && characters[index + 1].isASCII && characters[index + 1].isNumber
            if betweenDigits { continue }
            if !current.isEmpty { runs.append(current) }
            current = ""
        }
        if !current.isEmpty { runs.append(current) }
        return runs
    }

    /// The text ending in exactly one full stop, unless it already ends a sentence.
    private static func closed(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = trimmed.last else { return trimmed }
        return ".!?\u{2026}".contains(last) ? trimmed : trimmed + "."
    }

    private static func capitalized(_ text: String) -> String {
        guard let first = text.first else { return text }
        return String(first).uppercased() + text.dropFirst()
    }
}
