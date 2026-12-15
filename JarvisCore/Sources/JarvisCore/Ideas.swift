import Foundation

/// One idea Dev spoke or typed, kept until he marks it done.
public struct Idea: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var text: String
    public var createdAt: Date
    public var done: Bool

    public init(id: UUID = UUID(), text: String, createdAt: Date, done: Bool = false) {
        self.id = id
        self.text = text
        self.createdAt = createdAt
        self.done = done
    }
}

public enum IdeaCommand {
    /// Longest first, so "idea for claude code" wins over "idea for claude" and "idea".
    private static let triggers = [
        "idea for claude code",
        "idea for claude",
        "add an idea",
        "new idea",
        "idea"
    ]

    /// The idea text for "idea: ...", "new idea ...", "idea for Claude ...", "add an idea ...".
    /// The trigger must open the sentence. Returns nil for anything else, and for an empty idea.
    public static func parse(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for trigger in triggers {
            guard let found = trimmed.range(of: trigger, options: [.caseInsensitive, .anchored]) else {
                continue
            }
            let rest = trimmed[found.upperBound...]
            // The trigger must end at a word boundary: "ideas" and "ideal" are not "idea".
            if let first = rest.first, !(first.isWhitespace || first == ":" || first == ",") {
                continue
            }
            let idea = rest.drop(while: { $0.isWhitespace || $0 == ":" || $0 == "," })
            let result = String(idea).trimmingCharacters(in: .whitespacesAndNewlines)
            return result.isEmpty ? nil : result
        }
        return nil
    }
}

public enum IdeaExport {
    private static let months = [
        "January", "February", "March", "April", "May", "June",
        "July", "August", "September", "October", "November", "December"
    ]

    private static func pad(_ value: Int) -> String {
        value < 10 ? "0\(value)" : "\(value)"
    }

    /// "15 December 2026"
    private static func longDate(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let month = months[((parts.month ?? 1) - 1) % 12]
        return "\(parts.day ?? 1) \(month) \(parts.year ?? 0)"
    }

    /// "15 Dec"
    private static func shortDate(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.month, .day], from: date)
        let month = String(months[((parts.month ?? 1) - 1) % 12].prefix(3))
        return "\(parts.day ?? 1) \(month)"
    }

    /// A checklist: open ideas oldest first, then a "Done" section. Empty sections are left out.
    public static func markdown(_ ideas: [Idea], now: Date, calendar: Calendar) -> String {
        func line(_ idea: Idea) -> String {
            let flat = idea.text
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            let box = idea.done ? "[x]" : "[ ]"
            return "- \(box) \(flat) (\(shortDate(idea.createdAt, calendar: calendar)))"
        }

        let open = ideas.filter { !$0.done }.sorted { $0.createdAt < $1.createdAt }
        let done = ideas.filter { $0.done }.sorted { $0.createdAt < $1.createdAt }

        var lines = ["# Ideas from Jarvis", "", "Exported \(longDate(now, calendar: calendar))"]
        if !open.isEmpty {
            lines.append("")
            lines.append(contentsOf: open.map(line))
        }
        if !done.isEmpty {
            lines.append("")
            lines.append("## Done")
            lines.append("")
            lines.append(contentsOf: done.map(line))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// "jarvis-ideas-2026-12-15.md"
    public static func fileName(now: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: now)
        return "jarvis-ideas-\(parts.year ?? 0)-\(pad(parts.month ?? 1))-\(pad(parts.day ?? 1)).md"
    }
}

public enum IdeaPhrases {
    /// `openCount` counts open ideas including the one just saved.
    public static func saved(openCount: Int) -> String {
        openCount >= 2 ? "Idea saved. \(openCount) waiting." : "Idea saved."
    }
}
