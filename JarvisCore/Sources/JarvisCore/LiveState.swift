import Foundation

/// What the Dynamic Island and the Lock Screen card show. Sent from the app to the
/// widget extension, where the whole message may not pass 4 KB.
public struct LiveState: Codable, Hashable, Sendable {
    public enum Stage: String, Codable, Sendable {
        case ready, listening, thinking, asking, done, answer, trouble
    }

    public static let barCount = 5
    public static let longestText = 140

    public var stage: Stage
    public var label: String
    public var text: String
    /// Bar heights from 0 to 1, used while listening.
    public var bars: [Double]
    /// Which of the three dots is lit, used while thinking.
    public var beat: Int
    /// "4:00 PM" when a timed reminder was just saved.
    public var time: String?
    /// The microphone is switched off for a moment; Jarvis is still waiting.
    public var muted: Bool
    /// When the meeting being recorded began; nil when none is.
    public var recordingSince: Date?

    public init(
        stage: Stage, label: String, text: String = "",
        bars: [Double] = LiveState.bars(level: 0, beat: 0), beat: Int = 0, time: String? = nil,
        muted: Bool = false, recordingSince: Date? = nil
    ) {
        self.stage = stage
        self.label = label
        self.text = text
        self.bars = bars
        self.beat = beat
        self.time = time
        self.muted = muted
        self.recordingSince = recordingSince
    }

    /// The latest words matter while someone is speaking, so a long sentence loses its start.
    public static func latest(_ words: String) -> String {
        let trimmed = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > longestText else { return trimmed }
        return "\u{2026}" + trimmed.suffix(longestText - 1)
    }

    /// A reply is read from its start, so a long one loses its end.
    public static func opening(_ words: String) -> String {
        let trimmed = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > longestText else { return trimmed }
        return trimmed.prefix(longestText - 1) + "\u{2026}"
    }

    /// Loudness from 0 to 1 for a microphone buffer's root mean square:
    /// a quiet room (-50 dB) is 0, close speech (-15 dB) is 1.
    public static func level(rms: Double) -> Double {
        guard rms > 0 else { return 0 }
        let decibels = 20 * log10(rms)
        return min(1, max(0, (decibels + 50) / 35))
    }

    /// Five heights for a loudness. Silence is a flat low row, so moving bars always
    /// mean that Jarvis hears something. `beat` varies the shape between updates.
    public static func bars(level: Double, beat: Int) -> [Double] {
        let shapes: [[Double]] = [
            [0.45, 0.8, 1, 0.7, 0.5],
            [0.7, 0.5, 0.85, 1, 0.6],
            [0.5, 1, 0.65, 0.85, 0.4],
        ]
        let shape = shapes[((beat % shapes.count) + shapes.count) % shapes.count]
        // Five steps of loudness: a state per tiny change would flood the Live Activity.
        let loud = (min(1, max(0, level)) * 5).rounded() / 5
        return shape.map { 0.16 + 0.84 * loud * $0 }
    }
}
