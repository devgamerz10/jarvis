import Foundation

// A spoken Gujarati command, rebuilt as the English sentence the existing parsers and
// the planner already read. This recognises command frames and their slots; it does not
// translate. A sentence that fits no frame gives nil, and nothing is saved.

extension Gujarati {

    /// A recognised command. `kind` is nil when one of the rule parsers (money, recap,
    /// reach, client, idea) claims `english`; otherwise it is what the planner needs,
    /// with `title` already free of day and time words.
    public struct Command: Equatable, Sendable {
        public let english: String
        public let kind: HeardKind?
        public let title: String
    }

    /// "મને કાલે સવારે દસ વાગ્યે રાવને ફોન કરવાનું યાદ કરાવજે" gives
    /// "remind me to call Rao tomorrow at 10 am". Nil when it is not a command.
    public static func toEnglishCommand(
        _ text: String, now: Date = Date(), calendar: Calendar = .current
    ) -> String? {
        parse(text, now: now, calendar: calendar)?.english
    }

    /// `now` is only used for "પરમ દિવસે" and "ત્રણ દિવસ પછી", which English says as a weekday.
    public static func parse(_ text: String, now: Date = Date(), calendar: Calendar = .current) -> Command? {
        guard isGujarati(text) else { return nil }
        let spoken = settled(prepared(text))
        guard !spoken.isEmpty else { return nil }
        let clock = Clock(now: now, calendar: calendar)
        // The order matters: "યાદ કરાવજે" wins over the amount or the "ફોન કર" inside it.
        if let found = cancel(spoken) ?? recap(spoken) ?? noteAtStart(spoken) ?? noteAtEnd(spoken) {
            return found
        }
        if let found = reminder(spoken, clock) ?? question(spoken, clock) ?? money(spoken, clock) { return found }
        if let found = change(spoken) ?? reach(spoken) ?? meeting(spoken, clock) { return found }
        return remind(spoken, clock, said: false)
    }

    /// The answer to an ask-back, as English time words: "સાંજે" is "pm", "કાલે પાંચ
    /// વાગ્યે" is "tomorrow at 5 pm". Nil when the reply names no day or time.
    public static func toEnglishTime(
        _ text: String, now: Date = Date(), calendar: Calendar = .current
    ) -> String? {
        let spoken = prepared(text)
        if spoken.contains(where: { begins($0.key, with: midnight) }) { return "am" }
        let moment = takeTime(spoken, loose: true).moment
        if moment.isEmpty { return nil }
        if let part = moment.part, moment.hour == nil, moment.minutesAway == nil,
           moment.day == nil, moment.every == nil {
            return part == .morning ? "am" : "pm"
        }
        // Nobody can be asked twice, so a bare seven to eleven is taken as the morning.
        return english(moment, Clock(now: now, calendar: calendar), guess: true)
    }

    struct Clock {
        let now: Date
        let calendar: Calendar
    }

    private static func command(_ english: String, _ kind: HeardKind? = nil, title: String = "") -> Command {
        Command(english: english, kind: kind, title: title)
    }

    // MARK: - Words

    /// Politeness and filler, dropped wherever they are.
    private static let fillers = keys([
        "જરા", "જરાક", "પ્લીઝ", "પ્લીસ", "જાર્વિસ", "જારવિસ", "જાર્વીસ", "તો", "હે", "ઓકે", "અરે", "યાર",
    ])
    /// Dropped only at either end, where they address him or the assistant.
    private static let edgeFillers = keys(["ભાઈ", "ભઈ", "બોસ", "સર", "ને", "જો", "હો", "હા", "ચાલ", "ચાલો"])
    /// One word the speech model writes as two.
    private static let joins: [String: String] = keyed([
        "ફોલો અપ": "ફોલોઅપ", "વોટ્સ એપ": "વોટ્સએપ", "વોટ્સ અપ": "વોટ્સએપ", "ઈ મેલ": "ઇમેલ",
        "ભાવ પત્રક": "ભાવપત્રક", "ઓ ક્લોક": "ઓક્લોક",
    ])
    private static let dative = "ને"

    /// The words of the sentence with fillers gone, split words joined and a loose
    /// "ને" put back on the name it belongs to ("રાવ ને ફોન કર").
    static func prepared(_ text: String) -> [Word] {
        var list = words(text).filter { !fillers.contains($0.key) }
        while let first = list.first, edgeFillers.contains(first.key) { list.removeFirst() }
        while let last = list.last, edgeFillers.contains(last.key) { list.removeLast() }
        var out: [Word] = []
        for word in list {
            guard let last = out.last else {
                out.append(word)
                continue
            }
            if let whole = joins[last.key + " " + word.key] {
                out[out.count - 1] = Word(whole)
            } else if word.key == dative {
                // Between two numbers it is "and": "ચાર ને દસ".
                if numberParts(last.key) == nil { out[out.count - 1] = Word(last.raw + dative) }
            } else {
                out.append(word)
            }
        }
        return out
    }

    private enum Role { case to, of, at }

    private static let caseEndings: [(String, Role)] = [
        ("ને", .to), ("નું", .of), ("નુ", .of), ("ની", .of), ("નો", .of), ("નાં", .of), ("ના", .of),
        ("માં", .at), ("મા", .at),
    ]

    /// "રાવને" is Rao with "to"; "પેટ્રોલના" petrol with "of"; "બેંકમાં" bank with "at".
    /// Nil for a word that only happens to end like that ("સોની").
    private static func cased(_ word: Word) -> (stem: Word, role: Role)? {
        if names[word.key] != nil || nouns[word.key] != nil { return nil }
        // "કરવાનું" ends like "રાવનું" but is a verb.
        if dutyEndings.contains(where: { stem(word.key, minus: $0) != nil }) { return nil }
        // "દુકાને", "ઓફિસે": a place with "ે", not a name with "ને".
        if let head = stem(word.raw, minus: "\u{0AC7}"), nouns[key(head)] != nil { return (Word(head), .at) }
        for (ending, role) in caseEndings {
            guard let head = stem(word.raw, minus: ending) else { continue }
            let found = Word(head)
            if found.key.unicodeScalars.count >= 2 { return (found, role) }
        }
        return nil
    }

    /// Words that are never part of a name.
    private static let notNames = keys([
        "મને", "મારે", "અમને", "અમારે", "તને", "તમને", "એને", "તેને", "એમને", "તેમને", "કોને", "બધાને",
        "કોઈને", "મારા", "મારી", "મારું", "આ", "એ", "તે", "છે", "અને", "કે", "પણ", "શું", "કર", "કરો",
        "આજે", "કાલે", "હવે", "પછી", "માટે", "સાથે", "વિશે", "એક", "નવો", "નવું",
        "એમ", "તેમ", "બધા", "કોઈ", "પોતા", "અમ", "તમ", "જે", "જેમ", "કોઈક", "બધું", "કંઈ",
    ])
    /// Said after a name and left out: "રાવ સાહેબ".
    private static let droppedTitles = keys(["સાહેબ", "સર", "જી", "શ્રી", "શેઠ"])
    /// Said after a name and written onto it: "રમેશ ભાઈ" is Rameshbhai.
    private static let joinedTitles: [String: String] = keyed(["ભાઈ": "bhai", "બેન": "ben", "બહેન": "ben"])

    private static func couldBeName(_ word: Word) -> Bool {
        !notNames.contains(word.key) && nouns[word.key] == nil && numberParts(word.key) == nil
    }

    /// The Latin spelling of a spoken name of one to three words, or nil.
    private static func name(_ words: [Word]) -> String? {
        var parts: [String] = []
        for word in words {
            if droppedTitles.contains(word.key), !parts.isEmpty { continue }
            if let title = joinedTitles[word.key], let last = parts.last {
                parts[parts.count - 1] = last + title
                continue
            }
            guard couldBeName(word) else { return nil }
            parts.append(romanise(word.raw))
        }
        guard (1...3).contains(parts.count) else { return nil }
        return parts.joined(separator: " ")
    }

    // MARK: - Day and time

    enum PartOfDay: Equatable { case morning, afternoon, evening, night }

    enum Day: Equatable {
        case offset(Int)            // days from today
        case weekday(Int)           // 1 = Sunday
        case monthDay(Int)          // "પચ્ચીસ તારીખે"
        case date(day: Int, month: Int)
        case nextWeek
    }

    struct Moment: Equatable {
        var day: Day?
        /// As said, 1 to 12, or 13 to 23 from a written "16:00".
        var hour: Int?
        var minute = 0
        /// "am" or "pm" said outright ("ફોર પીએમ").
        var half: String?
        var part: PartOfDay?
        var minutesAway: Int?
        var every: String?

        var isEmpty: Bool {
            day == nil && hour == nil && part == nil && minutesAway == nil && every == nil
        }
    }

