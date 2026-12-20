import XCTest
@testable import JarvisCore

private let calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Asia/Kolkata")!
    return c
}()

private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    var parts = DateComponents()
    parts.year = 2026
    parts.month = 12
    parts.day = day
    parts.hour = hour
    parts.minute = minute
    return calendar.date(from: parts)!
}

private let now = date(15, 10, 20)   // Tuesday 15 December 2026

private func english(_ text: String) -> String? {
    Gujarati.toEnglishCommand(text, now: now, calendar: calendar)
}

private func number(_ text: String) -> Double? {
    Gujarati.readNumber(Gujarati.words(text).map(\.key), from: 0)?.value
}

/// Each sentence as the speech model writes it, and the English it must become.
private func check(_ pairs: [(String, String)], file: StaticString = #filePath, line: UInt = #line) {
    for (spoken, expected) in pairs {
        XCTAssertEqual(english(spoken), expected, spoken, file: file, line: line)
    }
}

final class GujaratiTests: XCTestCase {

    // MARK: - Script

    func testIsGujarati() {
        XCTAssertTrue(Gujarati.isGujarati("કાલે ચાર વાગ્યે મીટિંગ છે"))
        XCTAssertTrue(Gujarati.isGujarati("રાવને call કર"))
        XCTAssertTrue(Gujarati.isGujarati("₹500 પેટ્રોલ"))
        XCTAssertFalse(Gujarati.isGujarati("remind me to call Rao tomorrow"))
        XCTAssertFalse(Gujarati.isGujarati("please schedule the quarterly review meeting with રાવ"))
        XCTAssertFalse(Gujarati.isGujarati("कल चार बजे मीटिंग है"))
        XCTAssertFalse(Gujarati.isGujarati("12345"))
        XCTAssertFalse(Gujarati.isGujarati(""))
    }

    func testEnglishIsLeftToTheEnglishParsers() {
        XCTAssertNil(english("call Rao tomorrow"))
        XCTAssertNil(english(""))
    }

    func testSpellingsTheEarCannotTellApartAreOneWord() {
        XCTAssertEqual(Gujarati.key("મીટિંગ"), Gujarati.key("મિટીંગ"))
        XCTAssertEqual(Gujarati.key("મીટિંગ"), Gujarati.key("મીટીન્ગ"))
        XCTAssertEqual(Gujarati.key("પચ્ચીસ"), Gujarati.key("પચીસ"))
        XCTAssertEqual(Gujarati.key("શનિવાર"), Gujarati.key("સનીવાર"))
        XCTAssertNotEqual(Gujarati.key("કાલ"), Gujarati.key("કલાક"))
    }

    // MARK: - Reminders

