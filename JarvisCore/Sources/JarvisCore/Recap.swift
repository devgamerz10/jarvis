import Foundation

/// One recorded meeting. Text only: the audio is never kept.
public struct Recap: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var startedAt: Date
    public var endedAt: Date
    public var transcript: String
    /// Summary bullets, at most six. Empty when the summary could not be made.
    public var summary: [String]
    public var actions: [String]
    /// Indexes into `actions` that have been ticked.
    public var doneActions: Set<Int>
    /// A plain sentence for the screen when something went wrong (no summary).
    public var note: String?
    /// Who said what. All empty for meetings saved before voices were told apart.
    public var speakers: [RecapSpeaker]
    public var lines: [RecapLine]
    public var sound: [RecapBar]
    public var promises: [RecapPromise]

    public init(
        id: UUID = UUID(),
        title: String,
        startedAt: Date,
        endedAt: Date,
        transcript: String,
        summary: [String] = [],
        actions: [String] = [],
        doneActions: Set<Int> = [],
        note: String? = nil,
        speakers: [RecapSpeaker] = [],
        lines: [RecapLine] = [],
        sound: [RecapBar] = [],
        promises: [RecapPromise] = []
    ) {
        self.id = id
        self.title = title
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.transcript = transcript
        self.summary = summary
        self.actions = actions
        self.doneActions = doneActions
        self.note = note
        self.speakers = speakers
        self.lines = lines
        self.sound = sound
        self.promises = promises
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, startedAt, endedAt, transcript, summary, actions, doneActions, note
        case speakers, lines, sound, promises
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        startedAt = try c.decode(Date.self, forKey: .startedAt)
        endedAt = try c.decode(Date.self, forKey: .endedAt)
        transcript = try c.decodeIfPresent(String.self, forKey: .transcript) ?? ""
        summary = try c.decodeIfPresent([String].self, forKey: .summary) ?? []
        actions = try c.decodeIfPresent([String].self, forKey: .actions) ?? []
        doneActions = try c.decodeIfPresent(Set<Int>.self, forKey: .doneActions) ?? []
        note = try c.decodeIfPresent(String.self, forKey: .note)
        speakers = try c.decodeIfPresent([RecapSpeaker].self, forKey: .speakers) ?? []
        lines = try c.decodeIfPresent([RecapLine].self, forKey: .lines) ?? []
        sound = try c.decodeIfPresent([RecapBar].self, forKey: .sound) ?? []
        promises = try c.decodeIfPresent([RecapPromise].self, forKey: .promises) ?? []
    }

    /// Whole seconds between start and end, never negative.
    public var durationSeconds: Int {
        max(0, Int(endedAt.timeIntervalSince(startedAt)))
    }
}

// MARK: - Commands

public enum RecapCommand: Equatable, Sendable {
    case start(title: String?)
    case stop

    private static let fillers: Set<String> = ["jarvis", "hey", "ok", "okay", "please", "now", "so"]
    private static let articles: Set<String> = ["the", "a", "my", "this", "our"]
    private static let titleLeads: Set<String> = ["for", "about", "on", "called", "named", "titled"]
    private static let timeWords: Set<String> = [
        "tomorrow", "tonight", "today", "am", "pm", "oclock", "o'clock", "minutes", "minute", "hours", "hour",
    ]

    /// Reads "start meeting", "start meeting recap for Rao review", "record the meeting",
    /// "stop meeting", "end meeting". Case-insensitive. Anything else is nil.
    public static func parse(_ text: String) -> RecapCommand? {
        var words = tokens(text)
        while let first = words.first, fillers.contains(first.lowercased()) { words.removeFirst() }
        while let last = words.last, fillers.contains(last.lowercased()) { words.removeLast() }
        guard !words.isEmpty else { return nil }
        let lower = words.map { $0.lowercased() }

        if let stop = parseStop(lower) { return stop }
        guard let restStart = startOpening(lower) else { return nil }
        return parseTitle(Array(words[restStart...]))
    }

    private static func parseStop(_ lower: [String]) -> RecapCommand? {
        guard let verb = lower.first, ["stop", "end", "finish"].contains(verb) else { return nil }
        var rest = Array(lower.dropFirst())
        if rest.first == "recording" || rest.first == "transcribing" {
            rest.removeFirst()
            if rest.isEmpty { return verb == "stop" ? .stop : nil }
        }
        if let first = rest.first, articles.contains(first) { rest.removeFirst() }
        if rest == ["meeting"] || rest == ["meeting", "recap"] || rest == ["meeting", "recording"]
            || rest == ["recap"]
        {
            return .stop
        }
        return nil
    }