    private static let weekdayNames = [
        "", "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday",
    ]
    private static let monthNames = [
        "", "January", "February", "March", "April", "May", "June",
        "July", "August", "September", "October", "November", "December",
    ]
    private static let weekdayStems: [(String, Int)] = [
        ("રવિવાર", 1), ("સોમવાર", 2), ("મંગળવાર", 3), ("બુધવાર", 4), ("ગુરુવાર", 5), ("શુક્રવાર", 6), ("શનિવાર", 7),
    ].map { (key($0.0), $0.1) }
    private static let englishWeekdays: [String: Int] = keyed([
        "સન્ડે": 1, "મન્ડે": 2, "ટ્યુઝડે": 3, "વેનસડે": 4, "વેડનેસડે": 4, "થર્સડે": 5, "ફ્રાઇડે": 6, "સેટરડે": 7,
    ])
    private static let months: [String: Int] = keyed([
        "જાન્યુઆરી": 1, "ફેબ્રુઆરી": 2, "માર્ચ": 3, "એપ્રિલ": 4, "મે": 5, "જૂન": 6, "જુલાઈ": 7,
        "ઓગસ્ટ": 8, "સપ્ટેમ્બર": 9, "ઓક્ટોબર": 10, "નવેમ્બર": 11, "ડિસેમ્બર": 12,
    ])
    private static let dayStems: [(String, Int)] = [
        ("આજ", 0), ("કાલ", 1), ("આવતીકાલ", 1), ("ગઈકાલ", -1), ("પરમદિવસ", 2), ("પરમ", 2),
    ].map { (key($0.0), $0.1) }
    /// "", "ે", "એ", "ના", "ની", "નું", "નો", "થી": the endings a day word may carry.
    private static let dayEndings: Set<String> = Set(
        ["", "\u{0AC7}", "એ", "ના", "ની", "નું", "નો", "થી"].map(key))
    private static let nextWords = keys(["આવતા", "આવતી", "આવતે", "આવતો", "આવનારા", "નેક્સ્ટ", "આ"])
    private static let dailyWords = keys(["રોજ", "દરરોજ", "ડેઇલી", "રોજેરોજ"])
    private static let afterWords = keys(["પછી", "બાદ", "રહીને", "અંદર", "માં"])
    private static let amWords = keys(["એએમ"])
    private static let pmWords = keys(["પીએમ"])
    private static let minuteMarks = keys(["મિનિટે", "મિનિટ", "મિનિટએ"])
    private static let midnight = key("મધરાત")
    private static let atWords = keys(["એ", "પર", "પે"])
    private static let inEnding = key("માં")

    /// 1 for Sunday to 7 for Saturday.
    private static func weekday(_ key: String) -> Int? {
        if let english = englishWeekdays[key] { return english }
        for (stem, number) in weekdayStems {
            if let tail = rest(key, after: stem), dayEndings.contains(tail) { return number }
        }
        return nil
    }

    private static func dayOffset(_ key: String) -> Int? {
        for (stem, offset) in dayStems {
            if let tail = rest(key, after: stem), dayEndings.contains(tail) { return offset }
        }
        return nil
    }

    private static func partOfDay(_ key: String) -> PartOfDay? {
        if begins(key, with: Gujarati.key("સવાર")) || key == Gujarati.key("મોર્નિંગ") { return .morning }
        if begins(key, with: Gujarati.key("બપોર")) || key == Gujarati.key("આફ્ટરનૂન") { return .afternoon }
        if begins(key, with: Gujarati.key("સાંજ")) || key == Gujarati.key("ઇવનિંગ") { return .evening }
        if begins(key, with: Gujarati.key("રાત")) || key == Gujarati.key("નાઇટ") { return .night }
        return nil
    }

    private static func isOclock(_ key: String) -> Bool {
        begins(key, with: "વાગ") || key == "બજે" || key == Gujarati.key("ઓક્લોક")
    }

    /// Minutes in the unit, and whether the word itself says "in": "કલાકમાં".
    private static func timeUnit(_ key: String) -> (minutes: Int, marked: Bool)? {
        let units: [(String, Int)] = [("કલાક", 60), ("મિનિટ", 1), ("મિનટ", 1), ("દિવસ", 1_440), ("અઠવાડિયા", 10_080)]
        for (unit, minutes) in units {
            guard let tail = rest(key, after: Gujarati.key(unit)) else { continue }
            if tail.isEmpty { return (minutes, false) }
            if tail == inEnding { return (minutes, true) }
        }
        return nil
    }

    /// "એએમ", "પીએમ", "એ એમ", "પી એમ" at `index`: which half, and the word after it.
    private static func half(_ keys: [String], at index: Int) -> (half: String, end: Int)? {
        guard index < keys.count else { return nil }
        if amWords.contains(keys[index]) { return ("am", index + 1) }
        if pmWords.contains(keys[index]) { return ("pm", index + 1) }
        guard index + 1 < keys.count, keys[index + 1] == "એમ" else { return nil }
        if keys[index] == "એ" { return ("am", index + 2) }
        if keys[index] == key("પી") { return ("pm", index + 2) }
        return nil
    }

    /// "4:30", or "4.30" before "વાગ્યે".
    private static func writtenClock(_ key: String) -> (hour: Int, minute: Int)? {
        let pieces = key.split(whereSeparator: { $0 == ":" || $0 == "." })
        guard pieces.count == 2, pieces[1].count == 2,
              let hour = Int(pieces[0]), let minute = Int(pieces[1]), hour <= 23, minute <= 59
        else { return nil }
        return (hour, minute)
    }

    /// Takes the day and time words out of a sentence. `loose` also reads an English
    /// pair with no marker ("ફોર થર્ટી"); a money sentence must not.
    static func takeTime(_ words: [Word], loose: Bool) -> (moment: Moment, rest: [Word]) {
        let keys = words.map(\.key)
        var moment = Moment()
        var used = Set<Int>()
        var index = 0
        while index < keys.count {
            let end = timePiece(keys, at: index, into: &moment, loose: loose)
            if end > index {
                used.formUnion(index..<end)
                index = end
            } else {
                index += 1
            }
        }
        let rest = words.indices.filter { !used.contains($0) }.map { words[$0] }
        return (moment, rest)
    }

    private static let sorryWords = keys(["સોરી", "સૉરી"])
    private static let noWord = key("ના")

    /// "ચાર વાગ્યે ... સોરી પાંચ વાગ્યે": the time or day said after "sorry" (or "ના ના")
    /// takes the place of the one before it. Unchanged when there is nothing to replace.
    private static func settled(_ list: [Word]) -> [Word] {
        guard let mark = list.indices.last(where: { index in
            sorryWords.contains(list[index].key)
                || (index > 0 && list[index].key == noWord && list[index - 1].key == noWord)
        }) else { return list }
        let isNo = list[mark].key == noWord
        let before = list[..<(isNo ? mark - 1 : mark)].filter { !sorryWords.contains($0.key) }
        let after = Array(list[(mark + 1)...])
        let new = timePieces(after)
        let newHour = new.contains { $0.moment.hour != nil }
        let newDay = new.contains { $0.moment.day != nil }
        let newPart = new.contains { $0.moment.part != nil }
        let old = timePieces(before).filter {
            (newHour && $0.moment.hour != nil) || (newDay && $0.moment.day != nil)
                || (newPart && $0.moment.part != nil)
        }
        guard let place = old.first?.range.lowerBound else { return list }
        let dropped = Set(old.flatMap { Array($0.range) })
        let moved = Set(new.flatMap { Array($0.range) })
        var out = Array(before[..<place])
        out += after.indices.filter { moved.contains($0) }.map { after[$0] }
        out += before.indices.filter { $0 >= place && !dropped.contains($0) }.map { before[$0] }
        out += after.indices.filter { !moved.contains($0) }.map { after[$0] }
        return out
    }

    /// Each day or time piece of the sentence, with the words it takes up.
    private static func timePieces(_ words: [Word]) -> [(moment: Moment, range: Range<Int>)] {
        let keys = words.map(\.key)
        var found: [(moment: Moment, range: Range<Int>)] = []
        var index = 0
        while index < keys.count {
            var piece = Moment()
            let end = timePiece(keys, at: index, into: &piece, loose: true)
            if end > index { found.append((piece, index..<end)) }
            index = max(end, index + 1)
        }
        return found
    }

