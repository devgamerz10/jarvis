import Foundation

/// Something a person in the meeting said they would do. Who said it comes from the
/// line, so it follows when that line gets another name.
public struct RecapPromise: Codable, Equatable, Identifiable, Sendable {
    /// The line it was said in. A line holds one promise at most.
    public var line: Int
    public var text: String
    /// The day as said, in English ("on Friday"). Nil when none was said.
    public var when: String?
    public var id: Int { line }

    public init(line: Int, text: String, when: String? = nil) {
        self.line = line
        self.text = text
        self.when = when
    }

    /// When a reminder would ring: always after `now`.
    public func due(meetingEnded: Date, now: Date, calendar: Calendar) -> Date {
        FollowUp.suggestion(for: when ?? "", meetingEnded: meetingEnded, now: now, calendar: calendar).due
    }
}

/// The language model only points at lines and words the promise. Who made it and by
/// when come from the line itself, by rule.
public enum Promises: Sendable {
    static let system = """
        You find promises in a business meeting. Each line has a number, who spoke, and what they said \
        in Gujarati, with English words spelt in Gujarati letters. Some words are wrong. \
        A promise is when the speaker says they themselves will do something after the meeting: \
        send, pay, call, deliver, check or prepare something. \
        A price, an offer, a question, a wish or a condition is not a promise. \
        For each promise write the line number, a colon, and the task in two to five English words. \
        Leave out the day and the time. Keep amounts exactly as said. Most lines have no promise. \
        If there are none, write None.
        Example:
        4 | You | હું કાલે તમને ફોટા મોકલી દઈશ
        5 | Person 1 | ભાવ થોડો વધારે છે
        6 | Person 1 | હું સાંજે દસ હજાર મોકલાવું છું
        Answer:
        4: Send the photos
        6: Send 10,000
        """

    /// One prompt for each part of a long meeting. Shorter parts than the notes use: these
    /// instructions are longer, and both have to fit the model's 4,096 tokens.
    public static func prompts(for recap: Recap, maxCharacters: Int = 700) -> [String] {
        var parts: [String] = []
        var current = ""
        for line in recap.lines {
            let text = "\(line.id) | \(recap.speaker(line.speaker).label) | \(line.text)"
            if !current.isEmpty, current.count + text.count > maxCharacters {
                parts.append(current)
                current = ""
            }
            current += (current.isEmpty ? "" : "\n") + text
        }
        if !current.isEmpty { parts.append(current) }
        return parts.map { LocalNotes.chat(system: system, user: $0) }
    }

    /// Reads "4: Send the photos". Lines that do not exist are dropped.
    public static func read(_ answers: [String], recap: Recap, calendar: Calendar) -> [RecapPromise] {
        var found: [Int: RecapPromise] = [:]
        for row in answers.joined(separator: "\n").components(separatedBy: .newlines) {
            let plain = row.trimmingCharacters(in: CharacterSet(charactersIn: " -*•\t"))
            let digits = plain.prefix { $0.isASCII && $0.isNumber }
            let rest = plain.dropFirst(digits.count)
            guard let id = Int(digits), found[id] == nil,
                let line = recap.lines.first(where: { $0.id == id }),
                let mark = rest.first, ":|.)".contains(mark)
            else { continue }
            let task = String(rest.dropFirst()).trimmingCharacters(in: .whitespaces)
            let words = task.split(separator: " ").count
            let bare = task.lowercased().trimmingCharacters(in: .punctuationCharacters)
            guard words > 0, words <= 12, bare != "none", !Gujarati.isGujarati(task) else { continue }
            found[id] = RecapPromise(
                line: id, text: FollowUp.tidy(task),
                when: Gujarati.day(in: line.text, now: recap.endedAt, calendar: calendar))
        }
        return found.values.sorted { $0.line < $1.line }
    }
}

extension Gujarati {
    /// The day or time named in a sentence, in English ("on Friday"), or nil. Stricter than
    /// the answer to a question: an amount in the sentence must not become a time.
    static func day(in text: String, now: Date, calendar: Calendar) -> String? {
        let moment = takeTime(prepared(text), loose: false).moment
        guard moment.day != nil || moment.minutesAway != nil || moment.hour != nil else { return nil }
        if case .offset(let days)? = moment.day, days < 0 { return nil }
        let said = english(moment, Clock(now: now, calendar: calendar), guess: true)
        return said.isEmpty ? nil : said
    }
}