    func testReminders() {
        check([
            ("મને કાલે સવારે દસ વાગ્યે રાવને ફોન કરવાનું યાદ કરાવજે", "remind me to call Rao tomorrow at 10 am"),
            ("બે કલાક પછી પેમેન્ટ ચેક કરવાનું યાદ અપાવજે", "remind me to check payment in 2 hours"),
            ("આવતા સોમવારે સવા પાંચ વાગ્યે ધર્મેશને ક્વોટેશન મોકલવાનું યાદ કરાવજો", "remind me to send quote to Dharmesh on Monday at 5:15 pm"),
            ("શુક્રવારે પોણા છ વાગ્યે રાવ પાસેથી પેમેન્ટ લેવાનું યાદ કરાવજે", "remind me to get payment from Rao on Friday at 5:45 pm"),
            ("કાલે 4:30 વાગ્યે બેંકમાં ચેક જમા કરવાનું રિમાઇન્ડર મૂક", "remind me to deposit cheque at the bank tomorrow at 4:30 pm"),
            ("આજે રાત્રે નવ વાગ્યે લાઇટ બિલ ભરવાનું યાદ કરાવજે", "remind me to pay electricity bill today at 9 pm"),
            ("સાંજે સાત વાગ્યે ધર્મેશ પટેલને પેમેન્ટ માટે ફોન કરવાનું યાદ અપાવ", "remind me to call Dharmesh Patel for payment at 7 pm"),
            ("કાલે બપોરે બાર વાગ્યે મહેતાને સેમ્પલ આપવાનું યાદ કરાવજે", "remind me to give sample to Mehta tomorrow at 12 pm"),
            ("મહેતા સાથે વાત કરવાનું યાદ કરાવજે કાલે સવારે નવ વાગ્યે", "remind me to talk to Mehta tomorrow at 9 am"),
            ("કાલે સાંજે છ વાગ્યે મીટિંગનું રિમાઇન્ડર મૂકજે", "remind me about meeting tomorrow at 6 pm"),
            ("રોજ સવારે નવ વાગ્યે દવા લેવાનું યાદ કરાવજે", "remind me to get medicine every day at 9 am"),
            ("દરરોજ રાત્રે આઠ વાગ્યે હિસાબ ચેક કરવાનું યાદ કરાવજે", "remind me to check accounts every day at 8 pm"),
            ("સોમવારે સવારે નવ વાગ્યે ઓફિસે પહોંચવાનું યાદ કરાવજે", "remind me to reach the office on Monday at 9 am"),
            ("રવિવારે સવારે છ વાગે એરપોર્ટ જવાનું યાદ કરાવજે", "remind me to go to the airport on Sunday at 6 am"),
            ("રાવને દસ હજાર આપવાનું યાદ કરાવજે કાલે", "remind me to give 10000 to Rao tomorrow"),
            ("કાલે આઠ વાગ્યે રાવને ફોન કરવાનું યાદ કરાવજે", "remind me to call Rao tomorrow at 8"),
        ])
    }

    func testReminderDaysAndClockWords() {
        check([
            ("અડધા કલાકમાં રાવને ફોન કરવાનું યાદ કરાવ", "remind me to call Rao in 30 minutes"),
            ("દસ મિનિટ પછી ફોન કરવાનું યાદ કરાવ", "remind me to call in 10 minutes"),
            ("એક કલાક પછી બેંક જવાનું યાદ કરાવ", "remind me to go to the bank in 1 hour"),
            ("કલાકમાં ઓર્ડર કન્ફર્મ કરવાનું યાદ કરાવજે", "remind me to confirm order in 1 hour"),
            ("સવા કલાકમાં ફોલો અપ કરવાનું યાદ કરાવજે", "remind me to follow up in 75 minutes"),
            ("પરમ દિવસે સાંજે સાડા ચાર વાગ્યે મહેતાને મળવાનું યાદ કરાવજે", "remind me to meet Mehta on Thursday at 4:30 pm"),
            ("ત્રણ દિવસ પછી ઇન્વોઇસ મોકલવાનું યાદ કરાવજે", "remind me to send invoice on Friday"),
            ("દસ દિવસ પછી લોનનો હપ્તો ભરવાનું યાદ કરાવજે", "remind me to pay loan installment on 25 December"),
            ("25 ડિસેમ્બરે રાવને બિલ મોકલવાનું યાદ કરાવજે", "remind me to send bill to Rao on 25 December"),
            ("પચ્ચીસ તારીખે જીએસટી રિટર્ન ભરવાનું યાદ કરાવજે", "remind me to pay GST return on the 25th"),
            ("આજે રાત્રે સાડા દસ વાગ્યે ઇમેલ મોકલવાનું યાદ કરાવજે", "remind me to email today at 10:30 pm"),
            ("કાલે રાત્રે બાર વાગ્યે રિપોર્ટ મોકલવાનું યાદ કરાવજે", "remind me to send report tomorrow at 12 am"),
            ("આવતી કાલે ચાર ને દસ મિનિટે સ્ટાફને પગાર આપવાનું યાદ કરાવજે", "remind me to give salary to staff tomorrow at 4:10 pm"),
        ])
    }