    /// Reads one piece of day or time at `start` into `moment`; returns the index after
    /// it, or `start` when the word is not about time.
    private static func timePiece(_ keys: [String], at start: Int, into moment: inout Moment, loose: Bool) -> Int {
        let key = keys[start]
        func at(_ index: Int) -> String { index < keys.count ? keys[index] : "" }

        // "રોજ", "દર સોમવારે"
        if dailyWords.contains(key) {
            moment.every = "every day"
            return start + 1
        }
        if key == "દર" {
            if dailyWords.contains(at(start + 1)) {
                moment.every = "every day"
                return start + 2
            }
            if let number = weekday(at(start + 1)) {
                moment.every = "every " + weekdayNames[number]
                return start + 2
            }
            return start
        }

        // "આવતી કાલે", "ગઈ કાલે", "પરમ દિવસે"
        if key == Gujarati.key("આવતી"), dayOffset(at(start + 1)) == 1 {
            moment.day = moment.day ?? .offset(1)
            return start + 2
        }
        if key == Gujarati.key("ગઈ"), dayOffset(at(start + 1)) == 1 {
            moment.day = moment.day ?? .offset(-1)
            return start + 2
        }
        if let offset = dayOffset(key) {
            moment.day = moment.day ?? .offset(offset)
            let next = at(start + 1)
            let spare = offset == 2 && (begins(next, with: "દિવસ") || begins(next, with: "દાડ"))
            return start + (spare ? 2 : 1)
        }
        // "સોમવારે", "આવતા સોમવારે", "આવતા અઠવાડિયે"
        if let number = weekday(key) {
            moment.day = moment.day ?? .weekday(number)
            return start + 1
        }
        if nextWords.contains(key) {
            if let number = weekday(at(start + 1)) {
                moment.day = moment.day ?? .weekday(number)
                return start + 2
            }
            if key != "આ", begins(at(start + 1), with: Gujarati.key("અઠવાડિય")) {
                moment.day = moment.day ?? .nextWeek
                return start + 2
            }
            return start
        }

        // "સવારે", "વહેલી સવારે", "મોડી રાત્રે"
        if key == Gujarati.key("વહેલી") || key == Gujarati.key("મોડી"), let part = partOfDay(at(start + 1)) {
            moment.part = moment.part ?? part
            return start + 2
        }
        if let part = partOfDay(key) {
            moment.part = moment.part ?? part
            return start + 1
        }

        // "4:30", "4.30 વાગ્યે"
        if let written = writtenClock(key) {
            let marked = isOclock(at(start + 1))
            guard key.contains(":") || marked || half(keys, at: start + 1) != nil else { return start }
            if moment.hour == nil {
                moment.hour = written.hour
                moment.minute = written.minute
            }
            if marked { return takeHalf(keys, at: start + 2, into: &moment) }
            return takeHalfAndAt(keys, at: start + 1, into: &moment)
        }

        if let quantity = readQuantity(keys, from: start) {
            let value = quantity.value
            let after = quantity.end
            let whole = value == value.rounded()

            // "બે કલાક પછી", "અડધા કલાકમાં", "ત્રણ દિવસ પછી"
            if let unit = timeUnit(at(after)), unit.marked || afterWords.contains(at(after + 1)) {
                setAway(value, unit: unit.minutes, into: &moment)
                return after + (unit.marked ? 1 : 2)
            }
            // "પચ્ચીસ તારીખે", "25 ડિસેમ્બરે"
            if whole, value >= 1, value <= 31 {
                if begins(at(after), with: Gujarati.key("તારીખ")) {
                    moment.day = moment.day ?? .monthDay(Int(value))
                    return after + 1
                }
                if let number = month(at(after)) {
                    moment.day = moment.day ?? .date(day: Int(value), month: number)
                    return after + 1
                }
            }
            guard value >= 0.5, value < 13 else { return start }
            // "સાડા ચાર વાગ્યે", "ચાર વાગીને વીસ મિનિટે"
            if isOclock(at(after)) {
                setClock(value, into: &moment)
                var end = after + 1
                if whole, let minutes = readNumber(keys, from: end), minutes.value < 60,
                   minuteMarks.contains(at(minutes.end)) {
                    if moment.hour == Int(value) { moment.minute = Int(minutes.value) }
                    end = minutes.end + 1
                }
                return takeHalf(keys, at: end, into: &moment)
            }
            // "ચાર ત્રીસ વાગ્યે", "ચાર ને દસ મિનિટે", "ફોર થર્ટી પીએમ", "ફોર થર્ટી"
            if whole, value >= 1, let minutes = readNumber(keys, from: after),
               minutes.value == minutes.value.rounded(), minutes.value < 60 {
                let next = at(minutes.end)
                let marked = isOclock(next) || minuteMarks.contains(next)
                let englishPair = loose && after == start + 1
                    && englishNumbers[key] != nil && englishNumbers[at(after)] != nil && minutes.value >= 10
                if marked || englishPair || half(keys, at: minutes.end) != nil {
                    if moment.hour == nil {
                        moment.hour = Int(value)
                        moment.minute = Int(minutes.value)
                    }
                    if marked { return takeHalf(keys, at: minutes.end + 1, into: &moment) }
                    return takeHalfAndAt(keys, at: minutes.end, into: &moment)
                }
            }
            // "ફોર પીએમ", "10 એએમ"
            if half(keys, at: after) != nil {
                setClock(value, into: &moment)
                return takeHalfAndAt(keys, at: after, into: &moment)
            }
            return start
        }

        // "કલાકમાં", "કલાક પછી": one of them.
        if let unit = timeUnit(key), unit.minutes >= 60, unit.marked || afterWords.contains(at(start + 1)) {
            setAway(1, unit: unit.minutes, into: &moment)
            return start + (unit.marked ? 1 : 2)
        }
        return start
    }

    private static func month(_ key: String) -> Int? {
        if let number = months[key] { return number }
        for ending in ["\u{0AC7}", "એ", "ના", "ની"] {
            if let head = stem(key, minus: Gujarati.key(ending)), let number = months[head] { return number }
        }
        return nil
    }

    private static func takeHalf(_ keys: [String], at index: Int, into moment: inout Moment) -> Int {
        guard let found = half(keys, at: index) else { return index }
        moment.half = moment.half ?? found.half
        return found.end
    }

    /// "ફોર પીએમ પર", "ટેન થર્ટી એ": the "at" said after a clock that has no "વાગ્યે".
    private static func takeHalfAndAt(_ keys: [String], at index: Int, into moment: inout Moment) -> Int {
        let end = takeHalf(keys, at: index, into: &moment)
        return end < keys.count && atWords.contains(keys[end]) ? end + 1 : end
    }

    /// 4.5 is half past four; 0.75 ("પોણા વાગ્યે") is a quarter to one.
    private static func setClock(_ value: Double, into moment: inout Moment) {
        guard moment.hour == nil else { return }
        let hour = Int(value.rounded(.down))
        moment.hour = hour == 0 ? 12 : hour
        moment.minute = Int(((value - Double(hour)) * 60).rounded())
    }

    private static func setAway(_ value: Double, unit: Int, into moment: inout Moment) {
        if unit >= 1_440 {
            moment.day = moment.day ?? .offset(Int((value * Double(unit / 1_440)).rounded()))
        } else if moment.minutesAway == nil {
            moment.minutesAway = Int((value * Double(unit)).rounded())
        }
    }

    /// The moment as the English the planner reads: "tomorrow at 10 am", "on Monday
    /// at 4:30 pm", "in 2 hours", "every day at 9 am".
    static func english(_ moment: Moment, _ clock: Clock, guess: Bool = false) -> String {
        var parts: [String] = []
        if let every = moment.every { parts.append(every) }
        if let minutes = moment.minutesAway {
            if minutes % 60 == 0 {
                parts.append("in \(minutes / 60) hour" + (minutes == 60 ? "" : "s"))
            } else {
                parts.append("in \(minutes) minute" + (minutes == 1 ? "" : "s"))
            }
            return parts.joined(separator: " ")
        }
        if moment.every == nil, let day = moment.day { parts.append(english(day, clock)) }
        if let time = clockText(moment, guess: guess) {
            parts.append("at " + time)
        } else if let part = moment.part {
            switch part {
            case .morning: parts.append("in the morning")
            case .afternoon: parts.append("in the afternoon")
            case .evening: parts.append("in the evening")
            case .night: parts.append("at night")
            }
        }
        return parts.joined(separator: " ")
    }

    private static func english(_ day: Day, _ clock: Clock) -> String {
        switch day {
        case .offset(let days):
            if days == 0 { return "today" }
            if days == 1 { return "tomorrow" }
            if days < 0 { return "yesterday" }
            // English has no sure word for the day after tomorrow; a weekday is exact.
            let start = clock.calendar.startOfDay(for: clock.now)
            let date = clock.calendar.date(byAdding: .day, value: days, to: start) ?? clock.now
            let parts = clock.calendar.dateComponents([.weekday, .day, .month], from: date)
            if days <= 6, let number = parts.weekday, (1...7).contains(number) {
                return "on " + weekdayNames[number]
            }
            guard let number = parts.day, let month = parts.month, (1...12).contains(month) else { return "" }
            return "on \(number) " + monthNames[month]
        case .weekday(let number):
            return "on " + weekdayNames[number]
        case .monthDay(let number):
            return "on the \(number)" + ordinalEnding(number)
        case .date(let number, let month):
            return "on \(number) " + monthNames[month]
        case .nextWeek:
            return "next week"
        }
    }

