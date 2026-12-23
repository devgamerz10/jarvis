import Foundation

/// "Remind me to call Rao at 5 pm" says plainly what it is, so its title can be read by
/// rule at once instead of asking the language model, which takes a second or more.
/// Anything less plain gives nil and goes to the model as before.
public enum QuickReminder {
    private static let lead =
        #"^(?:(?:hey|ok|okay)[ ,]+)?(?:jarvis[ ,]+)?(?:(?:please|can you|could you)[ ,]+)*remind me[ ,]+"#

    /// The ways a time is said at the start or the end of the sentence.
    private static let times: [String] = [
        #"(?:(?:at|by|around) )?\d{1,2}(?:[:.]\d{2})? ?(?:a\.?m\.?|p\.?m\.?)"#,
        #"(?:at|by|around) \d{1,2}(?:[:.]\d{2})?(?: o'?clock)?"#,
        #"(?:at )?(?:noon|midnight)"#,
        #"(?:on |by )?(?:this |next |coming )?(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday)(?: morning| afternoon| evening| night)?"#,
        #"(?:the )?day after tomorrow"#,
        #"(?:by )?(?:today|tomorrow|tonight)(?: morning| afternoon| evening| night)?"#,
        #"(?:in the|this) (?:morning|afternoon|evening)"#,
        #"at night"#,
        RelativeTime.pattern,
    ]

    /// Words that need the model's judgement: another kind of item, a repeat, an early alert.
    private static let unclear =
        #"\b(?:meeting|meetings|appointment|every|each|daily|weekly|monthly|before|earlier|remind|cancel|delete)\b"#
    /// A title cannot end on one of these: the time removed after it belonged to it.
    private static let loose: Set<String> = [
        "for", "at", "on", "to", "from", "till", "until", "by", "in", "the", "of", "and", "or",
        "after", "with", "about", "this", "next", "a", "an",
    ]
    private static let mostWords = 12

    /// The title of a plain reminder, without its time words; nil when it is not plain.
    public static func title(in text: String) -> String? {
        let line = tidy(text.replacingOccurrences(of: "\u{2019}", with: "'"))
        guard RepeatRule.parse(line) == RepeatRule.Parse.none else { return nil }
        guard let start = range(of: lead, in: line) else { return nil }
        var body = String(line[start.upperBound...])
        let any = "(?:" + times.joined(separator: "|") + ")"

        // "remind me at 5 pm to call Rao"
        while let found = range(of: "^" + any + "[ ,]+", in: body) { body = String(body[found.upperBound...]) }
        guard let to = range(of: "^to ", in: body) else { return nil }
        body = String(body[to.upperBound...])
        while let found = range(of: "[ ,]+(?:please|" + any + ")$", in: body) {
            body = tidy(String(body[..<found.lowerBound]))
        }

        let words = body.lowercased().split(separator: " ").map(String.init)
        guard let last = words.last, !loose.contains(last), words.count <= mostWords else { return nil }
        // A time or a day left in the middle means the rule did not understand it all.
        if TimeCheck.namesDay(body) || TimeCheck.namesTime(body) { return nil }
        if range(of: unclear, in: body) != nil { return nil }
        return body
    }

    private static func tidy(_ text: String) -> String {
        text.trimmingCharacters(in: CharacterSet(charactersIn: " .,!?\n"))
    }

    private static func range(of pattern: String, in text: String) -> Range<String.Index>? {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive])
    }
}