    func testAThingToDoWithATimeIsAReminder() {
        check([
            ("પાંચ વાગ્યે રાવને ફોન કર", "remind me to call Rao at 5 pm"),
            ("રાવને ફોન કરવાનો છે", "remind me to call Rao"),
            ("રાવને ફોન કરવાનું છે કાલે", "remind me to call Rao tomorrow"),
            ("કાલે સાંજે પાંચ વાગ્યે દુકાને જવાનું છે", "remind me to go to the shop tomorrow at 5 pm"),
        ])
    }

    func testATitleThatCannotBeMappedStaysGujarati() {
        check([
            ("કાલે સવારે દુકાનનું શટર રીપેર કરાવવાનું યાદ કરાવજે", "remind me to દુકાનનું શટર રીપેર કરાવવાનું tomorrow in the morning"),
        ])
    }

    // MARK: - Meetings

    func testMeetings() {
        check([
            ("કાલે ચાર વાગ્યે મહેતા સાથે મીટિંગ છે", "meeting with Mehta tomorrow at 4 pm"),
            ("કાલે ફોર પીએમ મહેતા સાથે મીટિંગ રાખ", "meeting with Mehta tomorrow at 4 pm"),
            ("શનિવારે સવારે અગિયાર વાગ્યે શાહ સાથે મીટિંગ ગોઠવ", "meeting with Shah on Saturday at 11 am"),
            ("દર સોમવારે દસ વાગ્યે સ્ટાફ મીટિંગ છે", "staff meeting every Monday at 10"),
            ("કાલે બપોરે દોઢ વાગ્યે લંચ મીટિંગ છે", "lunch meeting tomorrow at 1:30 pm"),
            ("ગુરુવારે સવારે ટેન થર્ટી એ રાવ સાથે મીટિંગ છે", "meeting with Rao on Thursday at 10:30 am"),
            ("કાલે ફોર થર્ટી પીએમ પર ડોક્ટરની અપોઇન્ટમેન્ટ છે", "doctor appointment tomorrow at 4:30 pm"),
            ("કાલે પોણા વાગ્યે મીટિંગ છે", "meeting tomorrow at 12:45 pm"),
            ("કાલે 5 વાગ્યે મીટિંગ રાખ", "meeting tomorrow at 5 pm"),
            ("બુધવારે બપોરે ત્રણ વાગ્યે કાપડિયા સાથે બેઠક છે", "meeting with Kapadia on Wednesday at 3 pm"),
        ])
    }

    // MARK: - Notes

    func testNotesKeepTheirGujarati() {
        check([
            ("નોંધ કર કાલે માલ આવશે", "note કાલે માલ આવશે"),
            ("નોટ કર કે રાવને નવા ભાવ જોઈએ છે", "note રાવને નવા ભાવ જોઈએ છે"),
            ("કાલે માલ આવશે એ નોંધી લે", "note કાલે માલ આવશે"),
            ("યાદ રાખ કે ગોડાઉનની ચાવી મહેતા પાસે છે", "note ગોડાઉનની ચાવી મહેતા પાસે છે"),
            ("રાવ માટે નોંધ દર મહિને રિવ્યુ જોઈએ છે", "note for Rao: દર મહિને રિવ્યુ જોઈએ છે"),
            ("રાવની નોંધ પેમેન્ટ મહિનાની દસ તારીખે આપે છે", "note for Rao: પેમેન્ટ મહિનાની દસ તારીખે આપે છે"),
            ("ધર્મેશ પટેલ માટે નોટ કર નવા સેમ્પલ જોઈએ છે", "note for Dharmesh Patel: નવા સેમ્પલ જોઈએ છે"),
            ("આઇડિયા દિવાળી પર નવી સ્કીમ", "idea દિવાળી પર નવી સ્કીમ"),
        ])
    }

    // MARK: - Money

