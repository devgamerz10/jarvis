import Foundation

public enum HeardKind: String, Codable, Sendable {
    case reminder, meeting, note, question, change, delete, markDone, cancelLast, unknown
}

public struct Heard: Equatable, Sendable {
    public var text: String          // the transcript
    public var kind: HeardKind       // from the model
    public var title: String         // from the model
    public var leadMinutes: Int?     // from the model, meetings only
    public var detected: Date?       // from NSDataDetector

    public init(
        text: String,
        kind: HeardKind,
        title: String,
        leadMinutes: Int? = nil,
        detected: Date? = nil
    ) {
        self.text = text
        self.kind = kind
        self.title = title
        self.leadMinutes = leadMinutes
        self.detected = detected
    }
}

public enum Outcome: Equatable, Sendable {
    case save(Item)
    case update(Item)
    case remove(Item)
    case askBack(question: String)        // listen once more
    case choose([Item])                   // more than one item matched
    case answer(items: [Item])            // a question
    case refuse(sentence: String)         // nothing changed
}

public enum Planner: Sendable {
    public static func plan(
        _ heard: Heard,
        items: [Item],
        lastSavedID: UUID?,
        isFollowUp: Bool,
        now: Date,
        calendar: Calendar
    ) -> Outcome {
        let transcript = heard.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if transcript.isEmpty || heard.kind == .unknown {
            return .refuse(sentence: Phrases.notCaught)
        }

        let trimmedTitle = heard.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = trimmedTitle.isEmpty ? transcript : trimmedTitle

        switch heard.kind {
        case .unknown:
            return .refuse(sentence: Phrases.notCaught)

        case .cancelLast:
            if let id = lastSavedID, let item = items.first(where: { $0.id == id }) {
                return .remove(item)
            }
            return .refuse(sentence: Phrases.notFound)

        case .note:
            let item = Item(kind: .note, title: title, due: nil, leadMinutes: 0, createdAt: now)
            return .save(item)

        case .question:
            return .answer(items: Query.items(for: transcript, detected: heard.detected, in: items,
                                              now: now, calendar: calendar))

        case .reminder, .meeting:
            return planNew(heard, title: title, transcript: transcript,
                           isFollowUp: isFollowUp, now: now, calendar: calendar)

        case .change:
            let matches = Matcher.match(title, in: undone(items))
            if matches.isEmpty { return .refuse(sentence: Phrases.notFound) }
            if matches.count > 1 { return .choose(matches) }
            var item = matches[0]
            if let problem = timeProblem(transcript: transcript, detected: heard.detected,
                                         isFollowUp: isFollowUp, now: now, calendar: calendar) {
                return problem
            }
            guard let detected = heard.detected else {
                return .refuse(sentence: Phrases.stillNoTime)
            }
            item.due = TimeCheck.resolved(detected, text: transcript, now: now, calendar: calendar)
            return .update(item)

        case .delete:
            let matches = Matcher.match(title, in: undone(items))
            if matches.isEmpty { return .refuse(sentence: Phrases.notFound) }
            if matches.count > 1 { return .choose(matches) }
            return .remove(matches[0])

        case .markDone:
            let matches = Matcher.match(title, in: undone(items))
            if matches.isEmpty { return .refuse(sentence: Phrases.notFound) }
            if matches.count > 1 { return .choose(matches) }
            var item = matches[0]
            item.doneAt = now
            return .update(item)
        }
    }

    /// The transcript to re-plan after an ask-back.
    public static func merged(original: String, answer: String) -> String {
        let first = original.trimmingCharacters(in: .whitespacesAndNewlines)
        let second = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        if first.isEmpty { return second }
        if second.isEmpty { return first }
        return first + " " + second
    }

    // MARK: - Helpers

    private static func undone(_ items: [Item]) -> [Item] {
        return items.filter { $0.doneAt == nil }
    }

    private static func planNew(
        _ heard: Heard,
        title: String,
        transcript: String,
        isFollowUp: Bool,
        now: Date,
        calendar: Calendar
    ) -> Outcome {
        var rule: RepeatRule?
        switch RepeatRule.parse(transcript) {
        case .unsupported:
            return .refuse(sentence: Phrases.unsupportedRepeat)
        case .rule(let found):
            rule = found
        case .none:
            rule = nil
        }

        if let problem = timeProblem(transcript: transcript, detected: heard.detected,
                                     isFollowUp: isFollowUp, now: now, calendar: calendar) {
            return problem
        }
        guard let detected = heard.detected else {
            return .refuse(sentence: Phrases.stillNoTime)
        }

        let due = TimeCheck.resolved(detected, text: transcript, now: now, calendar: calendar)
        let lead = heard.kind == .meeting ? (heard.leadMinutes ?? 10) : 0
        let item = Item(
            kind: heard.kind == .meeting ? .meeting : .reminder,
            title: title,
            due: due,
            leadMinutes: lead,
            repeatRule: rule,
            createdAt: now
        )
        return .save(item)
    }

    /// nil when the time is complete; otherwise the ask-back or the refusal.
    private static func timeProblem(
        transcript: String,
        detected: Date?,
        isFollowUp: Bool,
        now: Date,
        calendar: Calendar
    ) -> Outcome? {
        let gap = TimeCheck.gap(in: transcript, detected: detected, now: now, calendar: calendar)
        if gap == TimeGap.none { return nil }
        if isFollowUp { return .refuse(sentence: Phrases.stillNoTime) }
        return .askBack(question: question(for: gap, text: transcript))
    }

    private static func question(for gap: TimeGap, text: String) -> String {
        switch gap {
        case .none:
            return "When should I remind you?"
        case .missingAmPm(let hour, let minute):
            let clock = minute == 0 ? "\(hour)" : "\(hour):" + (minute < 10 ? "0\(minute)" : "\(minute)")
            return "\(clock) am or \(clock) pm?"
        case .missingTime:
            if let day = dayWord(in: text) {
                let isRelative = (day == "tomorrow" || day == "today")
                let phrase = isRelative ? day : "on " + day
                return "What time " + phrase + "?"
            }
            return "When should I remind you?"
        case .inThePast:
            return "That time has passed. When should it be?"
        }
    }

    /// The first weekday name, "today" or "tomorrow" said in the text.
    private static func dayWord(in text: String) -> String? {
        let names: [String: String] = [
            "monday": "Monday", "tuesday": "Tuesday", "wednesday": "Wednesday",
            "thursday": "Thursday", "friday": "Friday", "saturday": "Saturday",
            "sunday": "Sunday", "today": "today", "tomorrow": "tomorrow"
        ]
        let words = text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        for word in words {
            if let name = names[word] { return name }
        }
        return nil
    }
}
