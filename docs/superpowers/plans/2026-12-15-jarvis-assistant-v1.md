# Jarvis Assistant v1 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Turn Jarvis into a voice personal assistant on the iPhone: start by voice through the Ray-Ban Meta glasses, speak a reminder, note, meeting or question, hear it confirmed, and be alerted on time.

**Architecture:** All decisions that can be wrong (time completeness, repeat rules, what to save, what to ask back, what to schedule, what to say) live in `JarvisCore` as pure Swift with unit tests that run on Linux. The app layer is thin adapters around Apple and Meta frameworks (microphone, speech, the on-device model, date detection, notifications, speech output, voice start) plus SwiftUI screens. Part A ships a probe build first, because five unproven platform behaviours decide whether the design stands.

**Tech Stack:** Swift 5, SwiftUI, iOS 26 deployment target, XcodeGen, GitHub Actions (`macos-26`), Meta Wearables Device Access Toolkit 1.x, Apple Speech (on-device), Apple Foundation Models, `NSDataDetector`, `UserNotifications`, `AVFoundation`, App Intents. No third-party packages besides Meta's.

**Spec:** `docs/superpowers/specs/2026-12-15-jarvis-assistant-design.md`. Mock-ups: https://claude.ai/artifact/WMUFuNcJN2mf3dk2diw8xF (rows "H. Blue").

## Global Constraints

- Work on branch `assistant-v1`, never directly on `main`.
- Everything is free: no paid services, accounts, models or Apple capabilities (no push notifications, no Siri entitlement, no iCloud).
- Nothing leaves the phone: no network calls with speech, text or items. The only network use is Meta's toolkit talking to the glasses.
- English only.
- The model never decides a date or time. Dates come from `NSDataDetector`; completeness and repeat patterns come from `JarvisCore` rules.
- Nothing is saved with an incomplete or guessed time.
- No Mac: the only compiler for app code is GitHub Actions. `.github/workflows/build.yml` can only be edited by Dev on the GitHub website; `ci/*.sh` and `project.yml` change by normal push.
- The repository is public: Meta App ID and client token come from GitHub secrets at build time and are never committed.
- `JarvisCore` imports only `Foundation`, so `swift test` passes on Linux.
- Default meeting lead time is 10 minutes. Recording stops on silence or at 30 seconds. Missed alerts repeat every 5 minutes, up to 3 times. iOS allows 64 pending notifications.
- UI follows the "Look" section of the spec and the `dev-ui` skill for sizes, spacing and motion. Icons are SF Symbols (this is a native app; the Phosphor rule in `dev-ui` is for web).
- Before using any Meta toolkit or Foundation Models API, read its current documentation; do not write those calls from memory.

## Review Focus

1. **Speech mishears the time** ("4 pm" heard as "4 am" or "for PM"). Expected: every spoken confirmation states weekday, time and am/pm in full, so Dev hears the error. Pinned in Task 7.
2. **A time that is already past** ("remind me yesterday at 5", or "at 9 am" said at 3 pm with the day named as today). Expected: never saved in the past; Jarvis asks back. Pinned in Task 6.
3. **Nothing was said** (voice start fired, then silence or noise). Expected: no model call, nothing saved, "I didn't catch that." Pinned in Task 7 and Task 11.
4. **Notifications refused or the 64 limit reached.** Expected: the item is still saved, the confirmation says the alert is not set, and Status shows it. Pinned in Task 9 and Task 10.
5. **Glasses drop mid-request** (audio route falls back to the iPhone). Expected: the request finishes on the phone's own microphone and speaker; nothing crashes or hangs. Pinned in Task 11.

---

## File structure

```
JarvisCore/Sources/JarvisCore/
  Item.swift          item types
  RepeatRule.swift    repeat patterns: parse and next occurrence
  TimeCheck.swift     is the spoken time complete?
  Planner.swift       heard request + items -> outcome
  Matcher.swift       find the item a voice command refers to
  Query.swift         items that answer a question
  AlertPlan.swift     which notifications to schedule
  Phrases.swift       every sentence Jarvis speaks
app/
  JarvisApp.swift     entry point, wiring
  Store/ItemStore.swift
  Voice/Listener.swift        mic + on-device speech
  Voice/Speaker.swift         speech output, alert sound files
  Voice/DateFinder.swift      NSDataDetector wrapper
  Voice/Understander.swift    on-device model -> Heard
  Voice/Conversation.swift    start -> hear -> understand -> act -> confirm
  Alerts/Notifier.swift       UserNotifications
  Start/StartIntent.swift     Action Button App Intent
  Start/MetaStart.swift       "Hey Meta, start Jarvis"
  UI/Theme.swift, UI/Glass.swift, UI/Mascot.swift, UI/Backdrop.swift
  UI/TodayScreen.swift, ListeningScreen.swift, NotesScreen.swift, StatusScreen.swift
  Probe/ProbeScreen.swift     Part A only, removed in Task 13
  Assets.xcassets/            mascot moods
```