    func testMoney() {
        check([
            ("પાંચસો રૂપિયા ચા નાસ્તામાં ખર્ચ્યા", "spent 500 on tea snacks"),
            ("પેટ્રોલના બે હજાર", "spent 2000 on petrol"),
            ("રાવ પાસેથી દસ હજાર આવ્યા", "received 10000 from Rao"),
            ("દોઢ લાખ રૂપિયા રાવને આપ્યા", "paid 150000 to Rao"),
            ("ફાઇવ હન્ડ્રેડ રૂપિયા લંચમાં ખર્ચ્યા", "spent 500 on lunch"),
            ("ટુ થાઉઝન્ડ પેટ્રોલમાં વાપર્યા", "spent 2000 on petrol"),
            ("કાલે અઢી હજાર રિક્ષા ભાડામાં આપ્યા", "spent 2500 on rickshaw fare yesterday"),
            ("દુકાનનું ભાડું વીસ હજાર આપ્યું", "spent 20000 on shop rent"),
            ("સાડા ત્રણ હજાર ધંધાના કુરિયરમાં ખર્ચ્યા", "spent 3500 on courier business"),
            ("રાવનું પેમેન્ટ આવ્યું પચાસ હજાર", "received 50000 from Rao"),
            ("ચારસો પચાસ રૂપિયા ટેક્સી માટે આપ્યા", "spent 450 on taxi"),
            ("મેં આજે બારસો રૂપિયાની દવા લીધી", "spent 1200 on medicine"),
            ("બે લાખ રૂપિયા જમા થયા", "received 200000"),
            ("સવા લાખ મહેતા તરફથી મળ્યા", "received 125000 from Mehta"),
            ("પંચોતેર હજાર રાવને ચૂકવ્યા", "paid 75000 to Rao"),
            ("ફિફ્ટીન હન્ડ્રેડ રૂપિયા ડીઝલમાં નાખ્યા", "spent 1500 on diesel"),
            ("₹800 પાર્કિંગ", "spent 800 on parking"),
            ("લાઇટ બિલના સાડા ચાર હજાર ભર્યા", "spent 4500 on electricity bill"),
        ])
    }

    // MARK: - Recording, people, questions, cancel

    func testMeetingRecording() {
        check([
            ("મીટિંગ શરૂ કર", "start meeting"),
            ("મીટિંગ સ્ટાર્ટ કરો", "start meeting"),
            ("રેકોર્ડિંગ ચાલુ કર", "start meeting"),
            ("મીટિંગનું રેકોર્ડિંગ ચાલુ કર", "start meeting"),
            ("મીટિંગ રેકોર્ડ કર", "start meeting"),
            ("રાવ સાથે મીટિંગ શરૂ કર", "start meeting with Rao"),
            ("મીટિંગ બંધ કર", "stop meeting"),
            ("રેકોર્ડિંગ બંધ કર", "stop meeting"),
            ("મીટિંગ પૂરી થઈ ગઈ", "stop meeting"),
        ])
    }

    func testCallMessageAndWhatsApp() {
        check([
            ("રાવને ફોન કર", "call Rao"),
            ("મહેતાને વોટ્સએપ કર", "whatsapp Mehta"),
            ("ધર્મેશ પટેલને ફોન લગાવ", "call Dharmesh Patel"),
            ("રમેશ ભાઈને મેસેજ કર", "message Rameshbhai"),
            ("રાવને વોટ્સએપ પર મેસેજ કર", "whatsapp Rao"),
            ("ફોન લગાવ મહેતા સાહેબને", "call Mehta"),
        ])
    }

