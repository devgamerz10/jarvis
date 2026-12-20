import Foundation

// What Jarvis says back in Gujarati. Each function mirrors an English one and takes the
// same inputs; where there is no Gujarati wording it returns nil and the caller speaks
// the English. Times, days and amounts are written as words, so a Gujarati voice can
// read every sentence: "સાંજે સાડા ચાર વાગ્યે", "બે હજાર પાંચસો રૂપિયા".

extension Gujarati {

    // MARK: - Fixed sentences

    /// Said when the microphone opens.
    public static let ready = "બોલો."
    public static let notCaught = "બરાબર સંભળાયું નહીં, ફરીથી કહેશો?"
    /// A Gujarati sentence that is no command Jarvis knows. Nothing was saved.
    public static let notUnderstood = "માફ કરજો, સમજાયું નહીં. કંઈ સેવ કર્યું નથી."
    public static let stillNoTime = "સમય હજી મળ્યો નથી, એટલે કંઈ સેવ કર્યું નથી."
    public static let unsupportedRepeat = "હું દરરોજ, સોમથી શુક્ર, દર અઠવાડિયે કે દર મહિને યાદ કરાવી શકું છું."
    public static let notFound = "એવું કંઈ મળ્યું નહીં."
    public static let noted = "નોંધી લીધું."
    public static let cancelled = "રદ કર્યું."
    public static let nothingToCancel = "રદ કરવા જેવું કંઈ નથી."
    public static let savedWithoutAlert = "એકસાથે ચોસઠ જ એલર્ટ રહી શકે છે, એટલે આ એલર્ટ વગર સેવ કર્યું છે."
    public static let alertsOff = "એલર્ટ બંધ છે, એટલે યાદ નહીં કરાવી શકું."
    public static let stillUnsure = "કયું એ હજી સમજાયું નહીં, એટલે કંઈ બદલ્યું નથી."

    public static let recordingStarted = "મીટિંગ રેકોર્ડ કરું છું. પૂરી થાય એટલે કહેજો, મીટિંગ બંધ કર."
    public static let alreadyRecording = "રેકોર્ડિંગ ચાલુ જ છે."
    public static let notRecording = "અત્યારે કોઈ મીટિંગ રેકોર્ડ થતી નથી."
    public static let recordingNotSummarised = "મીટિંગ સેવ થઈ ગઈ. લખાણ રાખ્યું છે, પણ સારાંશ બની શક્યો નહીં."
    public static let recordingHeardNothing = "કંઈ સંભળાયું નહીં, એટલે મીટિંગ સેવ કરી નથી."
    public static let noMicrophone = "માઇક્રોફોન ચાલુ થયો નહીં."
    public static let stillSavingRecording = "આગલી મીટિંગ હજી સેવ થઈ રહી છે."
    public static let whichClient = "કયા ક્લાયન્ટ? નામ કહો."

    /// The Gujarati for one of the app's fixed English sentences (the constants in
    /// `Phrases`, `RecapPhrases` and `ClientPhrases`), or nil. A lookup of sentences
    /// Jarvis itself wrote, not a translator.
    public static func fixed(_ english: String) -> String? {
        fixedSentences[english]
    }

    private static let fixedSentences: [String: String] = Dictionary(
        [
            (Phrases.notCaught, notCaught), (Phrases.stillNoTime, stillNoTime),
            (Phrases.unsupportedRepeat, unsupportedRepeat), (Phrases.notFound, notFound),
            (Phrases.noted, noted), (Phrases.cancelled, cancelled),
            (Phrases.nothingToCancel, nothingToCancel), (Phrases.savedWithoutAlert, savedWithoutAlert),
            (RecapPhrases.started, recordingStarted), (RecapPhrases.alreadyRecording, alreadyRecording),
            (RecapPhrases.notRecording, notRecording), (RecapPhrases.notSummarised, recordingNotSummarised),
            (RecapPhrases.nothingHeard, recordingHeardNothing), (RecapPhrases.noMicrophone, noMicrophone),
            (RecapPhrases.stillSaving, stillSavingRecording), (ClientPhrases.noName, whichClient),
            ("Alerts are off, so I can't remind you.", alertsOff),
            ("I still can't tell which one, so I changed nothing.", stillUnsure),
            ("Idea saved.", "આઇડિયા સેવ કર્યો."), ("Yes?", ready),
            (Confirmation.saved, "સેવ કર્યું."), (Confirmation.notSaved, "સારું, સેવ નથી કર્યું."),
            (Confirmation.notCalled, "સારું, ફોન નથી કર્યો."), (Confirmation.sayYesOrNo, "હા કે ના કહો."),
        ],
        uniquingKeysWith: { first, _ in first })

