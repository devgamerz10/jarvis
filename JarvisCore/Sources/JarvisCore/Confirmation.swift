import Foundation

/// What Jarvis shows and asks before it saves money or calls someone.
public struct Confirmation: Equatable, Sendable {
    /// The part that must be right, in large type: "₹50,000" or a name.
    public let headline: String
    /// "received from Rao", or the number about to be called.
    public let line: String
    /// "Business, Yesterday". Empty when there is nothing to add.
    public let extra: String
    /// Spoken: "₹50,000 received from Rao. Right?"
    public let question: String
    /// The button that agrees.
    public let yes: String

    public static let saved = "Saved."
    public static let notSaved = "Okay, I did not save it."
    public static let notCalled = "Okay, I did not call."
    public static let sayYesOrNo = "Say yes or no."

    public static func money(_ entry: MoneyEntry, now: Date, calendar: Calendar, gujarati: Bool) -> Confirmation {
        let amount = MoneyPhrases.rupees(entry.paise)
        let line: String
        if entry.isIncome {
            line = entry.note.isEmpty ? "received" : "received from \(entry.note)"
        } else if !entry.note.isEmpty {
            line = "spent on \(entry.note)"
        } else {
            line = entry.category == .other ? "spent" : "spent on \(entry.category.name.lowercased())"
        }
        var shown: [String] = []
        var spoken: [String] = []
        if !entry.isIncome {
            shown.append(entry.isBusiness ? "Business" : "Personal")
            if entry.isBusiness { spoken.append("business") }
        }
        if !calendar.isDate(entry.date, inSameDayAs: now) {
            shown.append("Yesterday")
            spoken.append("yesterday")
        }
        let question = gujarati
            ? Gujarati.moneyQuestion(entry, yesterday: spoken.contains("yesterday"))
            : ([amount + " " + line] + spoken).joined(separator: ", ") + ". Right?"
        return Confirmation(
            headline: amount, line: line, extra: shown.joined(separator: ", "), question: question, yes: "Yes, save")
    }

    public static func budget(_ category: MoneyCategory, paise: Int, gujarati: Bool) -> Confirmation {
        let amount = MoneyPhrases.rupees(paise)
        return Confirmation(
            headline: amount, line: "a month for \(category.name.lowercased())", extra: "Budget",
            question: gujarati
                ? "મહિનાનું બજેટ \(Gujarati.spokenRupees(paise)). બરાબર છે?"
                : "\(category.name) budget, \(amount) a month. Right?",
            yes: "Yes, save")
    }

    public static func call(_ name: String, phone: String, gujarati: Bool) -> Confirmation {
        Confirmation(
            headline: name, line: phone, extra: "",
            question: gujarati ? "\(name) ને ફોન કરું?" : "Call \(name)?",
            yes: "Call")
    }
}

/// Reads the answer to "Right?". Anything that is not clearly yes or no is nil, and
/// nothing is saved on a nil.
public enum YesNo {
    private static let yes: Set<String> = [
        "yes", "yeah", "yep", "yup", "right", "correct", "ok", "okay", "sure", "confirm", "confirmed", "save",
        "call", "ha", "haa", "haan", "han", "barabar", "sachu",
        "હા", "હાં", "હાઁ", "બરાબર", "સાચું", "સાચુ", "ઠીક", "યસ", "ઓકે", "રાઇટ", "કરો", "કર",
    ]
    private static let no: Set<String> = [
        "no", "nope", "nah", "not", "don't", "dont", "wrong", "incorrect", "cancel", "stop", "never",
        "na", "nahi", "nahin", "khotu",
        "ના", "નહીં", "નહિ", "નહી", "નથી", "ખોટું", "ખોટુ", "રદ", "રહેવા", "નો", "કેન્સલ",
    ]

    public static func read(_ text: String) -> Bool? {
        let words = text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
            .split(whereSeparator: { $0.isWhitespace })
            .map { WordFixes.bare(String($0)) }
            .filter { !$0.isEmpty }
        // One "no" anywhere is a no: "not right", "ના, બરાબર નથી".
        if words.contains(where: { no.contains($0) }) { return false }
        // "Yes, 15,000" is a correction, and a long sentence is not an answer.
        guard words.count <= 5, !words.contains(where: { $0.contains(where: \.isNumber) }) else { return nil }
        return words.contains(where: { yes.contains($0) }) ? true : nil
    }
}
