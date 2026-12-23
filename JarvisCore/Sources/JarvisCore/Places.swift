import Foundation

/// A named spot Dev saved: "factory", "home", "Rao's office".
public struct Place: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var latitude: Double
    public var longitude: Double
    /// How close counts as there, in metres.
    public var radius: Double

    public init(id: UUID = UUID(), name: String, latitude: Double, longitude: Double, radius: Double = 150) {
        self.id = id
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.radius = radius
    }
}

/// A reminder that waits for a place instead of a time. It speaks up on one visit only,
/// unless it was asked for every time.
public struct PlaceReminder: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var placeID: UUID
    /// True when it fires on reaching the place, false on leaving it.
    public var onArrive: Bool
    public var createdAt: Date
    /// True for "every time I reach home". Absent in older files.
    public var everyVisit: Bool?
    /// When Jarvis noticed that its notification had been shown; nil while it still waits.
    public var firedAt: Date?

    public var isEveryVisit: Bool { everyVisit == true }
    public var isWaiting: Bool { isEveryVisit || firedAt == nil }

    public init(
        id: UUID = UUID(), title: String, placeID: UUID, onArrive: Bool, createdAt: Date,
        everyVisit: Bool? = nil, firedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.placeID = placeID
        self.onArrive = onArrive
        self.createdAt = createdAt
        self.everyVisit = everyVisit
        self.firedAt = firedAt
    }
}

public enum PlaceCommand: Equatable, Sendable {
    /// "Remind me to collect the samples when I reach the factory."
    case remind(title: String, place: String, onArrive: Bool, everyVisit: Bool = false)
    /// "Save this place as factory."
    case savePlace(name: String)

    private static let arriveWords = "reach|get back to|come back to|get to|arrive at|arrive in|arrive|come to|go to|am at|am in|get|come|at|in"
    private static let joinWords = "every time|each time|whenever|when|once|as soon as"
    private static let leaveWords = "leave|am leaving|leaving|get out of|go from"

    private static let patterns: [(String, [String])] = [
        ("^(?:please )?(?:remind me|tell me|ask me)(?: to)? (.+?) (\(joinWords)) i(?:'m| am)? (\(leaveWords)|\(arriveWords)) (.+)$",
         ["title", "join", "verb", "place"]),
        ("^(\(joinWords)) i(?:'m| am)? (\(leaveWords)|\(arriveWords)) (.+?),? (?:please )?(?:remind me|tell me|ask me)(?: to)? (.+)$",
         ["join", "verb", "place", "title"]),
    ]

    private static let savePatterns = [
        "^(?:save|remember|mark|name|call) this (?:place|location|spot) as (.+)$",
        "^this (?:place|location|spot) is (.+)$",
        "^i am at (.+?),? (?:save|remember) (?:this|the) (?:place|location|spot)$",
    ]

    /// Nil unless the sentence names a place to wait for, or asks to save where Dev is.
    public static func parse(_ text: String) -> PlaceCommand? {
        let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .trimmingCharacters(in: CharacterSet(charactersIn: ".!? "))
        for pattern in savePatterns {
            if let found = groups(pattern, in: line), let name = found.first {
                let clean = PlaceRules.clean(name)
                return clean.isEmpty ? nil : .savePlace(name: clean)
            }
        }
        for (pattern, order) in patterns {
            guard let found = groups(pattern, in: line), found.count == order.count else { continue }
            var parts: [String: String] = [:]
            for (key, value) in zip(order, found) { parts[key] = value }
            let title = (parts["title"] ?? "").trimmingCharacters(in: .whitespaces)
            let place = PlaceRules.clean(parts["place"] ?? "")
            guard !title.isEmpty, !place.isEmpty else { continue }
            let verb = (parts["verb"] ?? "").lowercased()
            let leaving = verb.hasPrefix("leave") || verb.contains("leaving") || verb.hasPrefix("get out") || verb.hasPrefix("go from")
            let join = (parts["join"] ?? "").lowercased()
            let every = ["every time", "each time", "whenever"].contains(join)
            return .remind(title: title, place: place, onArrive: !leaving, everyVisit: every)
        }
        return nil
    }

    private static func groups(_ pattern: String, in line: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let whole = NSRange(line.startIndex..., in: line)
        guard let match = regex.firstMatch(in: line, range: whole) else { return nil }
        return (1..<match.numberOfRanges).compactMap { index in
            Range(match.range(at: index), in: line).map { String(line[$0]) }
        }
    }
}

public enum PlaceRules {
    /// A place name as it is compared and stored: lower case, without "the" or "my".
    public static func clean(_ name: String) -> String {
        var words = name.lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: ".,!? "))
            .split(separator: " ").map(String.init)
        while let first = words.first, ["the", "my", "our", "a"].contains(first) { words.removeFirst() }
        return words.joined(separator: " ")
    }

    /// The saved place the spoken name means: the same name first, then one name inside the other.
    public static func find(_ spoken: String, in places: [Place]) -> Place? {
        let want = clean(spoken)
        guard !want.isEmpty else { return nil }
        if let exact = places.first(where: { clean($0.name) == want }) { return exact }
        let close = places.filter {
            let name = clean($0.name)
            // Whole words, so "shop" does not find "workshop".
            let nameWords = Set(name.split(separator: " "))
            let wantWords = Set(want.split(separator: " "))
            return !nameWords.isEmpty && (nameWords.isSubset(of: wantWords) || wantWords.isSubset(of: nameWords))
        }
        return close.count == 1 ? close[0] : nil
    }

    /// The words of one notification for everything waiting at a place.
    public static func alertText(titles: [String], place: String, onArrive: Bool) -> String {
        let lead = onArrive ? "You are at \(place)" : "You left \(place)"
        return lead + ": " + titles.joined(separator: "; ") + "."
    }
}