    /// The index where the title words begin, or nil when this is not a start command.
    private static func startOpening(_ lower: [String]) -> Int? {
        var i = 0
        func at(_ index: Int) -> String? { index < lower.count ? lower[index] : nil }

        if at(0) == "start" || at(0) == "begin" {
            i = 1
            if at(i) == "recording" || at(i) == "transcribing" {
                i += 1
                if let word = at(i), articles.contains(word) { i += 1 }
                guard at(i) == "meeting" else { return nil }
                return i + 1
            }
            if let word = at(i), articles.contains(word) { i += 1 }
            if at(i) == "meeting" {
                i += 1
                if at(i) == "recap" || at(i) == "recording" || at(i) == "transcript" { i += 1 }
                return i
            }
            if at(i) == "recap" { return i + 1 }
            return nil
        }
        if at(0) == "record" || at(0) == "transcribe" {
            i = 1
            if let word = at(i), articles.contains(word) { i += 1 }
            guard at(i) == "meeting" else { return nil }
            return i + 1
        }
        return nil
    }

    private static func parseTitle(_ rest: [String]) -> RecapCommand? {
        guard let lead = rest.first?.lowercased() else { return .start(title: nil) }
        let lowerRest = rest.map { $0.lowercased() }
        if mentionsTime(lowerRest) { return nil }
        let body = Array(rest.dropFirst())
        guard !body.isEmpty else { return nil }
        if titleLeads.contains(lead) {
            return .start(title: capitalized(body.joined(separator: " ")))
        }
        if lead == "with" {
            return .start(title: "Meeting with " + body.joined(separator: " "))
        }
        return nil
    }

    /// "at 4", "in 10 minutes", "tomorrow": this is about a future meeting, not a recording.
    private static func mentionsTime(_ lower: [String]) -> Bool {
        for (index, word) in lower.enumerated() {
            if timeWords.contains(word) { return true }
            if word == "at", index + 1 < lower.count, let first = lower[index + 1].first, first.isNumber {
                return true
            }
            if let first = word.first, first.isNumber, word.hasSuffix("am") || word.hasSuffix("pm") {
                return true
            }
        }
        return false
    }

    /// Words with punctuation trimmed from their edges; inner apostrophes stay.
    private static func tokens(_ text: String) -> [String] {
        let edges = CharacterSet.punctuationCharacters.union(.symbols)
        return text.split(whereSeparator: { $0.isWhitespace })
            .map { String($0).trimmingCharacters(in: edges) }
            .filter { !$0.isEmpty }
    }

    private static func capitalized(_ text: String) -> String {
        guard let first = text.first else { return text }
        return String(first).uppercased() + text.dropFirst()
    }
}

// MARK: - Splitting a long transcript

public enum Chunker {
    /// Splits `text` into pieces of at most `maxCharacters`, breaking only at sentence
    /// ends. A sentence longer than the limit is split at word boundaries; a single
    /// word longer than the limit stays whole. Whitespace runs become one space.
    public static func chunks(of text: String, maxCharacters: Int) -> [String] {
        let limit = max(1, maxCharacters)
        var chunks: [String] = []
        var current = ""

        func add(_ piece: String) {
            if current.isEmpty {
                current = piece
            } else if current.count + 1 + piece.count <= limit {
                current += " " + piece
            } else {
                chunks.append(current)
                current = piece
            }
        }

        for sentence in sentences(of: text) {
            if sentence.count <= limit {
                add(sentence)
                continue
            }
            if !current.isEmpty {
                chunks.append(current)
                current = ""
            }
            for word in sentence.split(separator: " ") {
                add(String(word))
            }
            if !current.isEmpty {
                chunks.append(current)
                current = ""
            }
        }
        if !current.isEmpty { chunks.append(current) }
        return chunks
    }

    /// Sentences ending in ".", "!", "?" or "…" followed by a space or the end.
    static func sentences(of text: String) -> [String] {
        let words = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let enders: Set<Character> = [".", "!", "?", "\u{2026}"]
        let closers: Set<Character> = ["\"", "'", ")", "\u{201D}", "\u{2019}"]
        var result: [String] = []
        var current: [String] = []
        for word in words {
            current.append(word)
            var trimmed = Substring(word)
            while let last = trimmed.last, closers.contains(last) { trimmed = trimmed.dropLast() }
            if let last = trimmed.last, enders.contains(last) {
                result.append(current.joined(separator: " "))
                current = []
            }
        }
        if !current.isEmpty { result.append(current.joined(separator: " ")) }
        return result
    }
}

// MARK: - Tidying what the model gives back

public enum RecapMerge {
    /// Trims each line, removes list marks ("-", "•", "*", "1."), drops empty lines.
    public static func clean(_ lines: [String]) -> [String] {
        lines.compactMap { line -> String? in
            var text = line.trimmingCharacters(in: .whitespacesAndNewlines)
            while let first = text.first, "-•*\u{2013}\u{2014}".contains(first) {
                text = String(text.dropFirst()).trimmingCharacters(in: .whitespaces)
            }
            if let dot = text.firstIndex(where: { $0 == "." || $0 == ")" }),
                dot > text.startIndex,
                text[text.startIndex..<dot].allSatisfy({ $0.isNumber }),
                text.index(after: dot) < text.endIndex,
                text[text.index(after: dot)] == " "
            {
                text = String(text[text.index(after: dot)...]).trimmingCharacters(in: .whitespaces)
            }
            return text.isEmpty ? nil : text
        }
    }

