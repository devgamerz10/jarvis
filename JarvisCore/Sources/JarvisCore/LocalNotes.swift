import Foundation

/// The wording for the language model that runs on the phone, and the reading of what
/// it writes back. The model answers in two plain lists, which small models keep to far
/// better than JSON.
public enum LocalNotes: Sendable {
    /// Gujarati letters take several tokens each, so a passage has to stay short to fit.
    public static let chunkCharacters = 900

    static let system = """
        You write meeting notes in English from a transcript made by speech recognition. \
        The transcript is Gujarati, with English words spelt in Gujarati letters, and some words are wrong. \
        Use only what is in the text. Do not invent names, dates, times or amounts. \
        Answer in exactly this form:
        POINTS:
        - one short sentence for each thing discussed or decided
        TASKS:
        - one short sentence for each task someone agreed to do, or the word None
        """

    static let combining = """
        You are given notes from consecutive parts of one meeting. \
        Merge them into at most six points for the whole meeting, and give every task once. \
        Use only what is given. Do not invent names, dates, times or amounts. \
        Answer in exactly this form:
        POINTS:
        - one short sentence
        TASKS:
        - one short sentence, or the word None
        """

    public static func prompt(transcript: String) -> String {
        chat(system: system, user: "Transcript:\n" + transcript)
    }

    public static func prompt(points: [String], tasks: [String]) -> String {
        let pointLines = points.map { "- " + $0 }.joined(separator: "\n")
        let taskLines = tasks.isEmpty ? "None" : tasks.map { "- " + $0 }.joined(separator: "\n")
        return chat(system: combining, user: "POINTS:\n\(pointLines)\nTASKS:\n\(taskLines)")
    }

    /// Qwen3's chat form. The empty think block is how it is told not to think aloud.
    static func chat(system: String, user: String) -> String {
        // A transcript must not be able to end its own turn.
        let safe = user.replacingOccurrences(of: "<|", with: "< |")
        return "<|im_start|>system\n\(system)<|im_end|>\n<|im_start|>user\n\(safe)<|im_end|>\n"
            + "<|im_start|>assistant\n<think>\n\n</think>\n\n"
    }

    public static func read(_ answer: String) -> (points: [String], tasks: [String]) {
        var points: [String] = []
        var tasks: [String] = []
        var inTasks = false
        for line in answer.components(separatedBy: .newlines) {
            let plain = line.replacingOccurrences(of: "*", with: "").trimmingCharacters(in: .whitespaces)
            let upper = plain.uppercased()
            if upper.hasPrefix("POINTS") && plain.count < 10 { inTasks = false; continue }
            if upper.hasPrefix("TASKS") && plain.count < 10 { inTasks = true; continue }
            guard let item = RecapMerge.clean([plain]).first else { continue }
            let bare = item.lowercased().trimmingCharacters(in: .punctuationCharacters)
            if bare == "none" { continue }
            if inTasks { tasks.append(item) } else { points.append(item) }
        }
        return (RecapMerge.dedupe(points), RecapMerge.dedupe(tasks))
    }
}