    private static func ordinalEnding(_ number: Int) -> String {
        if (11...13).contains(number % 100) { return "th" }
        switch number % 10 {
        case 1: return "st"
        case 2: return "nd"
        case 3: return "rd"
        default: return "th"
        }
    }

    /// "10 am", "4:30 pm", or a bare "8" when nothing says which half of the day:
    /// the planner then asks. Twelve and one to six with no part of day are the
    /// afternoon, since nobody sets a meeting for four in the night.
    private static func clockText(_ moment: Moment, guess: Bool) -> String? {
        guard var hour = moment.hour else { return nil }
        var half = moment.half
        if hour > 12 {
            hour -= 12
            half = "pm"
        } else if hour == 0 {
            hour = 12
            half = "am"
        }
        if half == nil {
            switch moment.part {
            case .morning?: half = hour == 12 ? "pm" : "am"
            case .afternoon?: half = hour == 10 || hour == 11 ? "am" : "pm"
            case .evening?: half = "pm"
            case .night?: half = hour == 12 || hour <= 4 ? "am" : "pm"
            case nil:
                if hour == 12 || hour <= 6 { half = "pm" } else if guess { half = "am" }
            }
        }
        var text = "\(hour)"
        if moment.minute > 0 { text += ":" + (moment.minute < 10 ? "0" : "") + "\(moment.minute)" }
        if let half { text += " " + half }
        return text
    }

    // MARK: - Cancel

    private static let cancelWords = keys(["રદ", "કેન્સલ", "અન્ડુ"])
    private static let cancelPhrases = keys(["રહેવા દે", "રહેવા દો", "જવા દે", "જવા દો", "ભૂલી જા", "ભૂલી જાઓ"])
    private static let pointers = keys(["એ", "તે", "એને", "તેને", "છેલ્લું", "પેલું", "આ"])
    private static let doWords = keys([
        "કર", "કરો", "કરી", "કરજે", "કરજો", "કરને", "દે", "દો", "દેજે", "નાખ", "નાખો", "નાખજે",
    ])

    /// "રદ કર", "કેન્સલ કરી દે", "રહેવા દે": undo the last thing saved.
    private static func cancel(_ words: [Word]) -> Command? {
        var keys = words.map(\.key)
        while let first = keys.first, pointers.contains(first) { keys.removeFirst() }
        guard let first = keys.first else { return nil }
        let orders = cancelWords.contains(first) && keys.dropFirst().allSatisfy { doWords.contains($0) }
        guard orders || cancelPhrases.contains(keys.joined(separator: " ")) else { return nil }
        return command("cancel that", .cancelLast)
    }

    // MARK: - Delete and done

    private static let removeWords = keys(["રદ", "કેન્સલ", "ડિલીટ", "કાઢી", "હટાવ", "હટાવી"])
    private static let doneEndings = keys([
        "થઈ ગયું", "થઈ ગયો", "થઈ ગઈ", "પતી ગયું", "પતી ગયો", "પતી ગઈ", "પૂરું થયું", "પૂરું થઈ ગયું", "ડન",
    ])

    /// "મહેતાની મીટિંગ કેન્સલ કર" deletes one named item; "રાવને ફોન થઈ ગયો" marks one done.
    private static func change(_ words: [Word]) -> Command? {
        let keys = words.map(\.key)
        if let at = keys.firstIndex(where: { removeWords.contains($0) }), at >= 1,
           keys[(at + 1)...].allSatisfy({ doWords.contains($0) }) {
            let found = title(takeTime(Array(words[..<at]), loose: true).rest)
            guard !found.text.isEmpty else { return nil }
            let article = found.clean && !found.text.contains("'") ? "the " : ""
            return command("delete " + article + found.text, .delete, title: found.text)
        }
        for size in [3, 2, 1] where keys.count > size {
            guard doneEndings.contains(keys.suffix(size).joined(separator: " ")) else { continue }
            let found = title(takeTime(Array(words.dropLast(size)), loose: true).rest)
            guard !found.text.isEmpty else { return nil }
            return command("mark " + found.text + " done", .markDone, title: found.text)
        }
        return nil
    }

    // MARK: - Meeting recording

    private static let meetingWord = key("મીટિંગ")
    private static let recordWords = keys(["રેકોર્ડ", "રેકોર્ડિંગ"])
    private static let startWords = keys(["શરૂ", "ચાલુ", "સ્ટાર્ટ"])
    private static let stopWords = keys(["બંધ", "પૂરી", "પૂરું", "સ્ટોપ", "ખતમ", "એન્ડ", "પૂર્ણ", "પતી"])
    private static let recapHelpers = keys(["કર", "કરો", "કરી", "કરજે", "કરને", "દે", "દો", "થઈ", "ગઈ", "નાખ"])

    private static func withoutOf(_ key: String) -> String {
        for ending in ofEndings {
            if let head = stem(key, minus: ending) { return head }
        }
        return key
    }

    /// "મીટિંગ શરૂ કર", "રેકોર્ડિંગ ચાલુ કર", "મીટિંગ બંધ કર", "મીટિંગ પૂરી થઈ ગઈ",
    /// "રાવ સાથે મીટિંગ શરૂ કર". Any other word makes it something else.
    private static func recap(_ words: [Word]) -> Command? {
        var rest = words
        var with = ""
        if let at = rest.firstIndex(where: { $0.key == key("સાથે") }), at >= 1 {
            guard let who = name(Array(rest[..<at])) else { return nil }
            with = " with " + who
            rest = Array(rest[(at + 1)...])
        }
        var meeting = false
        var record = false
        var start = false
        var stop = false
        for word in rest {
            let bare = withoutOf(word.key)
            if bare == meetingWord || word.key == meetingWord {
                meeting = true
            } else if recordWords.contains(bare) {
                record = true
            } else if startWords.contains(word.key) {
                start = true
            } else if stopWords.contains(word.key) {
                stop = true
            } else if !recapHelpers.contains(word.key) {
                return nil
            }
        }
        guard meeting || record, !(start && stop) else { return nil }
        // "મીટિંગ રેકોર્ડ કર" starts one without saying "start".
        if !start && !stop { start = meeting && record }
        if start { return command("start meeting" + with) }
        return stop && with.isEmpty ? command("stop meeting") : nil
    }

    // MARK: - Notes

    private static let noteWords = keys(["નોંધ", "નોટ", "નોંધી", "નોંધો", "નોંધજે", "લખ", "લખી", "લખો", "લખજે"])
    private static let noteHelpers = keys([
        "કર", "કરો", "કરી", "કરજે", "લે", "લો", "લેજે", "રાખ", "રાખો", "રાખજે", "દે", "કે", "લઈ",
    ])
    private static let forWords = keys(["માટે", "વિશે", "બાબતે"])
    private static let ideaWords = keys(["આઇડિયા", "આઈડીયા"])

    private static func body(_ words: [Word], from start: Int) -> String {
        var index = start
        while index < words.count, noteHelpers.contains(words[index].key) { index += 1 }
        guard index < words.count else { return "" }
        return words[index...].map(\.raw).joined(separator: " ")
    }

    /// "નોંધ કર ...", "નોટ કર કે ...", "યાદ રાખ ...", "આઇડિયા ...", and a client's
    /// note: "રાવ માટે નોંધ ...", "રાવની નોંધ ...". The note itself stays as spoken.
    private static func noteAtStart(_ words: [Word]) -> Command? {
        let keys = words.map(\.key)
        if let at = keys.firstIndex(where: { noteWords.contains($0) }), at >= 1, at <= 4,
           remindSpan(keys) == nil {
            var owner = Array(words[..<at])
            var who: String?
            if let last = owner.last, forWords.contains(last.key) {
                owner.removeLast()
                who = name(owner)
            } else if let last = owner.last, let found = cased(last), found.role == .of {
                owner[owner.count - 1] = found.stem
                who = name(owner)
            }
            if let who {
                let text = body(words, from: at + 1)
                return text.isEmpty ? nil : command("note for \(who): \(text)", title: text)
            }
        }
        guard let first = keys.first else { return nil }
        let second = keys.count > 1 ? keys[1] : ""
        if ideaWords.contains(first) || (ideaWords.contains(second) && first == key("નવો")) {
            let text = body(words, from: ideaWords.contains(first) ? 1 : 2)
            return text.isEmpty ? nil : command("idea " + text, title: text)
        }
        let remember = first == "યાદ" && begins(second, with: "રાખ")
        guard noteWords.contains(first) || remember else { return nil }
        let text = body(words, from: remember ? 2 : 1)
        return text.isEmpty ? nil : command("note " + text, .note, title: text)
    }

