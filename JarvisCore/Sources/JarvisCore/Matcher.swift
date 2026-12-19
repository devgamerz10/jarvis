import Foundation

public enum Matcher: Sendable {
    private static let ignored: Set<String> = [
        "the", "a", "an", "my", "to", "reminder", "meeting", "with", "for", "at", "on", "in", "of", "and",
        "it", "this", "that",
    ]

    /// Items whose title shares the most words with `title`. Ties return all tied items,
    /// in the order they appear in `items`. No shared word returns an empty list.
    public static func match(_ title: String, in items: [Item]) -> [Item] {
        let wanted = words(title)
        if wanted.isEmpty { return [] }

        var scored: [(item: Item, score: Int)] = []
        for item in items {
            let score = wanted.intersection(words(item.title)).count
            if score > 0 {
                scored.append((item, score))
            }
        }
        guard let best = scored.map({ $0.score }).max() else { return [] }
        return scored.filter { $0.score == best }.map { $0.item }
    }

    private static func words(_ text: String) -> Set<String> {
        let parts = text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty && !ignored.contains($0) }
        return Set(parts)
    }
}