---

# Part A: prove the five risks

### Task 1: Clear out the old app

**Files:**
- Delete: `windows/`, `tests/`, `app/Bridge.swift`, `app/LaptopScreen.swift`, `app/SilentScreen.swift`, `app/SilentStore.swift`, `app/SensorsScreen.swift`, `app/GlassesSession.swift`, `app/VoiceScreen.swift`, `app/MicMonitor.swift`, `JarvisCore/Sources/JarvisCore/{Silent,BridgeProtocol,RateMeter}.swift`, `JarvisCore/Tests/JarvisCoreTests/{Silent,BridgeProtocol,RateMeter}Tests.swift`
- Keep for Task 11: `app/VoiceCapture.swift`
- Modify: `app/JarvisApp.swift`, `app/Info.plist`, `project.yml`, `ci/core-tests.sh`, `JarvisCore/Package.swift`, `.gitignore`
- Create: `app/Assets.xcassets/Mascot{Calm,Happy,Think,Oops,Sleep}.imageset/`, `JarvisCore/Tests/JarvisCoreTests/SmokeTests.swift`

**Interfaces:**
- Produces: an app that launches to a single placeholder screen; image names `MascotCalm`, `MascotHappy`, `MascotThink`, `MascotOops`, `MascotSleep`.

- [ ] **Step 1:** Create branch `assistant-v1`.
- [ ] **Step 2:** Delete the files listed. In `JarvisApp.swift` leave one `WindowGroup` showing `Text("Jarvis")`; keep `Wearables.configure()` and `.onOpenURL`.
- [ ] **Step 3:** `project.yml`: deployment target `iOS: "26.0"`, remove the `MWDATMotion` product, add `app/Assets.xcassets` (already under `app`). `Package.swift`: platforms `.iOS(.v26), .macOS(.v15)`. `ci/core-tests.sh`: remove the `python3 -m unittest` line.
- [ ] **Step 4:** `Info.plist`: remove `NSLocalNetworkUsageDescription` and `NSAppTransportSecurity`; set `NSMicrophoneUsageDescription` to "Jarvis listens through your glasses when you start it."; add `NSSpeechRecognitionUsageDescription` "Jarvis turns what you say into text on this iPhone."; replace `UIBackgroundModes` with `audio`.
- [ ] **Step 5:** Convert `D:\Vivekanand\designs\devi\devi-{idle,happy,think,oops,sleep}.webp` to 512 px PNG with Pillow and place them in the five image sets (`idle` becomes `MascotCalm`). While converting, clear the pale-green fringe: set alpha to 0 for edge pixels whose green channel exceeds both red and blue by more than 12.
- [ ] **Step 6:** Add `SmokeTests.swift` with one passing `XCTest` so the test target is not empty. Run `cd JarvisCore && swift test` if Swift is installed locally; otherwise rely on CI. Expected: 1 test passes.
- [ ] **Step 7:** Commit, push the branch. Dev runs the **build** workflow on the branch from the GitHub Actions page (`workflow_dispatch`). Expected: both jobs green.

### Task 2: Probe screen for the four Apple-side risks

**Files:**
- Create: `app/Probe/ProbeScreen.swift`, `app/Probe/Probes.swift`, `app/Start/StartIntent.swift`
- Modify: `app/JarvisApp.swift`

**Interfaces:**
- Produces: `struct StartIntent: AppIntent` (title "Talk to Jarvis"), reused in Task 12.

Each probe is a row with a Run button, a result line, and a "copy results" button at the bottom that puts all results on the clipboard as text.