    // MARK: - Times and days

    private static let weekdaysSpoken = [
        "રવિવારે", "સોમવારે", "મંગળવારે", "બુધવારે", "ગુરુવારે", "શુક્રવારે", "શનિવારે",
    ]
    private static let monthsSpoken = [
        "જાન્યુઆરીએ", "ફેબ્રુઆરીએ", "માર્ચે", "એપ્રિલે", "મેએ", "જૂને",
        "જુલાઈએ", "ઓગસ્ટે", "સપ્ટેમ્બરે", "ઓક્ટોબરે", "નવેમ્બરે", "ડિસેમ્બરે",
    ]

    /// "ચાર વાગ્યે", "સાડા ચાર વાગ્યે", "સવા પાંચ વાગ્યે", "પોણા છ વાગ્યે", "દોઢ વાગ્યે",
    /// "ચાર ને દસ મિનિટે". `hour` is 1 to 12.
    private static func spokenClock(hour: Int, minute: Int) -> String {
        let next = hour == 12 ? 1 : hour + 1
        switch minute {
        case 0: return numberWords[hour] + " વાગ્યે"
        case 15: return "સવા " + numberWords[hour] + " વાગ્યે"
        case 30:
            if hour == 1 { return "દોઢ વાગ્યે" }
            if hour == 2 { return "અઢી વાગ્યે" }
            return "સાડા " + numberWords[hour] + " વાગ્યે"
        case 45: return "પોણા " + numberWords[next] + " વાગ્યે"
        default: return numberWords[hour] + " ને " + numberWords[minute] + " મિનિટે"
        }
    }

    /// A clock time as it is said: 16:30 is "સાંજે સાડા ચાર વાગ્યે", 10:00 "સવારે દસ
    /// વાગ્યે", 13:30 "બપોરે દોઢ વાગ્યે", 17:45 "સાંજે પોણા છ વાગ્યે". `hour` is 0 to 23.
    public static func spokenTime(hour: Int, minute: Int) -> String {
        let hour24 = ((hour % 24) + 24) % 24
        let part: String
        switch hour24 {
        case 4..<12: part = "સવારે"
        case 12..<16: part = "બપોરે"
        case 16..<20: part = "સાંજે"
        default: part = "રાત્રે"
        }
        let hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12
        return part + " " + spokenClock(hour: hour12, minute: min(max(minute, 0), 59))
    }

    public static func spokenTime(_ date: Date, calendar: Calendar) -> String {
        spokenTime(hour: calendar.component(.hour, from: date), minute: calendar.component(.minute, from: date))
    }