    func testQuestions() {
        check([
            ("રાવ વિશે શું ખબર છે", "what do I know about Rao"),
            ("મહેતા વિશે કહે", "what do I know about Mehta"),
            ("ધર્મેશની માહિતી આપ", "what do I know about Dharmesh"),
            ("રાવનો નંબર શું છે", "what is Rao's number"),
            ("આજે મારે શું છે", "what do I have today"),
            ("કાલે કોઈ મીટિંગ છે", "what do I have tomorrow"),
            ("શુક્રવારે મારે શું છે", "what do I have on Friday"),
            ("આ અઠવાડિયે શું છે", "what do I have this week"),
            ("આજનું શેડ્યૂલ બતાવ", "what do I have today"),
            ("હવે પછી શું છે", "what's next"),
            ("નેક્સ્ટ શું છે", "what's next"),
            ("નેક્સ્ટ મીટિંગ ક્યારે છે", "when is my next meeting"),
            ("આ મહિને કેટલો ખર્ચ થયો", "how much did I spend this month"),
            ("આજે કેટલો ખર્ચ થયો", "how much did I spend today"),
        ])
    }

    func testCancelDeleteAndDone() {
        check([
            ("રદ કર", "cancel that"),
            ("કેન્સલ કર", "cancel that"),
            ("એ કેન્સલ કરી દે", "cancel that"),
            ("રહેવા દે", "cancel that"),
            ("મીટિંગ કેન્સલ કર", "delete the meeting"),
            ("મહેતાની મીટિંગ કેન્સલ કર", "delete Mehta's meeting"),
            ("કાલની મહેતા સાથેની મીટિંગ રદ કર", "delete the meeting with Mehta"),
            ("પેમેન્ટ ચેક કરવાનું પતી ગયું", "mark check payment done"),
        ])
    }

    func testFillersLooseWordsAndSpellingVariants() {
        check([
            ("મને કાલે સવારે દસ વાગે રાવ ને ફોન કરવાનુ યાદ કરાવજો", "remind me to call Rao tomorrow at 10 am"),
            ("જાર્વિસ જરા કાલે 4:30 વાગ્યે બેંકમાં ચેક જમા કરવાનું રિમાઇન્ડર મૂક", "remind me to deposit cheque at the bank tomorrow at 4:30 pm"),
            ("જાર્વિસ ભાઈ જરા રાવને કોલ કર ને", "call Rao"),
            ("કાલે સાંજે છ વાગ્યે મિટીંગનું રીમાઇન્ડર મૂકજે", "remind me about meeting tomorrow at 6 pm"),
            ("કાલે ચાર વાગે મેહતા સાથે મિટીંગ છે", "meeting with Mehta tomorrow at 4 pm"),
            ("પ્લીઝ રાવ ને ફોન કરો", "call Rao"),
            ("૫૦૦ રૂપિયા ચા નાસ્તામાં ખર્ચ્યા", "spent 500 on tea snacks"),
            ("અરે યાર મીટીંગ ચાલુ કરો", "start meeting"),
        ])
    }

    func testSentencesThatAreNotCommands() {
        let sentences = [
            "કેમ છો",
            "આજે બહુ ગરમી છે",
            "પાંચસો મીટર કાપડ આવ્યું",
            "રાવનો ફોન છે",
            "બે મીટિંગ છે",
            "મીટિંગ છે",
            "દસ માણસો આવ્યા",
            "રાવને ક્વોટેશન મોકલ",
            "કાલે દસ વાગ્યે ડોક્ટર",
            "દસ હજાર રૂપિયા",
        ]
        for sentence in sentences {
            XCTAssertNil(english(sentence), sentence)
        }
    }