- [ ] **Step 1: Model probe.** Reports whether the on-device model is available and, if not, the reason the framework gives. If available, asks it to classify the fixed sentence "remind me to call the bank at 4 pm on Friday" into one of `reminder, meeting, note, question` with guided generation and shows the answer and the time taken.
- [ ] **Step 2: Speech probe.** Opens the microphone the way `VoiceCapture.open()` does, runs on-device speech recognition for 8 seconds, and shows the input name, whether it is Bluetooth, whether on-device recognition was used, and the text.
- [ ] **Step 3: Alert probe.** Synthesises "Client call now" to an audio file in `Library/Sounds`, schedules a local notification 60 seconds ahead with that file as its sound, and shows the instruction "Close Jarvis and wait". A second button does the same with the default sound.
- [ ] **Step 4: Locked-start probe.** `StartIntent.perform()` starts a 5-second recording and writes the time, whether the app was in the foreground, and whether audio arrived to `UserDefaults`; the row shows the last result. Try the plain intent first; if iOS refuses to record from the background, switch to the audio-recording intent form and note which one worked.
- [ ] **Step 5: Renewal marker.** A button writes one file with the current time into Application Support and schedules a notification 8 days ahead; the row shows whether the file exists and how many notifications are pending.
- [ ] **Step 6:** Commit, push, build. Expected: green, `Jarvis.ipa` artifact produced.

### Task 3: "Hey Meta, start Jarvis"

**Files:**
- Create: `app/Start/MetaStart.swift`
- Modify: `project.yml`, `app/Info.plist`, `ci/ios-build.sh`, `app/Probe/ProbeScreen.swift`
- Dev edits on github.com: `.github/workflows/build.yml`

**Interfaces:**
- Produces: `@MainActor final class MetaStart: ObservableObject { var onInvoked: (() -> Void)?; @Published var state: String; func begin(); func register(); func handle(url: URL) }`

- [ ] **Step 1:** Read the current Meta docs: `wearables.developer.meta.com/docs/develop/dat/voice-invocations/`, `.../version-dependencies/`, `.../set-up-release-channels/`, and the toolkit's iOS release notes. Set the package version in `project.yml` to the newest 1.x release and write down the minimum glasses firmware and Meta AI app version.
- [ ] **Step 2:** Walk Dev through Wearables Developer Center: create the project, set **Product listing > app name** to `Jarvis` first, enter the bundle identifier and Apple Team ID exactly as the installed app reports them (the probe screen shows both), create a version, assign it to a release channel, accept the invite.
- [ ] **Step 3:** Dev adds repository secrets `META_APP_ID` and `META_CLIENT_TOKEN`, and on github.com adds to the `ios-build` job's build step:
  ```yaml
        env:
          META_APP_ID: ${{ secrets.META_APP_ID }}
          META_CLIENT_TOKEN: ${{ secrets.META_CLIENT_TOKEN }}
  ```
- [ ] **Step 4:** `ci/ios-build.sh` passes both to `xcodebuild` as build settings; `Info.plist` reads `$(META_APP_ID)` and `$(META_CLIENT_TOKEN)`. When either is empty the build uses `0` (Developer Mode) so branch builds without secrets still work.
- [ ] **Step 5:** Implement `MetaStart` per the docs: register, receive the voice invocation, call `onInvoked`. Add a probe row showing registration state and the time of the last invocation.
- [ ] **Step 6:** Commit, push, build. Expected: green.

### Task 4: Test on the phone and decide

**Files:**
- Create: `docs/probe-results.md`

- [ ] **Step 1:** Dev installs the build with SideStore (one-time SideStore setup first), turns glasses Developer Mode off, re-registers Jarvis, and checks **Launch with "Hey Meta"** is on in the Meta AI app.
- [ ] **Step 2:** Dev runs every probe wearing the glasses, plus: says "Hey Meta, start Jarvis" with the phone unlocked and then locked; assigns the Action Button to "Talk to Jarvis" and presses it unlocked and locked.
- [ ] **Step 3:** Record each result in `docs/probe-results.md` as worked / failed, with the copied probe text.
- [ ] **Step 4: Decision gate.** Stop and tell Dev the outcome before Part B if any of these hold:
  - Model unavailable: the "understand" step needs option B (a packed open model). Tasks 5 to 10 are unaffected; Task 11's `Understander` changes.
  - Neither start method records while locked: Dev decides whether a brief unlock is acceptable.
  - Spoken alert not heard in the glasses: alerts become chime plus banner (spec fallback); drop the sound-file work from Task 10.
- [ ] **Step 5:** The renewal marker is checked after the first SideStore renewal (about a week); it does not block Part B.

---

# Part B: the logic, in JarvisCore

