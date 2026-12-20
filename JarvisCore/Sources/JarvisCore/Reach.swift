import Foundation

/// "Call Rao", "WhatsApp Mehta", "message Kiran": reaching a saved person by voice.
public enum ReachCommand: Equatable, Sendable {
    public enum Way: String, Equatable, Sendable {
        case call, message, whatsapp
    }

    case reach(way: Way, name: String)

    /// Words that mean the sentence is something else: a reminder with a time, or a
    /// message with its own text ("call Rao at 5", "message Rao about the payment").
    private static let notAName: Set<String> = [
        "at", "on", "in", "tomorrow", "today", "tonight", "every", "about", "for", "when", "that",
        "to", "with", "and", "if", "after", "before", "back", "me", "him", "her", "them", "it",
        "morning", "evening", "afternoon", "later", "monday", "tuesday", "wednesday", "thursday",
        "friday", "saturday", "sunday", "next", "this", "week", "weekend", "month", "soon", "again",
        "done", "the", "my", "our", "a", "an", "from", "by", "day", "now", "once", "then",
    ]

    private static let patterns: [(String, Way)] = [
        ("^(?:call|phone|ring|dial)(?: up)? (.+)$", .call),
        ("^(?:make|place) a call to (.+)$", .call),
        ("^(?:whatsapp|whats app|what's app)(?: to)? (.+)$", .whatsapp),
        ("^send (?:a )?(?:whatsapp|whats app)(?: message)? to (.+)$", .whatsapp),
        ("^open (?:whatsapp|whats app) (?:for|with) (.+)$", .whatsapp),
        ("^(?:message|text|sms) (.+)$", .message),
        ("^send (?:a )?(?:message|text|sms) to (.+)$", .message),
    ]

    /// The whole sentence must be the command and a short name; anything more returns nil.
    public static func parse(_ text: String) -> ReachCommand? {
        var line = text.lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: ",", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: " .!?,"))
        for lead in ["hey jarvis ", "jarvis ", "please ", "ok ", "okay "] where line.hasPrefix(lead) {
            line = String(line.dropFirst(lead.count))
        }
        for tail in [" please", " now", " for me"] where line.hasSuffix(tail) {
            line = String(line.dropLast(tail.count))
        }
        for (pattern, way) in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                  let range = Range(match.range(at: 1), in: line)
            else { continue }
            let name = String(line[range]).trimmingCharacters(in: .whitespaces)
            let words = name.split(separator: " ").map(String.init)
            guard (1...4).contains(words.count) else { return nil }
            if words.contains(where: { notAName.contains($0) || $0.contains(where: \.isNumber) }) { return nil }
            return .reach(way: way, name: name)
        }
        return nil
    }
}

public enum ReachRules: Sendable {
    /// The number as the phone app wants it: digits, with a leading plus kept.
    public static func dialable(_ phone: String) -> String? {
        let kept = phone.filter { ($0.isASCII && $0.isNumber) || $0 == "+" }
        let digits = kept.filter { $0 != "+" }
        guard digits.count >= 7 else { return nil }
        return (kept.hasPrefix("+") ? "+" : "") + digits
    }

    /// The number as WhatsApp wants it: digits only, with the country code. A ten-digit
    /// Indian mobile, with or without a leading zero, gets 91 in front.
    public static func whatsappNumber(_ phone: String) -> String? {
        guard let number = dialable(phone) else { return nil }
        var digits = number.filter { $0 != "+" }
        if number.hasPrefix("+") { return digits }
        if digits.count == 11, digits.hasPrefix("0") { digits.removeFirst() }
        if digits.count == 10 { return "91" + digits }
        return digits.count >= 11 ? digits : nil
    }

    /// The link that starts the call, the message or the WhatsApp chat.
    public static func link(_ way: ReachCommand.Way, phone: String) -> String? {
        switch way {
        case .call: return dialable(phone).map { "tel:" + $0 }
        case .message: return dialable(phone).map { "sms:" + $0 }
        case .whatsapp: return whatsappNumber(phone).map { "https://wa.me/" + $0 }
        }
    }

    /// The different people a spoken name fits, when it cannot tell them apart: "Patel"
    /// with Dharmesh Patel and Ramesh Patel saved. Empty when one person is meant, which
    /// includes the same person saved twice and a spoken name that is someone's whole name.
    public static func rivals(_ spoken: String, among people: [Client]) -> [String] {
        let said = ClientMatch.words(spoken)
        var names: [String] = []
        var seen: Set<[String]> = []
        for person in people {
            let words = ClientMatch.words(person.name)
            if words == said { return [] }
            if seen.insert(words).inserted { names.append(person.name) }
        }
        return names.count > 1 ? names : []
    }

    /// "I know two: A and B. Say the full name."
    public static func whichOne(_ names: [String]) -> String {
        let listed = names.prefix(3).joined(separator: ", ")
        return "That fits \(names.count) people: \(listed). Say the full name."
    }

    public static func doing(_ way: ReachCommand.Way, name: String) -> String {
        switch way {
        case .call: return "Calling \(name)."
        case .message: return "Opening a message to \(name)."
        case .whatsapp: return "Opening WhatsApp for \(name)."
        }
    }

    /// What the button says when the phone is locked or Jarvis is not on screen.
    public static func buttonTitle(_ way: ReachCommand.Way, name: String) -> String {
        switch way {
        case .call: return "Call \(name)"
        case .message: return "Message \(name)"
        case .whatsapp: return "WhatsApp \(name)"
        }
    }
}