    /// "કાલે માલ આવશે એ નોંધી લે": the note first, the order after it.
    private static func noteAtEnd(_ words: [Word]) -> Command? {
        var rest = words
        while let last = rest.last, noteHelpers.contains(last.key) { rest.removeLast() }
        guard let last = rest.last, noteWords.contains(last.key) else { return nil }
        rest.removeLast()
        while let tail = rest.last, tail.key == "એ" || tail.key == "એમ" { rest.removeLast() }
        guard !rest.isEmpty else { return nil }
        let text = rest.map(\.raw).joined(separator: " ")
        return command("note " + text, .note, title: text)
    }

    // MARK: - Reminders

    /// After "યાદ": "કરાવ", "કરાવજે", "કરાવજો", "અપાવ", "અપાવજે", "દેવડાવજે".
    private static let remindStems = ["કરાવ", "અપાવ", "દેવડાવ", "દેવરાવ"].map(key)
    /// One word that is the order by itself: "રિમાઇન્ડર", "રીમાઇન્ડ", "એલાર્મ".
    private static let remindNouns = ["રિમાઇન્ડ", "રિમાયન્ડ", "રેમાઇન્ડ", "એલાર્મ", "અલાર્મ", "યાદકરાવ", "યાદઅપાવ"].map(key)
    private static let remindHelpers = keys([
        "કર", "કરો", "કરજે", "કરજો", "કરી", "મૂક", "મૂકો", "મૂકજે", "મૂકી", "સેટ", "રાખ", "રાખો", "રાખજે",
        "આપ", "આપો", "આપજે", "લગાવ", "લગાવજે", "દે", "દો", "દેજે", "દેજો", "જે", "જો", "નાખ",
    ])
    private static let selfWords = keys(["મને", "મારે", "અમને", "અમારે"])

    /// The words that ask for a reminder, wherever they stand in the sentence.
    private static func remindSpan(_ keys: [String]) -> Range<Int>? {
        for (index, key) in keys.enumerated() {
            var end: Int?
            if key == "યાદ", index + 1 < keys.count,
               remindStems.contains(where: { begins(keys[index + 1], with: $0) }) {
                end = index + 2
            } else if remindNouns.contains(where: { begins(key, with: $0) }) {
                end = index + 1
            }
            guard var stop = end else { continue }
            while stop < keys.count, remindHelpers.contains(keys[stop]) { stop += 1 }
            let start = index > 0 && keys[index - 1] == "એક" ? index - 1 : index
            return start..<stop
        }
        return nil
    }

    private static func reminder(_ words: [Word], _ clock: Clock) -> Command? {
        guard let span = remindSpan(words.map(\.key)) else { return nil }
        let rest = Array(words[..<span.lowerBound]) + Array(words[span.upperBound...])
        return remind(rest, clock, said: true)
    }

    /// `said` is false when nobody said "યાદ કરાવજે": then it is a reminder only if it
    /// is a thing to do with a time ("પાંચ વાગ્યે રાવને ફોન કર") or a duty ("રાવને ફોન
    /// કરવાનો છે", for which the planner asks when).
    private static func remind(_ words: [Word], _ clock: Clock, said: Bool) -> Command? {
        let (moment, left) = takeTime(words, loose: true)
        let found = title(left.filter { !selfWords.contains($0.key) })
        if !said {
            guard found.hasVerb || found.duty, !moment.isEmpty || found.duty, !found.text.isEmpty else {
                return nil
            }
        }
        var sentence = "remind me"
        if !found.text.isEmpty {
            sentence += (found.hasVerb || !found.clean ? " to " : " about ") + found.text
        }
        let when = english(moment, clock)
        if !when.isEmpty { sentence += " " + when }
        return command(sentence, .reminder, title: found.text)
    }

    // MARK: - Titles

    struct Title: Equatable {
        var text = ""
        var hasVerb = false
        /// False when a word could not be put into English: `text` is then Gujarati as spoken.
        var clean = true
        /// The sentence ends in "-વાનું": a thing that has to be done.
        var duty = false
    }

    /// Business and everyday nouns he says, most of them English already.
    static let nouns: [String: String] = keyed([
        "પેમેન્ટ": "payment", "ક્વોટેશન": "quote", "કોટેશન": "quote", "ભાવપત્રક": "quote", "ભાવ": "rate",
        "બિલ": "bill", "ઇન્વોઇસ": "invoice", "સેમ્પલ": "sample", "સેમ્પલો": "samples",
        "ડિલિવરી": "delivery", "ઓર્ડર": "order", "માલ": "goods", "ચેક": "cheque", "સ્ટોક": "stock",
        "રિપોર્ટ": "report", "ફાઇલ": "file", "ડિઝાઇન": "design", "કાપડ": "fabric", "સાડી": "saree",
        "સાડીઓ": "sarees", "હીરા": "diamonds", "હિસાબ": "accounts", "ઉઘરાણી": "collection",
        "ટ્રાન્સપોર્ટ": "transport", "પાર્સલ": "parcel", "કુરિયર": "courier", "જીએસટી": "GST",
        "ટેક્સ": "tax", "રિટર્ન": "return", "લોન": "loan", "હપ્તો": "installment", "હપ્તા": "installment",
        "પગાર": "salary", "ભાડું": "rent", "ભાડા": "rent", "એગ્રીમેન્ટ": "agreement",
        "કોન્ટ્રાક્ટ": "contract", "ડોક્યુમેન્ટ": "document", "ડોક્યુમેન્ટ્સ": "documents", "કાગળ": "papers",
        "મેઇલ": "email", "ઇમેલ": "email", "ઇમેઇલ": "email", "મેસેજ": "message", "મીટિંગ": "meeting",
        "બેઠક": "meeting", "મુલાકાત": "meeting", "અપોઇન્ટમેન્ટ": "appointment", "કોલ": "call", "ફોન": "phone",
        "પ્રોજેક્ટ": "project", "પ્રેઝન્ટેશન": "presentation", "વેબસાઇટ": "website", "એડવાન્સ": "advance",
        "બેલેન્સ": "balance", "રસીદ": "receipt", "ટિકિટ": "ticket", "ટિકિટો": "tickets", "વિઝા": "visa",
        "પાસપોર્ટ": "passport",
        "ડોક્ટર": "doctor", "વકીલ": "lawyer", "સીએ": "CA", "એકાઉન્ટન્ટ": "accountant", "ડ્રાઇવર": "driver",
        "મેનેજર": "manager", "સપ્લાયર": "supplier", "પાર્ટી": "party", "દલાલ": "broker",
        "ક્લાયન્ટ": "client", "કસ્ટમર": "customer", "ગ્રાહક": "customer", "કારીગર": "worker",
        "સ્ટાફ": "staff", "મમ્મી": "Mummy", "પપ્પા": "Papa", "પત્ની": "wife", "વાઇફ": "wife",
        "બેંક": "bank", "ઓફિસ": "office", "ફેક્ટરી": "factory", "કારખાનું": "factory", "કારખાના": "factory",
        "ઘર": "home", "દુકાન": "shop", "ગોડાઉન": "godown", "માર્કેટ": "market", "બજાર": "market",
        "એરપોર્ટ": "airport", "સ્ટેશન": "station", "હોસ્પિટલ": "hospital",
        "ચા": "tea", "કોફી": "coffee", "નાસ્તો": "snacks", "નાસ્તા": "snacks", "પેટ્રોલ": "petrol",
        "ડીઝલ": "diesel", "સીએનજી": "CNG", "લંચ": "lunch", "ડિનર": "dinner", "જમવાનું": "food",
        "જમવા": "food", "જમણ": "food", "ખાવાનું": "food", "રિક્ષા": "rickshaw", "ટેક્સી": "taxi",
        "ઓટો": "auto", "ટોલ": "toll", "પાર્કિંગ": "parking", "ટ્રેન": "train", "ફ્લાઇટ": "flight",
        "હોટલ": "hotel", "હોટેલ": "hotel", "દવા": "medicine", "દવાઓ": "medicines", "રિચાર્જ": "recharge",
        "મોબાઇલ": "mobile", "લાઇટ": "electricity", "વીજળી": "electricity", "પાણી": "water",
        "ઇન્ટરનેટ": "internet", "વાઇફાઇ": "wifi", "શાકભાજી": "vegetables", "શાક": "vegetables",
        "કરિયાણું": "groceries", "કરિયાણા": "groceries", "દૂધ": "milk", "ફળ": "fruits", "ફ્રૂટ": "fruits",
        "કપડાં": "clothes", "બૂટ": "shoes", "શૂઝ": "shoes", "ગિફ્ટ": "gift", "ફી": "fees",
        "સ્કૂલ": "school", "ટ્યુશન": "tuition", "બુક": "book", "ચોપડી": "book", "મૂવી": "movie",
        "પિક્ચર": "movie", "ગાડી": "car", "સર્વિસ": "service", "સ્ટેશનરી": "stationery",
        "પ્રિન્ટિંગ": "printing", "ઝેરોક્ષ": "xerox", "મીઠાઈ": "sweets", "વીમો": "insurance",
        "વીમા": "insurance", "ઇન્શ્યોરન્સ": "insurance", "મેન્ટેનન્સ": "maintenance",
        "સોફ્ટવેર": "software", "લેપટોપ": "laptop",
    ])