All tests are `XCTest` in `JarvisCore/Tests/JarvisCoreTests/`, one file per source file. Run with `cd JarvisCore && swift test`. Tests build dates with a fixed `Calendar(identifier: .gregorian)` in time zone `Asia/Kolkata` and `now = Tue 15 Dec 2026 10:20`.

### Task 5: Items and repeat rules

**Files:** Create `Item.swift`, `RepeatRule.swift`, `ItemTests.swift`, `RepeatRuleTests.swift`. Delete `SmokeTests.swift`.

**Interfaces (produces):**
```swift
public enum ItemKind: String, Codable, Sendable { case reminder, meeting, note }
public struct Item: Codable, Equatable, Identifiable, Sendable {
  public var id: UUID
  public var kind: ItemKind
  public var title: String
  public var due: Date?            // nil for notes
  public var leadMinutes: Int      // 0 for reminders, 10 by default for meetings
  public var repeatRule: RepeatRule?
  public var doneAt: Date?
  public var createdAt: Date
  public var alertAt: Date? { get } // due minus leadMinutes
}
public enum RepeatRule: Codable, Equatable, Sendable {
  case daily, weekdays, weekly(weekday: Int), monthly(day: Int)   // weekday 1 = Sunday
  public enum Parse: Equatable { case none, rule(RepeatRule), unsupported }
  public static func parse(_ text: String) -> Parse
  public func next(after date: Date, calendar: Calendar) -> Date   // same time of day, next matching day
}
```