    /// "આજે", "કાલે", "ગઈકાલે", the weekday within six days ("શુક્રવારે"), otherwise
    /// the date with its number in words: "અઢાર ડિસેમ્બરે".
    public static func spokenDay(_ date: Date, now: Date, calendar: Calendar) -> String {
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)
        ).day ?? 0
        switch days {
        case 0: return "આજે"
        case 1: return "કાલે"
        case -1: return "ગઈકાલે"
        default: break
        }
        let parts = calendar.dateComponents([.weekday, .day, .month], from: date)
        if (2...6).contains(days), let weekday = parts.weekday, (1...7).contains(weekday) {
            return weekdaysSpoken[weekday - 1]
        }
        guard let day = parts.day, let month = parts.month, (1...31).contains(day), (1...12).contains(month)
        else { return "" }
        return numberWords[day] + " " + monthsSpoken[month - 1]
    }

    /// "કાલે સવારે દસ વાગ્યે", "શુક્રવારે સાંજે સાડા ચાર વાગ્યે".
    public static func spokenWhen(_ date: Date, now: Date, calendar: Calendar) -> String {
        let day = spokenDay(date, now: now, calendar: calendar)
        let time = spokenTime(date, calendar: calendar)
        return day.isEmpty ? time : day + " " + time
    }

    // MARK: - Reminders, meetings, notes

    /// The Gujarati for `Phrases.confirmation`, or nil when the outcome carries an
    /// English sentence this does not know (the caller then speaks the English).
    /// A title is spoken as it was saved.
    public static func confirmation(
        for outcome: Outcome,
        now: Date,
        calendar: Calendar,
        askedDay: Date? = nil
    ) -> String? {
        switch outcome {
        case .save(let item):
            return saved(item, now: now, calendar: calendar)
        case .update(let item):
            if item.doneAt != nil { return "\(item.title) પૂરું થયું, નોંધી લીધું." }
            if let due = item.due {
                return "\(item.title) હવે \(spokenWhen(due, now: now, calendar: calendar)) રાખ્યું છે."
            }
            return "\(item.title) બદલી નાખ્યું."
        case .remove(let item):
            return "\(item.title) કાઢી નાખ્યું."
        case .askBack(let question):
            return askBack(question)
        case .refuse(let sentence):
            return fixed(sentence)
        case .choose(let items):
            let parts = items.map { describe($0, now: now, calendar: calendar) }
            return "\(spokenNumber(items.count)) મળ્યાં: \(list(parts)). કયું?"
        case .answer(let items):
            return answer(items, day: askedDay, now: now, calendar: calendar)
        case .cancelLast:
            return cancelled
        }
    }

    /// The Gujarati for `Phrases.answer`: what is next, or what a day holds.
    public static func answer(_ items: [Item], day: Date? = nil, now: Date, calendar: Calendar) -> String {
        if items.isEmpty {
            guard let day else { return "કંઈ મળ્યું નહીં." }
            return spokenDay(day, now: now, calendar: calendar) + " કંઈ નથી."
        }
        let readLimit = 5
        var parts = items.prefix(readLimit).map { describe($0, now: now, calendar: calendar) }
        if items.count > readLimit {
            parts.append("બીજાં " + spokenNumber(items.count - readLimit))
        }
        return list(parts) + "."
    }

    private static func saved(_ item: Item, now: Date, calendar: Calendar) -> String {
        if item.kind == .note { return noted }
        let isMeeting = item.kind == .meeting
        guard let due = item.due else {
            return isMeeting ? "મીટિંગ નોંધી લીધી, \(item.title)." : "યાદ રાખીશ, \(item.title)."
        }
        let when: String
        if let rule = item.repeatRule {
            when = repeatPhrase(rule) + " " + spokenTime(due, calendar: calendar)
        } else {
            when = spokenWhen(due, now: now, calendar: calendar)
        }
        guard isMeeting else { return "\(when) યાદ કરાવીશ, \(item.title)." }
        var sentence = "મીટિંગ નોંધી લીધી, \(when), \(item.title)."
        if item.leadMinutes > 0 {
            sentence += " \(spokenNumber(item.leadMinutes)) મિનિટ પહેલાં જણાવીશ."
        }
        return sentence
    }

    private static func repeatPhrase(_ rule: RepeatRule) -> String {
        switch rule {
        case .daily:
            return "દરરોજ"
        case .weekdays:
            return "સોમથી શુક્ર દરરોજ"
        case .weekly(let weekday):
            return (1...7).contains(weekday) ? "દર " + weekdaysSpoken[weekday - 1] : "દર અઠવાડિયે"
        case .monthly(let day):
            return (1...31).contains(day) ? "દર મહિનાની \(numberWords[day]) તારીખે" : "દર મહિને"
        }
    }

    private static func describe(_ item: Item, now: Date, calendar: Calendar) -> String {
        guard let due = item.due else { return item.title }
        return "\(spokenWhen(due, now: now, calendar: calendar)) \(item.title)"
    }

    /// "a", "a અને b", "a, b અને c".
    private static func list(_ parts: [String]) -> String {
        guard let last = parts.last else { return "" }
        if parts.count == 1 { return last }
        return parts.dropLast().joined(separator: ", ") + " અને " + last
    }

    /// The planner's ask-back questions: "8 am or 8 pm?", "What time tomorrow?",
    /// "What time on Friday?", "When should I remind you?", and the one for a time
    /// that has passed.
    private static func askBack(_ question: String) -> String? {
        if question == "When should I remind you?" { return "ક્યારે યાદ કરાવું?" }
        if question == "That time has passed. When should it be?" {
            return "એ સમય તો જતો રહ્યો. ક્યારે રાખું?"
        }
        let words = question.split(separator: " ").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "?.")) }
        if words.count == 5, words[1] == "am", words[2] == "or", words[4] == "pm" {
            let clock = words[0].split(separator: ":").compactMap { Int($0) }
            guard let hour = clock.first, (1...12).contains(hour) else { return nil }
            let minute = clock.count > 1 ? clock[1] : 0
            guard (0...59).contains(minute) else { return nil }
            // The two halves of the day as they are called at that hour.
            let halves: String
            switch hour {
            case 12: halves = "બપોરે કે મધરાતે"
            case 1...3: halves = "વહેલી સવારે કે બપોરે"
            case 4...7: halves = "સવારે કે સાંજે"
            default: halves = "સવારે કે રાત્રે"
            }
            return spokenClock(hour: hour, minute: minute) + ", " + halves + "?"
        }
        if words.count >= 3, words[0] == "What", words[1] == "time" {
            let days: [String: String] = [
                "today": "આજે", "tomorrow": "કાલે", "Sunday": "રવિવારે", "Monday": "સોમવારે",
                "Tuesday": "મંગળવારે", "Wednesday": "બુધવારે", "Thursday": "ગુરુવારે",
                "Friday": "શુક્રવારે", "Saturday": "શનિવારે",
            ]
            guard let day = days[words[words.count - 1]] else { return nil }
            return day + " કેટલા વાગ્યે?"
        }
        return nil
    }

    // MARK: - Money

    private static let categoriesSpoken: [MoneyCategory: String] = [
        .food: "ખાવા-પીવામાં", .travel: "મુસાફરીમાં", .fuel: "પેટ્રોલ-ડીઝલમાં", .shopping: "ખરીદીમાં",
        .bills: "બિલમાં", .rent: "ભાડામાં", .software: "સોફ્ટવેરમાં", .office: "ઓફિસ ખર્ચમાં",
        .health: "દવા-દાક્તરમાં", .education: "ભણતરમાં", .entertainment: "મનોરંજનમાં",
    ]

    /// "બે હજાર પાંચસો રૂપિયા", "એક રૂપિયો", "ચારસો પચાસ રૂપિયા પચાસ પૈસા".
    public static func spokenRupees(_ paise: Int) -> String {
        let magnitude = paise == Int.min ? Int.max : abs(paise)
        let whole = magnitude / 100
        let cents = magnitude % 100
        var text = whole == 1 ? "એક રૂપિયો" : spokenNumber(whole) + " રૂપિયા"
        if cents > 0 { text += " " + spokenNumber(cents) + " પૈસા" }
        return paise < 0 ? "માઇનસ " + text : text
    }

    /// The Gujarati for `MoneyPhrases.noted`: "અંગત ખર્ચ નોંધી લીધો, પાંચસો રૂપિયા,
    /// ખાવા-પીવામાં." / "Rao પાસેથી દસ હજાર રૂપિયા આવ્યા, નોંધી લીધું."
    public static func moneyNoted(_ entry: MoneyEntry) -> String {
        let amount = spokenRupees(entry.paise)
        if entry.isIncome {
            return entry.note.isEmpty
                ? "\(amount) આવ્યા, નોંધી લીધું."
                : "\(entry.note) પાસેથી \(amount) આવ્યા, નોંધી લીધું."
        }
        var sentence = (entry.isBusiness ? "ધંધાનો ખર્ચ" : "અંગત ખર્ચ") + " નોંધી લીધો, " + amount
        if let category = categoriesSpoken[entry.category] {
            sentence += ", " + category
        } else if !entry.note.isEmpty {
            sentence += ", " + entry.note
        }
        return sentence + "."
    }

    /// Asked before money is saved: "Rao પાસેથી પચાસ હજાર રૂપિયા આવ્યા. બરાબર છે?"
    static func moneyQuestion(_ entry: MoneyEntry, yesterday: Bool) -> String {
        let amount = spokenRupees(entry.paise)
        var sentence = yesterday ? "ગઈકાલે " : ""
        if entry.isIncome {
            sentence += entry.note.isEmpty ? "\(amount) આવ્યા" : "\(entry.note) પાસેથી \(amount) આવ્યા"
        } else {
            sentence += (entry.isBusiness ? "ધંધાનો ખર્ચ " : "અંગત ખર્ચ ") + amount
            if !entry.note.isEmpty {
                sentence += ", " + entry.note
            } else if let category = categoriesSpoken[entry.category] {
                sentence += ", " + category
            }
        }
        return sentence + ". બરાબર છે?"
    }

    /// The Gujarati for `MoneyPhrases.monthTotal`.
    public static func monthTotal(spentPaise: Int, receivedPaise: Int) -> String {
        if spentPaise == 0, receivedPaise == 0 { return "આ મહિને હજી કંઈ ખર્ચ કે આવક નથી." }
        if receivedPaise == 0 { return "આ મહિને \(spokenRupees(spentPaise)) ખર્ચ થયો." }
        return "આ મહિને \(spokenRupees(spentPaise)) ખર્ચ થયો અને \(spokenRupees(receivedPaise)) આવ્યા."
    }

    // MARK: - Meeting recording

    /// The Gujarati for `RecapPhrases.saved`: "મીટિંગ સેવ થઈ ગઈ. ત્રણ મુદ્દા અને બે કામ."
    public static func recordingSaved(points: Int, actions: Int) -> String {
        let pointWords = points == 1 ? "એક મુદ્દો" : spokenNumber(max(points, 0)) + " મુદ્દા"
        let actionWords: String
        switch actions {
        case ...0: actionWords = "કોઈ કામ નહીં"
        case 1: actionWords = "એક કામ"
        default: actionWords = spokenNumber(actions) + " કામ"
        }
        return "મીટિંગ સેવ થઈ ગઈ. \(pointWords) અને \(actionWords)."
    }

    // MARK: - People

    /// The Gujarati for `ReachRules.doing`.
    public static func reaching(_ way: ReachCommand.Way, name: String) -> String {
        switch way {
        case .call: return "\(name) ને ફોન લગાવું છું."
        case .message: return "\(name) માટે મેસેજ ખોલું છું."
        case .whatsapp: return "\(name) માટે વોટ્સએપ ખોલું છું."
        }
    }

    /// "I do not know anyone called X. Add them as a client or scan their card first."
    public static func unknownPerson(_ name: String) -> String {
        "\(name) નામનું કોઈ મારી પાસે નથી. પહેલાં એમને ક્લાયન્ટ તરીકે ઉમેરો અથવા એમનું કાર્ડ સ્કેન કરો."
    }

    public static func noNumber(_ name: String) -> String {
        "\(name) નો ફોન નંબર મારી પાસે નથી."
    }

    /// The Gujarati for `ClientPhrases.noteSaved`, `notFound` and `added`.
    public static func clientNoteSaved(_ name: String) -> String {
        "\(name) માટે નોંધી લીધું."
    }

    public static func clientNotFound(_ name: String) -> String {
        "\(name) નામનો કોઈ ક્લાયન્ટ નથી."
    }

    public static func clientAdded(_ name: String) -> String {
        "\(name) ને ક્લાયન્ટ તરીકે ઉમેર્યા."
    }
}