    /// A noun and "કરવું" that are one English verb: "ફોન કરવાનું" is "call".
    private static let nounVerbs: [String: String] = keyed([
        "ફોન": "call", "કોલ": "call", "મેસેજ": "message", "વોટ્સએપ": "whatsapp", "વોટ્સઅપ": "whatsapp",
        "મેઇલ": "email", "ઇમેલ": "email", "ઇમેઇલ": "email", "પેમેન્ટ": "pay", "ચેક": "check",
        "ફોલોઅપ": "follow up with", "ઓર્ડર": "order", "બુક": "book", "કન્ફર્મ": "confirm",
        "વાત": "talk to", "ટ્રાન્સફર": "transfer", "રિચાર્જ": "recharge", "સાઇન": "sign",
        "જમા": "deposit", "ઉઘરાણી": "collect payment from", "ડિલિવરી": "deliver", "રિન્યુ": "renew",
        "પ્રિન્ટ": "print", "તૈયાર": "prepare", "પૂરું": "finish", "કેન્સલ": "cancel",
    ])
    private static let doStems = ["કર", "કરાવ", "લગાવ", "લગાડ", "માર", "જોડ"].map(key)
    /// "ઓર્ડર આપવાનું", "મેસેજ મોકલવાનું": these nouns also take give and send.
    private static let sendNouns = keys(["ઓર્ડર", "મેસેજ", "મેઇલ", "ઇમેલ", "ઇમેઇલ", "વોટ્સએપ", "વોટ્સઅપ"])
    private static let sendStems = ["આપ", "મૂક", "મોકલ"].map(key)
    /// "મોકલી દેવાનું", "કરી નાખજે": the second verb adds nothing.
    private static let helperStems = ["દે", "નાખ"].map(key)
    private static let plainVerbs: [(String, String)] = [
        ("મળ", "meet"), ("મોકલ", "send"), ("લાવ", "bring"), ("લે", "get"), ("આપ", "give"), ("ભર", "pay"),
        ("પૂછ", "ask"), ("કહે", "tell"), ("ખરીદ", "buy"), ("મંગાવ", "order"), ("તપાસ", "check"),
        ("ઉપાડ", "collect"), ("બનાવ", "prepare"), ("લખ", "write"), ("વાંચ", "read"), ("પતાવ", "finish"),
        ("ચૂકવ", "pay"), ("પહોંચાડ", "deliver"), ("પહોંચ", "reach"),
    ].map { (key($0.0), $0.1) }
    /// Forms that follow no pattern: "લઈ" from "લે", and "to go".
    private static let exactVerbs: [String: String] = keyed([
        "લઈ": "get", "જવાનું": "go to", "જવાનો": "go to", "જવાની": "go to", "જવા": "go to",
        "જવું": "go to", "જજે": "go to", "જોવાનું": "check", "જોવા": "check", "જોવું": "check",
    ])
    /// "", "-વાનું", "-વાનો", "-વાની", "-વાના", "-વા", "-વું", "-વો", "-વી", "-જે", "-જો",
    /// "-ો", "-ી", "-ીને", "-ીશ", "-ને": the endings an order or a duty carries.
    private static let verbEndings: Set<String> = Set([
        "", "વાનું", "વાનો", "વાની", "વાના", "વા", "વું", "વો", "વી", "જે", "જો",
        "\u{0ACB}", "\u{0AC0}", "\u{0AC0}ને", "\u{0AC0}શ", "ને",
    ].map(key))
    private static let dutyEndings = ["વાનું", "વાનો", "વાની", "વાના"].map(key)
    /// Verbs whose object is the person: "call Rao", not "call to Rao".
    private static let personVerbs: Set<String> = [
        "call", "message", "whatsapp", "email", "meet", "ask", "tell", "talk to", "follow up with",
        "collect payment from",
    ]
    /// Verbs of going: "બેંકમાં જવાનું" is "go to the bank".
    private static let placeVerbs: Set<String> = ["go to", "reach"]
    private static let postpositions: [String: String] = keyed([
        "સાથે": "with", "પાસેથી": "from", "પાસે": "from", "તરફથી": "from", "માટે": "for",
        "વિશે": "about", "બાબતે": "about",
    ])
    private static let trailers = keys(["છે", "એ", "એમ", "કે", "તે", "પડશે"])

    private static func isVerb(_ key: String, _ stems: [String]) -> Bool {
        stems.contains { stem in
            guard let tail = rest(key, after: stem) else { return false }
            return verbEndings.contains(tail)
        }
    }

    private static func plainVerb(_ key: String) -> String? {
        if let exact = exactVerbs[key] { return exact }
        return plainVerbs.first(where: { isVerb(key, [$0.0]) })?.1
    }

    /// What a reminder or a meeting is about. When every word is known it comes out as
    /// clean English with names in Latin letters ("send quote to Rao"); otherwise it
    /// stays exactly as he said it, in Gujarati.
    static func title(_ subject: [Word]) -> Title {
        var words = subject
        while let last = words.last, trailers.contains(last.key) { words.removeLast() }
        guard let ending = words.last else { return Title() }
        var result = Title()
        result.duty = dutyEndings.contains { stem(ending.key, minus: $0) != nil }

        var keys = words.map(\.key)
        if keys.count >= 2, isVerb(keys[keys.count - 1], helperStems),
           stem(keys[keys.count - 2], minus: "\u{0ABF}") != nil {
            keys.removeLast()
        }
        var verb: String?
        var objectEnd = keys.count
        if let last = keys.last {
            let before = keys.count >= 2 ? keys[keys.count - 2] : ""
            let takes = isVerb(last, doStems) || (sendNouns.contains(before) && isVerb(last, sendStems))
            if takes, let phrase = nounVerbs[before] {
                verb = phrase
                objectEnd = keys.count - 2
            } else if let plain = plainVerb(last) {
                verb = plain
                objectEnd = keys.count - 1
            }
        }
        result.hasVerb = verb != nil

        var things: [String] = []      // nouns and possessives, in the order spoken
        var person: String?            // who it is done to: "રાવને"
        var links: [String] = []       // "with Mehta", "from Rao", "at the bank"
        var pending: [Word] = []       // unknown words that may yet be a name
        var clean = true
        let objects = Array(words[..<objectEnd])
        let objectKeys = objects.map(\.key)
        var index = 0
        while index < objects.count {
            let word = objects[index]
            index += 1
            if let link = postpositions[word.key] ?? postpositions[withoutOf(word.key)] {
                if let who = name(pending) {
                    links.append(link + " " + who)
                    pending = []
                } else if pending.isEmpty, let thing = things.popLast() {
                    links.append(link + " " + thing)
                } else {
                    clean = false
                }
            } else if let noun = nouns[word.key] {
                if !pending.isEmpty { clean = false }
                things.append(noun)
            } else if let amount = readNumber(objectKeys, from: index - 1) {
                // "દસ હજાર આપવાનું": a count or an amount, as digits.
                if !pending.isEmpty { clean = false }
                things.append(figure(amount.value))
                index = amount.end
            } else if let found = cased(word) {
                if let noun = nouns[found.stem.key], pending.isEmpty {
                    switch found.role {
                    case .to: person = person ?? noun
                    case .of: things.append(noun)
                    case .at: links.append("at the " + noun)
                    }
                } else if found.role != .at, stem(found.stem.key, minus: "ઓ") == nil,
                          let who = name(pending + [found.stem]) {
                    // A word with "ને" or "નું" that is no known noun is somebody's name.
                    pending = []
                    if found.role == .to { person = person ?? who } else { things.append(who + "'s") }
                } else {
                    clean = false
                }
            } else if couldBeName(word) {
                pending.append(word)
            } else {
                clean = false
            }
        }
        if !pending.isEmpty {
            // "રાવ ફોન કરવાનું": the "ને" was not heard.
            if let verb, person == nil, things.isEmpty, personVerbs.contains(verb), let who = name(pending) {
                person = who
            } else {
                clean = false
            }
        }
        guard clean else {
            result.clean = false
            result.text = words.map(\.raw).joined(separator: " ")
            return result
        }

        var parts: [String] = []
        let what = things.joined(separator: " ")
        if let verb {
            parts.append(verb)
            if placeVerbs.contains(verb) {
                if !what.isEmpty { parts.append("the " + what) }
                links = links.map { $0.hasPrefix("at ") ? String($0.dropFirst(3)) : $0 }
            } else if personVerbs.contains(verb) {
                if person == nil, let at = links.firstIndex(where: { $0.hasPrefix("with ") }) {
                    person = String(links.remove(at: at).dropFirst(5))
                }
                if let person {
                    parts.append(person)
                } else if verb.contains(" ") {
                    // "ફોલો અપ કરવાનું" with nobody named is "follow up", not "follow up with".
                    parts[0] = verb.split(separator: " ").dropLast().joined(separator: " ")
                }
                if !what.isEmpty { parts.append("about " + what) }
            } else {
                if !what.isEmpty { parts.append(what) }
                if let person { parts.append(what.isEmpty ? person : "to " + person) }
            }
        } else {
            if !what.isEmpty { parts.append(what) }
            if let person { parts.append(what.isEmpty ? person : "for " + person) }
        }
        parts.append(contentsOf: links)
        var text = parts.joined(separator: " ")
        if text.hasSuffix("'s") { text = String(text.dropLast(2)) }
        result.text = text
        return result
    }