    func testThePlannerGetsAKindAndACleanTitle() {
        XCTAssertEqual(Gujarati.parse("મને કાલે સવારે દસ વાગ્યે રાવને ફોન કરવાનું યાદ કરાવજે", now: now, calendar: calendar),
                       Gujarati.Command(english: "remind me to call Rao tomorrow at 10 am", kind: .reminder, title: "call Rao"))
        XCTAssertEqual(Gujarati.parse("કાલે ચાર વાગ્યે મહેતા સાથે મીટિંગ છે", now: now, calendar: calendar),
                       Gujarati.Command(english: "meeting with Mehta tomorrow at 4 pm", kind: .meeting, title: "meeting with Mehta"))
        XCTAssertEqual(Gujarati.parse("નોંધ કર કાલે માલ આવશે", now: now, calendar: calendar),
                       Gujarati.Command(english: "note કાલે માલ આવશે", kind: .note, title: "કાલે માલ આવશે"))
        XCTAssertEqual(Gujarati.parse("આજે મારે શું છે", now: now, calendar: calendar),
                       Gujarati.Command(english: "what do I have today", kind: .question, title: ""))
        XCTAssertEqual(Gujarati.parse("રદ કર", now: now, calendar: calendar),
                       Gujarati.Command(english: "cancel that", kind: .cancelLast, title: ""))
        XCTAssertEqual(Gujarati.parse("મહેતાની મીટિંગ કેન્સલ કર", now: now, calendar: calendar),
                       Gujarati.Command(english: "delete Mehta's meeting", kind: .delete, title: "Mehta's meeting"))
        XCTAssertEqual(Gujarati.parse("પેમેન્ટ ચેક કરવાનું પતી ગયું", now: now, calendar: calendar),
                       Gujarati.Command(english: "mark check payment done", kind: .markDone, title: "check payment"))
        XCTAssertEqual(Gujarati.parse("પાંચસો રૂપિયા ચા નાસ્તામાં ખર્ચ્યા", now: now, calendar: calendar),
                       Gujarati.Command(english: "spent 500 on tea snacks", kind: nil, title: ""))
        XCTAssertEqual(Gujarati.parse("રાવ માટે નોંધ દર મહિને રિવ્યુ જોઈએ છે", now: now, calendar: calendar),
                       Gujarati.Command(english: "note for Rao: દર મહિને રિવ્યુ જોઈએ છે", kind: nil, title: "દર મહિને રિવ્યુ જોઈએ છે"))
        XCTAssertEqual(Gujarati.parse("કાલે સવારે દુકાનનું શટર રીપેર કરાવવાનું યાદ કરાવજે", now: now, calendar: calendar),
                       Gujarati.Command(english: "remind me to દુકાનનું શટર રીપેર કરાવવાનું tomorrow in the morning", kind: .reminder, title: "દુકાનનું શટર રીપેર કરાવવાનું"))
    }

    func testAskBackReplies() {
        let replies: [(String, String?)] = [
            ("સાંજે", "pm"),
            ("સવારે", "am"),
            ("રાત્રે", "pm"),
            ("બપોરે", "pm"),
            ("મધરાતે", "am"),
            ("પાંચ વાગ્યે", "at 5 pm"),
            ("દસ વાગ્યે", "at 10 am"),
            ("સાડા ચાર વાગ્યે", "at 4:30 pm"),
            ("સવા પાંચ વાગ્યે", "at 5:15 pm"),
            ("પોણા છ વાગ્યે", "at 5:45 pm"),
            ("દોઢ વાગ્યે", "at 1:30 pm"),
            ("અઢી વાગ્યે", "at 2:30 pm"),
            ("સાંજે સાત વાગ્યે", "at 7 pm"),
            ("સવારે સાડા આઠ વાગ્યે", "at 8:30 am"),
            ("રાત્રે અગિયાર વાગ્યે", "at 11 pm"),
            ("ચાર ને વીસ મિનિટે", "at 4:20 pm"),
            ("ફોર થર્ટી પીએમ", "at 4:30 pm"),
            ("4:30", "at 4:30 pm"),
            ("16:00", "at 4 pm"),
            ("કાલે સાંજે પાંચ વાગ્યે", "tomorrow at 5 pm"),
            ("શુક્રવારે સવારે દસ વાગ્યે", "on Friday at 10 am"),
            ("અડધા કલાકમાં", "in 30 minutes"),
            ("બે કલાક પછી", "in 2 hours"),
            ("કાલે", "tomorrow"),
            ("હા", nil),
            ("ખબર નથી", nil),
        ]
        for (spoken, expected) in replies {
            XCTAssertEqual(Gujarati.toEnglishTime(spoken, now: now, calendar: calendar), expected, spoken)
        }
    }

