import Foundation

/// A word and when it was said, in seconds from the start of the meeting.
public struct HeardWord: Equatable, Sendable {
    public let text: String
    public let at: Double

    public init(text: String, at: Double) {
        self.text = text
        self.at = at
    }

    /// Words from the speech model's pieces; a piece that starts with a space starts a
    /// word. `offset` is added to every time. When the times do not fit the text, the
    /// words are spread evenly from `start` over `length`.
    public static func words(
        text: String, tokens: [String], times: [Float], offset: Double, start: Double, length: Double
    ) -> [HeardWord] {
        let plain = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        var middles: [Double] = []
        if tokens.count == times.count {
            var first = 0.0
            var last = 0.0
            var letters = ""
            for (token, time) in zip(tokens, times) {
                let body = token.replacingOccurrences(of: "\u{2581}", with: " ")
                if body.hasPrefix(" "), !letters.isEmpty {
                    middles.append((first + last) / 2)
                    letters = ""
                }
                if letters.isEmpty { first = Double(time) }
                last = Double(time)
                letters += body.trimmingCharacters(in: .whitespaces)
            }
            if !letters.isEmpty { middles.append((first + last) / 2) }
        }
        if middles.count == plain.count {
            return zip(plain, middles).map { HeardWord(text: $0, at: offset + $1) }
        }
        return plain.enumerated().map { index, word in
            HeardWord(text: word, at: start + length * (Double(index) + 0.5) / Double(plain.count))
        }
    }
}

public struct RecapSpeaker: Codable, Equatable, Identifiable, Sendable {
    public var id: Int
    public var name: String?
    public var isMe: Bool
    public var seconds: Double

    public init(id: Int, name: String? = nil, isMe: Bool = false, seconds: Double = 0) {
        self.id = id
        self.name = name
        self.isMe = isMe
        self.seconds = seconds
    }

    public var isKnown: Bool { isMe || name != nil }
    public var label: String { isMe ? "You" : name ?? "Person \(id)" }
}

public struct RecapLine: Codable, Equatable, Identifiable, Sendable {
    public var id: Int
    public var speaker: Int
    public var start: Double
    public var end: Double
    public var text: String
    /// False when two voices fitted this line almost equally well.
    public var sure: Bool

    public init(id: Int, speaker: Int, start: Double, end: Double, text: String, sure: Bool = true) {
        self.id = id
        self.speaker = speaker
        self.start = start
        self.end = end
        self.text = text
        self.sure = sure
    }
}

/// One bar of the sound picture. No speaker means nobody was talking.
public struct RecapBar: Codable, Equatable, Sendable {
    public var speaker: Int?
    public var level: Double

    public init(speaker: Int?, level: Double) {
        self.speaker = speaker
        self.level = level
    }
}

/// Who spoke, what they said and the picture of it, made when the meeting stops.
public struct RecapVoices: Equatable, Sendable {
    public var speakers: [RecapSpeaker]
    public var lines: [RecapLine]
    public var sound: [RecapBar]

    public static let bars = 49
    /// Under this margin a line is marked "?". On the test meetings that marked about
    /// 7 lines in 100 and caught half of the wrong ones.
    static let unsure: Float = 0.2

    public static func make(windows: [VoiceWindow], words: [HeardWord], me: [Float]?) -> RecapVoices? {
        guard !windows.isEmpty, !words.isEmpty else { return nil }
        let windows = windows.sorted { $0.start < $1.start }
        let words = words.sorted { $0.at < $1.at }
        let answers = SpeakerGrouping.answers(windows, me: me)

        var lines: [RecapLine] = []
        var margin: Float = 0
        var count = 0
        var place = 0
        for word in words {
            while place + 1 < windows.count,
                distance(word.at, windows[place + 1]) <= distance(word.at, windows[place])
            {
                place += 1
            }
            let answer = answers[place]
            let last = lines.count - 1
            // A new line for a new voice, after a pause, or when it gets long.
            if last >= 0, lines[last].speaker == answer.speaker, word.at - lines[last].end < 1.2, count < 30 {
                lines[last].text += " " + word.text
                lines[last].end = word.at
                margin += answer.margin
                count += 1
            } else {
                lines.append(RecapLine(
                    id: lines.count, speaker: answer.speaker, start: word.at, end: word.at, text: word.text))
                margin = answer.margin
                count = 1
            }
            lines[lines.count - 1].sure = margin / Float(count) >= unsure
        }

        var seconds: [Int: Double] = [:]
        for (window, answer) in zip(windows, answers) {
            seconds[answer.speaker, default: 0] += window.end - window.start
        }
        let speakers = seconds.keys.sorted().map { id in
            RecapSpeaker(id: id, isMe: id == 0, seconds: seconds[id] ?? 0)
        }
        return RecapVoices(speakers: speakers, lines: lines, sound: picture(windows, answers))
    }

    private static func distance(_ time: Double, _ window: VoiceWindow) -> Double {
        max(0, max(window.start - time, time - window.end))
    }