- [ ] **Step 1: Failing tests.** Include:
  - `parse("every day at 9 pm") == .rule(.daily)`, `"every weekday" == .rule(.weekdays)`, `"every Monday at 10" == .rule(.weekly(weekday: 2))`, `"every month on the 5th" == .rule(.monthly(day: 5))`, `"daily"` and `"each day"` also `.daily`.
  - `parse("every other Tuesday") == .unsupported`, `"every 3 hours" == .unsupported`, `"call the bank at 4" == .none`.
  - `.weekdays.next(after: Fri 18 Dec 21:00)` is Mon 21 Dec 21:00.
  - `.monthly(day: 31).next(after: 31 Jan)` is 28 Feb 2027 (clamps to the month's last day).
  - `.daily.next` across a daylight-saving change in `America/New_York` keeps the same wall-clock time.
  - `Item` round-trips through `JSONEncoder`/`JSONDecoder`; a meeting due 11:00 with `leadMinutes` 10 has `alertAt` 10:50.
- [ ] **Step 2:** Run, expect failures. **Step 3:** Implement. **Step 4:** Run, expect pass. **Step 5:** Commit.

### Task 6: Is the spoken time complete?

**Files:** Create `TimeCheck.swift`, `TimeCheckTests.swift`.

**Interfaces (produces):**
```swift
public enum TimeGap: Equatable, Sendable {
  case none
  case missingAmPm(hour: Int, minute: Int)
  case missingTime          // a day was named but no time, or nothing at all
  case inThePast            // a named day and time that has already gone
}
public enum TimeCheck {
  public static func gap(in text: String, detected: Date?, now: Date, calendar: Calendar) -> TimeGap
  /// For "at 9" said after 9 with no day named: the same time tomorrow.
  public static func resolved(_ detected: Date, text: String, now: Date, calendar: Calendar) -> Date
}
```

Rules: an hour of 1 to 12 with no "am", "pm", "a.m.", "p.m.", "morning", "afternoon", "evening", "tonight", "noon" or "midnight" nearby is `missingAmPm`. Hours 13 to 23 and "in 20 minutes" / "in 2 hours" are complete. A part of day with no hour ("tomorrow morning") is `missingTime`. `detected == nil` is `missingTime`.

- [ ] **Step 1: Failing tests.** Include:
  - `"remind me at 4"` gives `.missingAmPm(hour: 4, minute: 0)`; `"at 4:30"` gives `(4, 30)`.
  - `"at 4 pm"`, `"at 4 in the afternoon"`, `"at 16:00"`, `"in 20 minutes"`, `"at noon"`, `"tonight at 9"` give `.none`.
  - `"on Friday"` and `"tomorrow morning"` give `.missingTime`; `detected: nil` gives `.missingTime`.
  - **Review Focus 2:** `"yesterday at 5 pm"` gives `.inThePast`; `"today at 9 am"` at 10:20 gives `.inThePast`.
  - `"at 9 am"` with no day named, detected as today 09:00, gives `.none`, and `resolved` returns tomorrow 09:00.
  - `"remind me to buy 4 apples at 6 pm"` gives `.none` (a bare number that is not a time is ignored).
- [ ] **Step 2 to 5:** Run fail, implement, run pass, commit.

### Task 7: Planner and the words Jarvis speaks

**Files:** Create `Planner.swift`, `Matcher.swift`, `Phrases.swift` and their test files.

**Interfaces (produces):**
```swift
public enum HeardKind: String, Codable, Sendable {
  case reminder, meeting, note, question, change, delete, markDone, cancelLast, unknown
}
public struct Heard: Equatable, Sendable {
  public var text: String          // the transcript
  public var kind: HeardKind       // from the model
  public var title: String         // from the model
  public var leadMinutes: Int?     // from the model, meetings only
  public var detected: Date?       // from NSDataDetector
}
public enum Outcome: Equatable, Sendable {
  case save(Item)
  case update(Item)
  case remove(Item)
  case askBack(question: String)        // listen once more
  case choose([Item])                   // more than one item matched
  case answer(items: [Item])            // a question; Task 8 fills this
  case refuse(sentence: String)         // nothing changed
}
public enum Planner {
  public static func plan(_ heard: Heard, items: [Item], lastSavedID: UUID?,
                          isFollowUp: Bool, now: Date, calendar: Calendar) -> Outcome
  /// The transcript to re-plan after an ask-back.
  public static func merged(original: String, answer: String) -> String
}
public enum Matcher { public static func match(_ title: String, in items: [Item]) -> [Item] }
public enum Phrases {
  public static func confirmation(for outcome: Outcome, now: Date, calendar: Calendar) -> String
  public static let notCaught = "I didn't catch that."
  public static func alert(for item: Item) -> String        // "Client call now" / "Rao family review in 10 minutes"
}
```

Behaviour: an empty or whitespace transcript, or `unknown`, is `.refuse(Phrases.notCaught)`. Reminders and meetings run `TimeCheck`; a gap is `.askBack` the first time and `.refuse` when `isFollowUp`. `RepeatRule.parse` `.unsupported` is `.refuse`. `cancelLast` removes `lastSavedID`. `change`, `delete` and `markDone` use `Matcher`: no match refuses, one match acts, several is `.choose`. `Matcher` compares lower-cased words, ignoring "the", "a", "my", "to", "reminder" and "meeting".

Exact sentences:
- Saved reminder: `"Reminder set, Friday 4 pm, client call."` Today and tomorrow are spoken as "today" and "tomorrow". Minutes are spoken when not zero ("4:30 pm").
- Saved meeting: `"Meeting set, Friday 4 pm, client call. I will alert you 10 minutes before."`
- Saved repeating: `"Reminder set, every Monday 10 am, team sync."`
- Saved note: `"Noted."`
- Ask back: `"4 am or 4 pm?"`, `"What time on Friday?"`, `"When should I remind you?"`, `"That time has passed. When should it be?"`
- Still unclear: `"I still don't have a time, so I saved nothing."`
- Unsupported repeat: `"I can repeat every day, every weekday, every week or every month."`
- Update: `"Moved client call to Friday 5 pm."` Remove: `"Deleted client call."` Done: `"Marked client call done."`
- No match: `"I couldn't find that."` Choose: `"I found 2: client call Friday 4 pm, and client lunch Monday 1 pm. Which one?"`

- [ ] **Step 1: Failing tests.** Include:
  - "remind me to call the client at 4 pm on Friday" plans `.save` of a reminder due Fri 18 Dec 16:00 titled "call the client".
  - "at 4" plans `.askBack("4 am or 4 pm?")`; re-planning `merged(original, "4 pm")` with `isFollowUp: true` plans `.save` due 16:00; answering "later" plans `.refuse("I still don't have a time, so I saved nothing.")`.
  - A meeting with no stated lead has `leadMinutes == 10`; "alert me 30 minutes before" gives 30.
  - **Review Focus 1:** for hours 4, 12 and 0, `confirmation` contains "4 am", "12 pm", "12 am" respectively, and always the weekday or "today"/"tomorrow".
  - **Review Focus 3:** `text: ""` and `text: "   "` plan `.refuse(Phrases.notCaught)` whatever `kind` says.
  - "cancel that" with `lastSavedID` set removes that item; with `nil` refuses "I couldn't find that."
  - "move the client call to 5 pm" with one match updates it to 17:00 the same day; with two matches plans `.choose` of both.
  - With items "Call the client" and "Client lunch", `Matcher.match("client call", ...)` returns only "Call the client" (the item sharing the most words wins; ties return all tied items).
- [ ] **Step 2 to 5:** Run fail, implement, run pass, commit.

### Task 8: Questions

**Files:** Create `Query.swift`, `QueryTests.swift`. Modify `Planner.swift`, `Phrases.swift`.

**Interfaces (produces):**
```swift
public enum Query {
  /// Items that answer a question, newest or soonest first, at most 8.
  public static func items(for text: String, detected: Date?, in items: [Item],
                           now: Date, calendar: Calendar) -> [Item]
}
extension Phrases {
  /// Used when the model is unavailable, and as the facts given to the model.
  public static func answer(_ items: [Item], now: Date, calendar: Calendar) -> String
  public static func morningBrief(_ items: [Item], now: Date, calendar: Calendar) -> String
}
```

Rules: a detected day ("tomorrow", "Friday") returns reminders and meetings due that day. "What's next" returns the next undone timed item. "This week" returns the next 7 days. Otherwise search titles of all items, notes included, by shared words. Done items count for 7 days after `doneAt`, then are excluded. No match gives `"Nothing found."`; an empty day gives `"Nothing on Friday."`

- [ ] **Step 1: Failing tests.** Include: "what do I have tomorrow" returns only items due Wed 16 Dec, in time order; "what's next" at 10:20 returns the 11:00 meeting; "what did the client say about delivery" returns the note "Client wants delivery by Friday"; an item done 8 days ago is excluded and one done 6 days ago is included; `Phrases.answer([])` is "Nothing found."; `morningBrief` for a day with 3 meetings and 2 overdue items starts "Three meetings today." and mentions "2 overdue".
- [ ] **Step 2 to 5:** Run fail, implement, run pass, commit.

### Task 9: Which alerts to schedule

**Files:** Create `AlertPlan.swift`, `AlertPlanTests.swift`.

**Interfaces (produces):**
```swift
public struct PlannedAlert: Equatable, Sendable {
  public var id: String        // "<item uuid>-<attempt>"
  public var itemID: UUID
  public var fireAt: Date
  public var text: String      // Phrases.alert(for:)
  public var attempt: Int      // 0 is the alert itself, 1...3 are repeats
}
public enum AlertPlan {
  public static let repeatMinutes = 5
  public static let repeats = 3
  public static func pending(for items: [Item], now: Date, calendar: Calendar,
                             limit: Int = 64) -> (alerts: [PlannedAlert], dropped: Int)
}
```

Rules: each undone timed item gets 4 alerts at `alertAt`, +5, +10, +15 minutes; alerts in the past are skipped. A repeating item is planned for its next occurrence only. Sort by `fireAt` and keep the first `limit`, never splitting attempt 0 from an item while keeping its repeats; `dropped` counts items that got no attempt 0.

- [ ] **Step 1: Failing tests.** Include: one meeting due 11:00 with lead 10 gives alerts at 10:50, 10:55, 11:00, 11:05; a done item gives none; a daily 21:00 reminder at 10:20 gives tonight's four; **Review Focus 4:** 20 items give 64 alerts with `dropped == 4`, and every kept item has its attempt 0; an item whose `alertAt` was 2 minutes ago still gets its remaining repeats.
- [ ] **Step 2 to 5:** Run fail, implement, run pass, commit.

---

# Part C: the app

App code cannot be unit-tested here, so each task ends with a green CI build, and behaviour is checked in Task 14 on the phone. Keep every adapter thin: any branching belongs in `JarvisCore`.

### Task 10: Storage and notifications

**Files:** Create `app/Store/ItemStore.swift`, `app/Alerts/Notifier.swift`.

**Interfaces (produces):**
```swift
@MainActor final class ItemStore: ObservableObject {
  @Published private(set) var items: [Item]
  private(set) var lastSavedID: UUID?
  func apply(_ outcome: Outcome)      // save, update, remove; others are ignored
  func markDone(_ id: UUID)
  func snooze(_ id: UUID, minutes: Int)
}
@MainActor final class Notifier: NSObject, ObservableObject {
  @Published private(set) var allowed: Bool
  @Published private(set) var dropped: Int
  func requestPermission() async
  func sync(with items: [Item]) async   // replace all pending with AlertPlan.pending
}
```

- [ ] **Step 1:** `ItemStore` keeps one JSON file in Application Support, written atomically after every change, loaded at start. A file that fails to decode is renamed `items.corrupt-<timestamp>.json` and the store starts empty; it is never overwritten.
- [ ] **Step 2:** Marking a repeating item done moves its `due` to `RepeatRule.next` and clears `doneAt`; a one-off item gets `doneAt = now`.
- [ ] **Step 3:** `Notifier.sync` removes all pending requests and adds `AlertPlan.pending`. The sound is the spoken file from `Speaker.alertFile(for:)` when Task 4 proved it works, the default sound otherwise. The category has actions **Done** and **Snooze 10 min**; both update the store and re-sync. The app re-syncs on launch, on every store change, and when it comes to the foreground.
- [ ] **Step 4: Review Focus 4.** When `allowed` is false or `dropped > 0`, `Conversation` (Task 11) appends "Alerts are off, so I can't remind you." or "I can only hold 16 alerts at once, so this one is saved without an alert." to the confirmation.
- [ ] **Step 5:** Commit, push, build. Expected: green.

### Task 11: Hear, understand, speak

**Files:** Create `app/Voice/{Listener,Speaker,DateFinder,Understander,Conversation}.swift`. Delete `app/VoiceCapture.swift` once `Listener` replaces it.

**Interfaces (produces):**
```swift
@MainActor final class Listener: ObservableObject {
  @Published private(set) var partial: String      // words so far, for the Listening screen
  @Published private(set) var inputName: String
  @Published private(set) var isBluetooth: Bool
  func listen(maxSeconds: Double = 30, silenceSeconds: Double = 1.5) async throws -> String
  func stop()
}
@MainActor final class Speaker {
  func say(_ text: String) async            // returns when finished speaking
  func alertFile(for alert: PlannedAlert) -> String?   // file name in Library/Sounds
}
enum DateFinder { static func date(in text: String, now: Date) -> Date? }
protocol Understanding { func understand(_ text: String) async -> (kind: HeardKind, title: String, leadMinutes: Int?) }
struct Understander: Understanding { static var isAvailable: Bool { get } }
@MainActor final class Conversation: ObservableObject {
  enum Phase { case idle, listening, thinking, speaking }
  @Published private(set) var phase: Phase
  @Published private(set) var lastOutcome: Outcome?
  @Published private(set) var mood: MascotMood
  func start()        // called by every start method
  func cancel()
}
enum MascotMood { case calm, think, happy, oops, sleep }
```

- [ ] **Step 1:** `Listener` reuses the session setup from `VoiceCapture.open()` (`.playAndRecord`, `.allowBluetoothHFP`, prefer the Bluetooth input) and feeds buffers to on-device speech recognition with `requiresOnDeviceRecognition = true`. It returns the final text after `silenceSeconds` without new words or at `maxSeconds`.
- [ ] **Step 2: Review Focus 5.** On an audio route change or engine stop mid-listen, `Listener` reopens once on whatever input is now available and continues; a second failure throws, and `Conversation` says "I lost the microphone." and returns to idle. `listen` can never wait longer than `maxSeconds + 2`.
- [ ] **Step 3:** `Understander` asks the on-device model for a guided-generation structure with exactly `kind`, `title`, `leadMinutes`. The instructions tell it never to output dates or times and to strip them from `title`. If the model is unavailable or errors, it returns `.unknown`. If Task 4 chose option B, this file is where the packed model goes; nothing else changes.
- [ ] **Step 4:** `Conversation.start()`: chime, `listen`, **skip the model when the text is empty (Review Focus 3)**, `Understander`, `DateFinder`, `Planner.plan`. On `.askBack` or `.choose`: speak it, listen once more, re-plan with `Planner.merged` and `isFollowUp: true`. On `.answer`: word the answer with the model from `Phrases.answer` facts only, falling back to `Phrases.answer`. Then `store.apply`, speak `Phrases.confirmation`, release the microphone. Mood: calm while listening, think while planning, happy on save/update/remove/answer, oops on refuse.
- [ ] **Step 5:** Commit, push, build. Expected: green.

### Task 12: Three ways to start

**Files:** Modify `app/Start/StartIntent.swift`, `app/Start/MetaStart.swift`, `app/JarvisApp.swift`.

- [ ] **Step 1:** `StartIntent.perform()` calls `Conversation.start()` using whichever intent form worked in Task 4. Register an `AppShortcutsProvider` with the phrase "Talk to Jarvis" so the Action Button and the Shortcuts app can find it.
- [ ] **Step 2:** `MetaStart.onInvoked` calls `Conversation.start()`.
- [ ] **Step 3:** A start request while a conversation is running is ignored, so a double trigger cannot open two sessions.
- [ ] **Step 4:** Commit, push, build. Expected: green.

### Task 13: The screens

**Files:** Create everything under `app/UI/`. Delete `app/Probe/`. Modify `app/JarvisApp.swift`.

Build to the mock-ups (rows "H. Blue": Today, Listening, Notes, Status) and the spec's "Look" section. Clients and Money tabs are not built.

- [ ] **Step 1: `Theme.swift`.** One set of tokens: colours (charcoal `#15171B`, ribbon blue `#0A14FF`, cyan `#29D3E6`, accent `#C4CEFF`, text white, soft `#D5DBFA`, muted `#AEB8E8`, warning `#FFD08A`, good `#8FE3B5`, dark-on-accent `#030B1F`), card radius 24 with inner radius 12, spacing from the `dev-ui` list, the two `dev-ui` motion curves and three durations. Typeface: the system rounded design, weights 400/500/600.
- [ ] **Step 2: `Backdrop.swift`, `Glass.swift`.** Backdrop draws the charcoal ground, the S-shaped blue ribbon (three blurred ellipses at 0.78, 0.65 and 0.74 opacity plus the cyan glow at 0.38) and two tilted rings; a `mirrored` flag flips it. `Glass` is the panel recipe: translucent material, bright top edge, soft shadow. With Reduce Transparency on, panels become solid; with Reduce Motion on, nothing drifts.
- [ ] **Step 3: `Mascot.swift`.** `MascotView(mood:size:)` shows the mood image in a blue sphere and cross-fades between moods over the quick duration. `MascotLine(mood:text:)` is the glass strip with the small mascot and one sentence.
- [ ] **Step 4: `TodayScreen`.** Mascot beside the date; headline from the next item ("Rao family review in 40 minutes."); the day track from 08:00 to 22:00 with a dot per item and the now marker; the next three items; the "Needs you" card listing overdue items. Rows swipe to mark done or delete, and tap to edit title, date and time with native pickers. A morning-brief button speaks `Phrases.morningBrief`.
- [ ] **Step 5: `ListeningScreen`.** Presented over any tab whenever `Conversation.phase != .idle`: large mascot with glow and ring, the phase label, `Listener.partial`, then the outcome card with **Cancel that** (applies `cancelLast`) and **Looks right** (dismisses). It dismisses itself 4 seconds after speaking ends.
- [ ] **Step 6: `NotesScreen`, `StatusScreen`.** Notes: newest first, as glass cards, with swipe to delete. Status: rows for glasses (input name, Bluetooth yes/no), voice start (`MetaStart.state`), Action Button (instruction text), speech and model (`Understander.isAvailable`), alerts (`Notifier.allowed`, `dropped`), and the two settings: speak-back on/off and default meeting lead (5, 10, 15, 30). The mascot shows sleep when the input is not Bluetooth.
- [ ] **Step 7:** Bottom bar with Today, Notes, Status and the talk button, which calls `Conversation.start()`.
- [ ] **Step 8:** Commit, push, build. Expected: green.

### Task 14: Documents and the full phone check

**Files:** Rewrite `README.md` and `docs/JARVIS.md`. Create `docs/phone-checklist.md`.

- [ ] **Step 1:** README covers: what Jarvis does, SideStore install, Meta Developer Center setup and the two secrets, glasses setup with Developer Mode off, how to start it three ways, and the layout. Remove every laptop and silent-mode section.
- [ ] **Step 2:** `docs/phone-checklist.md` lists what Dev checks wearing the glasses, each with the expected spoken reply:
  - "Hey Meta, start Jarvis", then "remind me to call the bank at 4 pm tomorrow".
  - "remind me at 4" and answer "4 pm".
  - "meeting with the Rao family Friday 11 am"; confirm the alert at 10:50.
  - "every weekday at 9 pm review trades".
  - "note, client wants delivery by Friday", then "what did the client say about delivery".
  - "what do I have tomorrow", "move the bank call to 5 pm", "cancel that".
  - Start it and say nothing.
  - Set a reminder 2 minutes ahead, close Jarvis, lock the phone; ignore it and count the repeats; then press **Done** on one.
  - Switch the glasses off mid-sentence.
  - Turn notifications off for Jarvis and set a reminder.
- [ ] **Step 3:** Dev runs the checklist. Every failure becomes a fix on the branch with a new build before the branch is merged to `main`.
- [ ] **Step 4:** Commit.