    // MARK: - Meetings

    private static let meetingNouns = keys(["મીટિંગ", "બેઠક", "મુલાકાત", "અપોઇન્ટમેન્ટ"])
    /// "રાખ", "ગોઠવ", "ફિક્સ કર": an order to put a meeting in, even with no time yet.
    private static let meetingOrders = keys([
        "રાખ", "રાખો", "રાખજે", "રાખી", "રાખવાની", "ગોઠવ", "ગોઠવો", "ગોઠવજે", "ગોઠવી", "ફિક્સ",
        "સેટ", "કર", "કરો", "કરજે", "કરી", "નક્કી", "બુક", "એડ", "ઉમેર", "ઉમેરો", "દે",
        "નાખ", "મૂક", "મૂકો", "લખ", "લખી", "લે",
    ])
    /// Words around the meeting that are not its title.
    private static let meetingFill = keys(["છે", "થઈ", "એક", "મારી", "મારે", "અમારી"])

    /// "કાલે ચાર વાગ્યે મહેતા સાથે મીટિંગ છે" gives "meeting with Mehta tomorrow at 4 pm".
    private static func meeting(_ words: [Word], _ clock: Clock) -> Command? {
        guard words.contains(where: { meetingNouns.contains(withoutOf($0.key)) || meetingNouns.contains($0.key) })
        else { return nil }
        // "કાલે મીટિંગ કેટલા વાગ્યે છે" asks; it does not set one.
        if words.contains(where: { askWords.contains($0.key) || begins($0.key, with: key("કેટલ")) }) { return nil }
        let (moment, left) = takeTime(words, loose: true)
        // "બે મીટિંગ છે" tells something; with no time and no order it sets nothing.
        guard !moment.isEmpty || left.contains(where: { meetingOrders.contains($0.key) }) else { return nil }
        let found = title(left.filter { !meetingOrders.contains($0.key) && !meetingFill.contains($0.key) })
        let when = english(moment, clock)
        let text = found.text.isEmpty ? "meeting" : found.text
        var sentence = found.clean ? text : "meeting " + text
        if !when.isEmpty { sentence += " " + when }
        return command(sentence, .meeting, title: text)
    }

    // MARK: - Call, message, WhatsApp

    private static let reachWays: [String: String] = keyed([
        "ફોન": "call", "કોલ": "call", "રિંગ": "call",
        "વોટ્સએપ": "whatsapp", "વોટ્સઅપ": "whatsapp", "વ્હોટ્સએપ": "whatsapp", "વ્હોટ્સઅપ": "whatsapp",
        "વોટસએપ": "whatsapp", "વોટસઅપ": "whatsapp", "વોટ્સેપ": "whatsapp", "વોટ્સપ": "whatsapp",
        "મેસેજ": "message", "એસએમએસ": "message", "ટેક્સ્ટ": "message",
    ])
    private static let reachVerbs = keys([
        "કર", "કરો", "કરજે", "કરજો", "કરને", "કરી", "કરવો", "લગાવ", "લગાવો", "લગાવી", "લગાડ", "લગાડો",
        "જોડ", "જોડો", "માર", "મારો", "દે", "દો", "મોકલ", "મોકલો", "ખોલ", "ખોલો", "છે",
    ])

    /// "રાવને ફોન કર", "મહેતાને વોટ્સએપ કર", "ફોન લગાવ રાવને": a name and nothing else.
    private static func reach(_ words: [Word]) -> Command? {
        guard let at = words.firstIndex(where: { reachWays[$0.key] != nil }),
              let way = reachWays[words[at].key]
        else { return nil }
        var tail = Array(words[(at + 1)...])
        // "વોટ્સએપ પર મેસેજ કર" is still WhatsApp.
        if way == "whatsapp" { tail.removeAll { $0.key == key("મેસેજ") || $0.key == "પર" } }
        var who = Array(words[..<at])
        if who.isEmpty {
            let verbs = tail.prefix(while: { reachVerbs.contains($0.key) }).count
            who = Array(tail[verbs...])
            tail = Array(tail[..<verbs])
        }
        guard tail.allSatisfy({ reachVerbs.contains($0.key) }), let last = who.last else { return nil }
        if let found = cased(last) {
            // "રાવનો ફોન છે" is not an order to call.
            guard found.role == .to else { return nil }
            who[who.count - 1] = found.stem
        } else if tail.isEmpty {
            return nil
        }
        guard let person = name(who) else { return nil }
        return command(way + " " + person)
    }

    // MARK: - Questions

    private static let askWords = keys(["શું", "કઈ", "કયા", "કયું", "કયો", "ક્યારે", "કોણ", "કોઈ", "કશું"])
    private static let aboutWords = keys(["વિશે", "બાબતે", "અંગે"])
    private static let briefWords = keys([
        "શું", "ખબર", "છે", "માહિતી", "વિગત", "કહે", "કહો", "જણાવ", "જણાવો", "બતાવ", "બતાવો", "બોલ",
        "જાણું", "છું", "મને", "આપ", "આપો", "બધું", "કંઈ",
    ])
    private static let infoWords = keys(["માહિતી", "વિગત", "ડિટેલ", "ડિટેલ્સ", "બ્રીફ"])
    private static let numberWord = key("નંબર")
    private static let numberAsks = keys([
        "નંબર", "શું", "છે", "આપ", "આપો", "બોલ", "કહે", "બતાવ", "કયો", "મોબાઇલ", "ફોન", "મને",
    ])
    private static let nextCues = keys(["નેક્સ્ટ", "આગળ", "આગલી", "આગામી"])
    private static let scheduleWords = keys([
        "મારે", "મારું", "મારી", "મારા", "શું", "છે", "કઈ", "કયા", "કયું", "કેટલી", "કેટલા", "કેટલું",
        "મીટિંગ", "મીટિંગો", "કામ", "કામો", "શેડ્યૂલ", "પ્રોગ્રામ", "રિમાઇન્ડર", "રિમાઇન્ડરો", "બાકી",
        "કોઈ", "કશું", "કરવાનું", "પ્લાન", "બતાવ", "કહે", "બોલ", "જણાવ", "લિસ્ટ", "આ", "અઠવાડિયે",
        "અઠવાડિયામાં", "હવે", "પછી", "નેક્સ્ટ", "આગળ", "આગલી", "આગામી", "ક્યારે", "મને", "કંઈ",
        "વાગ્યે", "વાગે",
    ])
    private static let planWords = keys(["શેડ્યૂલ", "પ્રોગ્રામ", "પ્લાન"])
    private static let totalWords = keys(["ટોટલ", "કુલ"])

    /// The owner at the front of "રાવનો નંબર ...": the name and where the rest begins.
    private static func owner(_ words: [Word]) -> (name: String, next: Int)? {
        for index in words.indices.prefix(3) {
            guard let found = cased(words[index]) else { continue }
            guard found.role == .of, let who = name(Array(words[..<index]) + [found.stem]) else { return nil }
            return (who, index + 1)
        }
        return nil
    }