    // MARK: - Numbers

    func testNumberWordsOnesToHundreds() {
        let numbers: [(String, Double)] = [
            ("એક", 1),
            ("બે", 2),
            ("ત્રણ", 3),
            ("પાંચ", 5),
            ("નવ", 9),
            ("દસ", 10),
            ("અગિયાર", 11),
            ("ઓગણીસ", 19),
            ("પચ્ચીસ", 25),
            ("પચીસ", 25),
            ("પચાસ", 50),
            ("પંચોતેર", 75),
            ("નવ્વાણું", 99),
            ("સો", 100),
            ("બસો", 200),
            ("પાંચસો", 500),
            ("એક સો", 100),
            ("નવસો નવ્વાણું", 999),
            ("500", 500),
            ("૧૨૫", 125),
        ]
        for (spoken, expected) in numbers {
            XCTAssertEqual(number(spoken), expected, spoken)
        }
    }

    func testThousandsLakhsAndCrores() {
        let numbers: [(String, Double)] = [
            ("હજાર", 1000),
            ("એક હજાર", 1000),
            ("બે હજાર પાંચસો", 2500),
            ("પચ્ચીસ સો", 2500),
            ("દસ હજાર", 10000),
            ("પંચોતેર હજાર", 75000),
            ("એક લાખ", 100000),
            ("એક લાખ વીસ હજાર", 120000),
            ("બાર લાખ પચાસ હજાર", 1250000),
            ("એક કરોડ", 10000000),
            ("બે કરોડ દસ લાખ", 21000000),
            ("બે કરોડ પચાસ લાખ પંચોતેર હજાર", 25075000),
            ("2,000", 2000),
            ("૧૦ હજાર", 10000),
            ("5 લાખ", 500000),
        ]
        for (spoken, expected) in numbers {
            XCTAssertEqual(number(spoken), expected, spoken)
        }
    }

    func testHalfAndQuarterForms() {
        let numbers: [(String, Double)] = [
            ("દોઢ લાખ", 150000),
            ("અઢી હજાર", 2500),
            ("સાડા ત્રણ હજાર", 3500),
            ("સવા લાખ", 125000),
            ("પોણા બે લાખ", 175000),
            ("પોણો લાખ", 75000),
            ("દોઢસો", 150),
            ("અઢીસો", 250),
            ("સવાસો", 125),
            ("સાડા ચારસો", 450),
            ("સાડા પાંચ", 5.5),
            ("સવા બે કરોડ", 22500000),
            ("અડધો લાખ", 50000),
        ]
        for (spoken, expected) in numbers {
            XCTAssertEqual(number(spoken), expected, spoken)
        }
    }

    func testEnglishNumbersInGujaratiLetters() {
        let numbers: [(String, Double)] = [
            ("ફાઇવ હન્ડ્રેડ", 500),
            ("ટુ થાઉઝન્ડ", 2000),
            ("ટ્વેન્ટી ફાઇવ થાઉઝન્ડ", 25000),
            ("ફિફ્ટીન હન્ડ્રેડ", 1500),
            ("ટેન", 10),
            ("ફિફ્ટી", 50),
            ("વન લેક", 100000),
            ("ટુ ક્રોર", 20000000),
        ]
        for (spoken, expected) in numbers {
            XCTAssertEqual(number(spoken), expected, spoken)
        }
    }

    func testWordsThatAreNotNumbers() {
        XCTAssertNil(number("રાવ"))
        XCTAssertNil(number("મીટિંગ"))
        XCTAssertNil(number("સાડા"))
        XCTAssertNil(number("કાલે"))
    }

