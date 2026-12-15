# Jarvis phases 2 to 6: shared contract

Dev asked on 2026-12-15 for all remaining phases to be built at once. His choices: clients are
kept inside Jarvis (no link to portfolio-advisory yet); photos come from the phone camera first,
glasses camera later once Meta registration is proven; meeting recap keeps text only, never audio;
ideas leave the phone through the share button. Everything stays free and on the phone.

The first spec (`2026-12-15-jarvis-assistant-design.md`) still governs the look, the constraints
and the rule that **the model never decides a date, a time or an amount of money**. Amounts,
dates and phone numbers come from hand-written rules or `NSDataDetector`; the model only sorts
words into fields and writes summaries.

## How the pieces fit

Each phase is one self-contained module: a pure-logic file in `JarvisCore` with tests, and one
folder under `app/` with its store and screens. Modules do not import each other. The shared
files (`Conversation`, `RootView`, `AppRuntime`, a `Router`) are wired afterwards by the
integrator, not by the module authors.

Every module provides:

1. **In JarvisCore** (`public`, `Sendable`, `Codable` where stored, Foundation only, tested with
   XCTest on Linux, fixed calendar Asia/Kolkata, now = Tue 15 Dec 2026 10:20, no DateFormatter):
   its data types, a command parser `static func parse(_ text: String) -> Command?` that
   recognises its spoken commands by rule (case-insensitive, returns nil for anything else),
   and the exact sentences Jarvis speaks.
2. **In the app:** `@MainActor final class <Name>Store: ObservableObject` with
   `@Published private(set)` data, persisted with `JSONFile<T>(name:)` from
   `app/Store/JSONFile.swift` (`load()`, `save(_:)`), and a
   `func handle(_ command: <Command>, now: Date) -> String` that applies a spoken command and
   returns the sentence to speak. Screens take the store as `@ObservedObject`.
3. **Screens** built from the existing kit in `app/UI/` (Theme tokens, Backdrop, Glass panels,
   MascotLine): read those files and reuse them; every size, radius, gap and duration comes from
   Theme. Same quality bar as phase 1: premium, calm, not generic. Empty states in plain words.
   Mock-ups, where they exist, are in
   `C:\Users\Dev\AppData\Local\Temp\claude\s\822704933529\scratchpad\jarvis-ui\project\`.

Money is in Indian rupees, shown as `₹1,250` (Indian digit grouping), stored as whole paise
(`Int`). Sentences are short, British English, end with a full stop.

## Modules

| Phase | Core file | Types and commands | App folder, entry view |
|---|---|---|---|
| 2 Clients | `Clients.swift` | `Client {id, name, company?, phone?, email?, createdAt}`, `ClientNote {id, clientID, text, createdAt}`; `ClientCommand`: `.add(name)` ("add client Rao"), `.note(name, text)` ("note for Rao: wants monthly review", "client note Rao ..."), `.brief(name)` ("brief me on Rao", "what do I know about Rao"); `ClientMatch.best(name, in:)` tolerant name matching; `ClientPhrases.brief(client, notes, upcoming titles)` | `app/Clients/`, `ClientsScreen(store:)`; mock-ups `Clients.dc.html`, `ClientBrief.dc.html` |
| 3 Capture | `CardFields.swift` | `CardFields {name?, company?, title?, phones, emails, website?}`; `CardFields.fromLines(_ lines: [String], phones:, emails:, urls:)` rule-based fallback when the model is unavailable; `CaptureCommand`: `.card` ("scan card", "scan this business card"), `.bill` ("scan bill", "scan receipt"), `.photoNote` ("photo note") | `app/Capture/`, `CaptureScreen(mode:onCard:onBill:onPhotoNote:)` presented as a sheet; phone camera or photo library, on-device text recognition; mock-up `CardCapture.dc.html`. Results are handed back through the closures; it does not write to other modules' stores. |
| 4 Money | `Money.swift` | `MoneyEntry {id, paise, isIncome, isBusiness, category, note, date}`, `Budget {category, monthlyPaise}`; `MoneyCommand.parse` -> `.entry(MoneyDraft)` for "spent 450 on lunch", "paid 1200 for petrol business", "received 25000 from Mehta", plus `.setBudget(category, paise)` ("set food budget to 8000") and `.monthTotal` ("how much did I spend this month"); `MoneyRules.amount(in:)` reads digits and number words incl. "thousand", "lakh", "k"; `MoneyRules.category(for:)`; `MoneyMath.month(of:entries:calendar:)` totals by category and business/personal; `MoneyPhrases` incl. the budget warning at 80% and 100% | `app/Money/`, `MoneyScreen(store:)`; mock-up `Money.dc.html`. `MoneyStore.addFromBill(totalPaise:merchant:date:)` for the bill scanner. No Excel export. |
| 5 Recap | `Recap.swift` | `Recap {id, title, startedAt, endedAt, transcript, summary, actions: [String]}`; `RecapCommand`: `.start(title?)` ("start meeting", "start meeting recap for Rao review"), `.stop` ("stop meeting", "end meeting"); `Chunker.chunks(of:maxCharacters:)` splits on sentence ends; `RecapPhrases` | `app/Recap/`, `RecapsScreen(store:)`; `RecapStore.start(title:)`, `stop() async`, `@Published isRecording`, `elapsed`. Long on-device transcription through the same audio session as `Listener`; summary by the on-device model in chunks, then a summary of summaries; if the model is unavailable the recap keeps the transcript and says so. Audio is never written to disk. |
| 6 Ideas | `Ideas.swift` | `Idea {id, text, createdAt, done}`; `IdeaCommand.parse` -> text for "idea: ...", "new idea ...", "idea for Claude ..."; `IdeaExport.markdown(_ ideas:)` a checklist file with dates; `IdeaPhrases` | `app/Ideas/`, `IdeasScreen(store:)` with a share button (`ShareLink`) exporting open ideas as a `.md` file, swipe to mark done or delete |

## Not in this round
Glasses camera capture (waits for Meta registration), any link to portfolio-advisory, Excel
export, WhatsApp, cloud sync.