    /// Cleans, then keeps the first of any lines that match once case, spacing and
    /// punctuation are ignored. Order is kept.
    public static func dedupe(_ lines: [String]) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for line in clean(lines) {
            let key = line.lowercased()
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            guard !key.isEmpty, !seen.contains(key) else { continue }
            seen.insert(key)
            result.append(line)
        }
        return result
    }
}

// MARK: - Words and numbers on screen

public enum RecapFormat {
    /// The live timer: "0:07", "12:05", "1:02:03".
    public static func clock(_ seconds: Int) -> String {
        let s = max(0, seconds)
        let hours = s / 3600
        let minutes = (s % 3600) / 60
        let rest = s % 60
        if hours > 0 {
            return "\(hours):\(twoDigits(minutes)):\(twoDigits(rest))"
        }
        return "\(minutes):\(twoDigits(rest))"
    }

    /// A saved meeting's length: "Under a minute", "42 min", "1 h", "1 h 5 min".
    public static func duration(_ seconds: Int) -> String {
        let minutes = max(0, seconds) / 60
        if minutes == 0 { return "Under a minute" }
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60
        let rest = minutes % 60
        return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
    }

    private static func twoDigits(_ n: Int) -> String {
        n < 10 ? "0\(n)" : "\(n)"
    }
}

public enum RecapTitle {
    /// The title when none was spoken: "Morning meeting", "Afternoon meeting", "Evening meeting".
    public static func fallback(startedAt: Date, calendar: Calendar) -> String {
        let hour = calendar.component(.hour, from: startedAt)
        if hour >= 5 && hour < 12 { return "Morning meeting" }
        if hour >= 12 && hour < 17 { return "Afternoon meeting" }
        return "Evening meeting"
    }
}

public enum RecapExport {
    /// The recap as plain text for the share sheet. `dateLine` is formatted by the app.
    public static func text(_ recap: Recap, dateLine: String) -> String {
        var lines: [String] = [recap.title, dateLine + ", " + RecapFormat.duration(recap.durationSeconds).lowercased()]
        if !recap.summary.isEmpty {
            lines.append("")
            lines.append("Summary")
            lines.append(contentsOf: recap.summary.map { "- " + $0 })
        }
        if !recap.actions.isEmpty {
            lines.append("")
            lines.append("Actions")
            for (index, action) in recap.actions.enumerated() {
                lines.append((recap.doneActions.contains(index) ? "- [x] " : "- [ ] ") + action)
            }
        }
        if !recap.promises.isEmpty {
            lines.append("")
            lines.append("Promises")
            for promise in recap.promises {
                let who = recap.speaker(of: promise)?.label ?? "Someone"
                let when = promise.when.map { ", " + $0 } ?? ""
                lines.append("- " + who + ": " + promise.text + when)
            }
        }
        if recap.hasVoices {
            lines.append("")
            lines.append("Who said what")
            for line in recap.lines {
                lines.append(recap.speaker(line.speaker).label + (line.sure ? ": " : " (?): ") + line.text)
            }
            return lines.joined(separator: "\n")
        }
        let transcript = recap.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        if !transcript.isEmpty {
            lines.append("")
            lines.append("Transcript")
            lines.append(transcript)
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - Sentences

public enum RecapPhrases: Sendable {
    public static let started = "Recording the meeting. Say stop meeting when you are done."
    public static let alreadyRecording = "Already recording."
    public static let notRecording = "No meeting is being recorded."
    public static let notSummarised = "Meeting saved. The transcript is kept, but I could not summarise it."
    public static let nothingHeard = "I heard nothing, so no meeting was saved."
    public static let noMicrophone = "I could not open the microphone."
    public static let stillSaving = "Still saving the last meeting."
    /// Shown on the recap when the model could not make a summary.
    public static let summaryUnavailable = "The summary could not be made on this phone. The transcript is saved."
    /// Shown beside the start control.
    public static let consent = "Tell everyone present that the meeting is being transcribed."

    /// "Meeting saved. 3 points and 2 actions." / "Meeting saved. 1 point and 1 action." /
    /// "Meeting saved. 4 points and no actions."
    public static func saved(points: Int, actions: Int) -> String {
        let pointWords = points == 1 ? "1 point" : "\(points) points"
        let actionWords: String
        switch actions {
        case 0: actionWords = "no actions"
        case 1: actionWords = "1 action"
        default: actionWords = "\(actions) actions"
        }
        return "Meeting saved. \(pointWords) and \(actionWords)."
    }
}