    private static func picture(_ windows: [VoiceWindow], _ answers: [SpeakerGrouping.Answer]) -> [RecapBar] {
        let total = windows.map { $0.end }.max() ?? 0
        guard total > 0 else { return [] }
        let width = total / Double(bars)
        var shares = [[Int: Double]](repeating: [:], count: bars)
        var loud = [Double](repeating: 0, count: bars)
        for (window, answer) in zip(windows, answers) {
            let first = min(bars - 1, max(0, Int(window.start / width)))
            let last = min(bars - 1, max(first, Int(window.end / width)))
            for bar in first...last {
                let low = max(window.start, Double(bar) * width)
                let part = min(window.end, Double(bar + 1) * width) - low
                guard part > 0 else { continue }
                shares[bar][answer.speaker, default: 0] += part
                loud[bar] += part * Double(window.loudness)
            }
        }
        let top = max(loud.max() ?? 0, 1e-9)
        return (0..<bars).map { bar -> RecapBar in
            let most = shares[bar].values.max() ?? 0
            guard most > 0, let who = shares[bar].filter({ $0.value == most }).keys.min() else {
                return RecapBar(speaker: nil, level: 0)
            }
            return RecapBar(speaker: who, level: (loud[bar] / top).squareRoot())
        }
    }
}

public enum RecapWho: Equatable, Sendable {
    case me
    case named(String)
}

/// Someone in the meeting, with every voice that was given their name.
public struct RecapPerson: Equatable, Identifiable, Sendable {
    public let speaker: RecapSpeaker
    public let ids: Set<Int>
    public let seconds: Double
    public var id: Int { speaker.id }
}

extension Recap {
    public var hasVoices: Bool { !lines.isEmpty && !speakers.isEmpty }

    public func speaker(_ id: Int) -> RecapSpeaker {
        speakers.first { $0.id == id } ?? RecapSpeaker(id: id)
    }

    /// Who said the line a promise was made in.
    public func speaker(of promise: RecapPromise) -> RecapSpeaker? {
        lines.first { $0.id == promise.line }.map { speaker($0.speaker) }
    }

    /// The owner first, then whoever spoke most.
    public var people: [RecapPerson] {
        var order: [String] = []
        var found: [String: [RecapSpeaker]] = [:]
        for speaker in speakers {
            var key = "#\(speaker.id)"
            if let name = speaker.name { key = "n" + name.lowercased() }
            if speaker.isMe { key = "me" }
            if found[key] == nil { order.append(key) }
            found[key, default: []].append(speaker)
        }
        let people = order.compactMap { key -> RecapPerson? in
            guard let group = found[key], let first = group.first else { return nil }
            return RecapPerson(
                speaker: first, ids: Set(group.map { $0.id }), seconds: group.reduce(0.0) { $0 + $1.seconds })
        }
        return people.sorted { a, b in
            if a.speaker.isMe != b.speaker.isMe { return a.speaker.isMe }
            return a.seconds > b.seconds
        }
    }

    /// Gives one voice a name; every line of that voice follows.
    public func naming(speaker id: Int, as who: RecapWho) -> Recap {
        var recap = self
        guard let index = recap.speakers.firstIndex(where: { $0.id == id }) else { return self }
        switch who {
        case .me:
            recap.speakers[index].isMe = true
            recap.speakers[index].name = nil
        case .named(let given):
            guard let name = Self.cleaned(given) else { return self }
            recap.speakers[index].isMe = false
            recap.speakers[index].name = name
        }
        return recap
    }

    /// Moves a single line to someone, and leaves the rest of that voice alone.
    public func naming(line id: Int, as who: RecapWho) -> Recap {
        var recap = self
        guard let index = recap.lines.firstIndex(where: { $0.id == id }) else { return self }
        var fresh = RecapSpeaker(id: (recap.speakers.map { $0.id }.max() ?? 0) + 1)
        var known: RecapSpeaker?
        switch who {
        case .me:
            fresh.isMe = true
            known = recap.speakers.first { $0.isMe }
        case .named(let given):
            guard let name = Self.cleaned(given) else { return self }
            fresh.name = name
            known = recap.speakers.first { !$0.isMe && $0.name?.lowercased() == name.lowercased() }
        }
        if known == nil { recap.speakers.append(fresh) }
        let target = known?.id ?? fresh.id
        let old = recap.lines[index].speaker
        let length = recap.lines[index].end - recap.lines[index].start
        if old != target {
            for place in recap.speakers.indices {
                if recap.speakers[place].id == old {
                    recap.speakers[place].seconds = max(0, recap.speakers[place].seconds - length)
                } else if recap.speakers[place].id == target {
                    recap.speakers[place].seconds += length
                }
            }
        }
        recap.lines[index].speaker = target
        recap.lines[index].sure = true
        return recap
    }

    private static func cleaned(_ name: String) -> String? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }
}