    func testSpokenNumber() {
        let numbers: [(Int, String)] = [
            (0, "શૂન્ય"),
            (7, "સાત"),
            (25, "પચ્ચીસ"),
            (99, "નવ્વાણું"),
            (100, "સો"),
            (101, "એકસો એક"),
            (150, "એકસો પચાસ"),
            (200, "બસો"),
            (550, "પાંચસો પચાસ"),
            (1000, "એક હજાર"),
            (2500, "બે હજાર પાંચસો"),
            (10000, "દસ હજાર"),
            (75000, "પંચોતેર હજાર"),
            (150000, "એક લાખ પચાસ હજાર"),
            (1250000, "બાર લાખ પચાસ હજાર"),
            (10000000, "એક કરોડ"),
            (25075000, "બે કરોડ પચાસ લાખ પંચોતેર હજાર"),
        ]
        for (value, expected) in numbers {
            XCTAssertEqual(Gujarati.spokenNumber(value), expected)
        }
        XCTAssertEqual(Gujarati.spokenNumber(-5), "માઇનસ પાંચ")
    }

    func testEveryNumberWordReadsBackAsItself() {
        for value in 1..<100 {
            XCTAssertEqual(number(Gujarati.spokenNumber(value)), Double(value), "\(value)")
        }
        for value in [100, 250, 999, 1_000, 2_500, 12_345, 100_000, 150_000, 9_99_999, 10_000_000, 25_075_000] {
            XCTAssertEqual(number(Gujarati.spokenNumber(value)), Double(value), "\(value)")
        }
    }

    // MARK: - Names

    func testRomanisedNames() {
        let names: [(String, String)] = [
            ("રાવ", "Rao"),
            ("મહેતા", "Mehta"),
            ("ધર્મેશ", "Dharmesh"),
            ("પટેલ", "Patel"),
            ("શાહ", "Shah"),
            ("દેસાઈ", "Desai"),
            ("જોશી", "Joshi"),
            ("ત્રિવેદી", "Trivedi"),
            ("પંડ્યા", "Pandya"),
            ("ભટ્ટ", "Bhatt"),
            ("મોદી", "Modi"),
            ("ગાંધી", "Gandhi"),
            ("પારેખ", "Parekh"),
            ("ઝવેરી", "Zaveri"),
            ("સંઘવી", "Sanghvi"),
            ("ઠક્કર", "Thakkar"),
            ("ચૌહાણ", "Chauhan"),
            ("સોલંકી", "Solanki"),
            ("પરમાર", "Parmar"),
            ("રાઠોડ", "Rathod"),
            ("વાઘેલા", "Vaghela"),
            ("જાડેજા", "Jadeja"),
            ("અંબાણી", "Ambani"),
            ("અદાણી", "Adani"),
            ("રમેશ", "Ramesh"),
            ("સુરેશ", "Suresh"),
            ("કમલેશ", "Kamlesh"),
            ("જિજ્ઞેશ", "Jignesh"),
            ("નરેન્દ્ર", "Narendra"),
            ("હસમુખ", "Hasmukh"),
            ("જગદીશ", "Jagdish"),
            ("ભરત", "Bharat"),
            ("કિરણ", "Kiran"),
            ("વિજય", "Vijay"),
            ("સંજય", "Sanjay"),
            ("હાર્દિક", "Hardik"),
            ("અગ્રવાલ", "Agarwal"),
            ("કાપડિયા", "Kapadia"),
            ("સાવલિયા", "Savaliya"),
            ("પ્રકાશ", "Prakash"),
            ("ચંદ્રકાંત", "Chandrakant"),
            ("મહેન્દ્ર", "Mahendra"),
            ("જયેશ", "Jayesh"),
            ("ચોક્સી", "Choksi"),
            ("સોની", "Soni"),
            ("લાખાણી", "Lakhani"),
            ("નીતાબેન", "Nitaben"),
            ("પાર્થ", "Parth"),
            ("શુક્લ", "Shukla"),
            ("આદિત્ય", "Aditya"),
            ("ધર્મેશ પટેલ", "Dharmesh Patel"),
            ("રમેશભાઈ", "Rameshbhai"),
        ]
        for (spoken, expected) in names {
            XCTAssertEqual(Gujarati.romanise(spoken), expected, spoken)
        }
    }
}