    /// The questions the app already answers in English: the day, what is next, the
    /// month's spending, what is known about a person, a person's number.
    private static func question(_ words: [Word], _ clock: Clock) -> Command? {
        let keys = words.map(\.key)
        let said = Set(keys)
        let asksAmount = keys.contains { begins($0, with: Gujarati.key("કેટલ")) }
        let asks = asksAmount || !said.isDisjoint(with: askWords)

        // "રાવ વિશે શું ખબર છે", "રાવ વિશે કહે"
        if let at = keys.firstIndex(where: { aboutWords.contains($0) }), at >= 1, at <= 3,
           keys[(at + 1)...].allSatisfy({ briefWords.contains($0) }), let who = name(Array(words[..<at])) {
            return command("what do I know about " + who)
        }
        // "રાવની માહિતી આપ", "રાવનો નંબર શું છે"
        if let found = owner(words), found.next < keys.count {
            let tail = keys[found.next...]
            if infoWords.contains(keys[found.next]), tail.dropFirst().allSatisfy({ briefWords.contains($0) }) {
                return command("what do I know about " + found.name)
            }
            if tail.contains(numberWord), tail.allSatisfy({ numberAsks.contains($0) }) {
                return command("what is \(found.name)'s number")
            }
        }
        // "આ મહિને કેટલો ખર્ચ થયો", "આજનો ટોટલ ખર્ચ"
        if keys.contains(where: { begins($0, with: Gujarati.key("ખર્ચ")) }),
           asksAmount || !said.isDisjoint(with: totalWords) {
            var period = "this month"
            if keys.contains(where: { dayOffset($0) == 0 }) {
                period = "today"
            } else if keys.contains(where: { begins($0, with: Gujarati.key("અઠવાડિય")) }) {
                period = "this week"
            } else if keys.contains(where: { $0 == Gujarati.key("ગયા") || $0 == Gujarati.key("ગયે") }) {
                period = "last month"
            }
            return command("how much did I spend " + period)
        }

        guard asks || !said.isDisjoint(with: planWords) else { return nil }
        let thisWeek = keys.contains { begins($0, with: Gujarati.key("અઠવાડિય")) }
            && !keys.contains { nextWords.contains($0) && $0 != "આ" }
        let (moment, left) = takeTime(words, loose: false)
        guard moment.hour == nil, moment.minutesAway == nil, moment.every == nil,
              left.allSatisfy({ scheduleWords.contains($0.key) })
        else { return nil }
        // "હવે પછી શું છે", "નેક્સ્ટ મીટિંગ ક્યારે છે"
        let next = (said.contains("હવે") && moment.day == nil) || !said.isDisjoint(with: nextCues)
            || (said.contains(Gujarati.key("પછી")) && moment.day == nil)
        if next {
            if said.contains(meetingWord) { return command("when is my next meeting", .question) }
            if keys.contains(where: { begins($0, with: remindNouns[0]) }) {
                return command("what is my next reminder", .question)
            }
            return command("what's next", .question)
        }
        // "આજે મારે શું છે", "કાલે કોઈ મીટિંગ છે", "આ અઠવાડિયે શું છે"
        var day = "today"
        if thisWeek {
            day = "this week"
        } else if let named = moment.day {
            day = english(named, clock)
        }
        return day.isEmpty ? nil : command("what do I have " + day, .question)
    }

    // MARK: - Money

    private static let rupeeStems = ["રૂપિય", "રૂપય"].map(key)
    private static let rupeeShort = key("રૂ")
    private static let incomeVerbs = ["આવ્ય", "આવી", "આવેલ", "મળ્ય", "મળી", "જમા", "રિસીવ", "ક્રેડિટ"].map(key)
    private static let expenseVerbs = [
        "ખર્ચ", "વાપર્ય", "ચૂકવ્ય", "ચૂકવી", "ભર્ય", "આપ્ય", "આપી", "ખરીદ", "લીધ", "ઉડાવ્ય",
    ].map(key)
    private static let moneyHelpers = keys([
        "મેં", "અમે", "કર્યું", "કર્યો", "કર્યા", "કરી", "થયા", "થયો", "થયું", "ગયા", "ગયો", "દીધા",
        "દીધું", "નાખ્યા", "છે", "પેમેન્ટ", "ટોટલ", "કુલ", "પૂરા", "રોકડા", "કેશ", "નો", "નું", "ના",
    ])
    private static let sides: [String: String] = keyed([
        "ધંધાના": "business", "ધંધાનો": "business", "ધંધાનું": "business", "ધંધા": "business",
        "બિઝનેસ": "business", "બિઝનેસના": "business", "કંપનીના": "business",
        "પર્સનલ": "personal", "અંગત": "personal", "ઘરના": "personal", "ઘરનો": "personal",
        "ઘરનું": "personal", "પોતાના": "personal",
    ])
    private static let sourceWords = keys(["પાસેથી", "તરફથી"])
    private static let rides: Set<String> = ["rickshaw", "taxi", "auto", "train", "flight", "car"]
    private static let itemMarks = keys(["માટે", "પાછળ", "પેટે", "માં"])

    /// "500", or "450.5" when it is not whole.
    private static func figure(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(value)
    }

    private static func isRupee(_ key: String) -> Bool {
        key == rupeeShort || rupeeStems.contains { begins(key, with: $0) }
    }

    /// "પાંચસો રૂપિયા ચા નાસ્તામાં ખર્ચ્યા" gives "spent 500 on tea snacks"; "રાવ પાસેથી
    /// દસ હજાર આવ્યા" gives "received 10000 from Rao"; "પેટ્રોલના બે હજાર" gives
    /// "spent 2000 on petrol". The amount is always digits.
    private static func money(_ words: [Word], _ clock: Clock) -> Command? {
        let (moment, left) = takeTime(words, loose: false)
        guard moment.hour == nil, moment.minutesAway == nil, moment.every == nil else { return nil }
        let keys = left.map(\.key)
        var firstNumber: (value: Double, end: Int)?
        var amountStart = 0
        for index in keys.indices {
            if let read = readNumber(keys, from: index) {
                firstNumber = read
                amountStart = index
                break
            }
        }
        guard let amount = firstNumber else { return nil }

        var rupees = false
        var income = false
        var spent = false
        var marked = false             // "પેટ્રોલના", "ચા માટે": a word says what it was for
        var side: String?
        var items: [String] = []
        var payee: String?
        var source: String?
        var owner: String?
        var pending: [Word] = []
        for (index, word) in left.enumerated() where index < amountStart || index >= amount.end {
            let key = word.key
            if isRupee(key) {
                rupees = true
            } else if incomeVerbs.contains(where: { begins(key, with: $0) }) {
                income = true
            } else if expenseVerbs.contains(where: { begins(key, with: $0) }) {
                spent = true
            } else if moneyHelpers.contains(key) {
                continue
            } else if let found = sides[key] {
                side = found
            } else if sourceWords.contains(key) {
                guard let who = name(pending) else { return nil }
                source = who
                pending = []
            } else if itemMarks.contains(key) {
                marked = true
                items.append(contentsOf: pending.map(\.raw))
                pending = []
            } else if let item = nouns[key] {
                items.append(item)
            } else if let found = cased(word) {
                if let item = nouns[found.stem.key] {
                    items.append(item)
                    marked = marked || found.role != .to
                } else if found.role == .at {
                    items.append(contentsOf: pending.map(\.raw) + [found.stem.raw])
                    pending = []
                    marked = true
                } else if let who = name(pending + [found.stem]) {
                    pending = []
                    if found.role == .to { payee = who } else { owner = who }
                } else {
                    return nil
                }
            } else {
                pending.append(word)
            }
        }
        // Without "રૂપિયા", loose words mean this is about something else:
        // "પાંચસો મીટર કાપડ આવ્યું" is cloth, not money.
        if !pending.isEmpty {
            guard rupees else { return nil }
            items.append(contentsOf: pending.map(\.raw))
        }
        let isIncome = source != nil || (income && !spent)
        if let owner {
            if isIncome { source = source ?? owner } else { items.insert(owner, at: 0) }
            marked = true
        }
        guard income || spent || marked || payee != nil || (rupees && !items.isEmpty) else { return nil }
        guard rupees || amount.value >= 100 else { return nil }

        // "રિક્ષા ભાડું" is a fare, not the rent.
        if items.contains(where: { rides.contains($0) }) { items = items.map { $0 == "rent" ? "fare" : $0 } }

        let digits = figure(amount.value)
        let what = items.joined(separator: " ")
        var sentence: String
        if isIncome {
            sentence = "received " + digits
            if let source {
                sentence += " from " + source
            } else if !what.isEmpty {
                sentence += " for " + what
            }
        } else if let payee {
            sentence = "paid " + digits + " to " + payee + (what.isEmpty ? "" : " for " + what)
        } else {
            sentence = "spent " + digits + (what.isEmpty ? "" : " on " + what)
        }
        // With a past verb, "કાલે" is yesterday.
        if case .offset(let days)? = moment.day, days != 0 { sentence += " yesterday" }
        if let side { sentence += " " + side }
        return command(sentence)
    }
}
