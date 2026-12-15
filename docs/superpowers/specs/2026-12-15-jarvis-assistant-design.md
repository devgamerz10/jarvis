# Jarvis personal assistant: design

Date: 2026-12-15. Replaces the direction in `docs/JARVIS.md` and the Phase 0 design.

## Intent

Dev has many meetings and a lot of work to track. The original Jarvis (voice typing
into a Windows laptop plus a silent "murmur" mode) is too heavy to use. Jarvis
becomes a personal assistant instead: Dev says "Hey Meta, start Jarvis", speaks
into the Ray-Ban Meta glasses, and Jarvis writes down the reminder, note or
meeting and alerts Dev at the right time. Everything in version 1 runs on the
iPhone, with no cloud service.

## Decided by Dev

- Phone: iPhone 15 Pro on iOS 27.3. Glasses: Ray-Ban Meta Gen 2.
- Start method: "Hey Meta, start Jarvis" (Meta toolkit 1.0 voice invocation),
  with the Action Button also built as the fallback.
- Language: English only.
- Understanding: Apple's built-in on-device model (option A below).
- First version handles: timed reminders, repeating reminders, quick notes, a
  meetings list, and spoken answers to questions such as "what do I have tomorrow?".
- After Dev speaks, Jarvis speaks the result back in the glasses
  ("Reminder set, Friday 4 pm, client call").
- When a reminder is due, the glasses speak the reminder text.
- Meetings alert 10 minutes before by default; Dev can say a different lead time
  for a single meeting.
- Incomplete time ("at 4" with no am/pm, "on Friday" with no time): Jarvis asks
  back in the glasses ("4 am or 4 pm?") and listens once more. Nothing is saved
  until the time is complete.
- Full voice control: any item can be changed, deleted, or marked done by voice
  ("cancel that", "move the client call to 5 pm", "delete the medicine reminder").
- Questions cover the schedule and the notes ("what did the client say about
  delivery?").
- A due alert that is not acted on repeats every 5 minutes, up to 3 times, until
  Dev marks it done or snoozes it from the notification.
- WhatsApp sending is left out. Dev keeps using "Hey Meta" for that.
- The Windows helper, voice typing, and silent mode are all removed.
- The 7-day expiry of the free Apple ID install is handled with SideStore.
- Everything must be free: no paid services, accounts or models.
- Build order, each its own version with its own short design:
  1. Assistant core (this document), including a spoken morning brief.
  2. Client notes and client brief with the portfolio-advisory app.
  3. Business card capture (photo, details read and saved as a contact) and
     photo notes.
  4. Money: expenses by voice or bill photo, income, a business and personal
     split, monthly totals by category, and a budget per category with a
     spoken warning near the limit. No Excel export.
  5. Meeting recap.
  6. Idea inbox for Claude Code.

## Goals

1. From starting Jarvis (by voice or the Action Button) to hearing the
   confirmation takes a few seconds and needs no look at the phone.
2. A reminder fires at the spoken time even if Jarvis is closed or the phone was
   restarted.
3. The date and time Jarvis saves are the ones Dev said. A wrong time is worse
   than a refusal: if Jarvis is unsure, it says so and saves nothing.
4. The dashboard shows today, upcoming items, and notes at a glance.

## Non-goals

- No always-listening "Hey Jarvis" wake word of Jarvis's own; iOS does not
  allow it. Hands-free start goes through "Hey Meta, start Jarvis".
- No Gujarati or Hindi.
- No sync with Apple Calendar, Apple Reminders, Google Calendar or any cloud.
- No WhatsApp, email, or other messaging.
- No laptop features.
- No use of the glasses' camera or motion sensors in version 1. The camera
  arrives with version 3.

## Anti-goals

- Saving an item with a guessed date or time.
- Sending Dev's speech or notes to any server.
- A reminder that silently never fires.

## Constraints

- No Mac. The app is built by GitHub Actions on `macos-26` into an unsigned
  `Jarvis.ipa` and side-loaded from Windows. Workflow file edits go through the
  GitHub website; `ci/*.sh` and `project.yml` can be changed by a normal push.
- Free Apple ID: no paid-only capabilities (no push notifications, no Siri
  entitlement, no iCloud). Local notifications and App Intents need none.
- Apple's on-device model needs Apple Intelligence switched on in Settings.

## Approaches considered

- **A. Apple's built-in on-device model (picked).** Nothing to download, small
  app, low battery use, offline. Needs iOS 26 or newer; Dev has 27.3. Not yet
  proven in a side-loaded app.
- **B. An open model of 1 to 2 GB packed into the app.** Works on older iOS, but
  the app becomes very large and every re-install is slow. Kept as the fallback
  if A does not work when side-loaded. The design below does not change if B
  replaces A: only the "understand" part is swapped.
- **C. Fixed keyword rules, no model.** Small and predictable, but Dev would have
  to phrase things a set way, and question answering would be basic. Dropped.

Dev picked A.

## How it works

One spoken request goes through five steps:

1. **Start.** Dev says "Hey Meta, start Jarvis" and the glasses open Jarvis
   through Meta's toolkit. The Action Button runs a Jarvis App Intent that
   does the same. Either way, Jarvis opens the
   glasses microphone (Bluetooth hands-free, as `VoiceCapture.swift` does today)
   and plays a short "listening" sound.
2. **Hear.** Apple's on-device speech recognition turns the audio into English
   text. Recording ends after a short silence, or at 30 seconds.
3. **Understand.** Two things run on the text:
   - Apple's date detector reads the date and time, and hand-written rules
     read the repeat pattern. The model never decides the date or time.
   - The on-device model returns a fixed structure: the kind (reminder, note,
     meeting, question, change, delete, mark done, or not understood), a short
     title, and for meetings an optional lead time.
4. **Act.**
   - Reminder or meeting: saved, and a local notification is scheduled.
   - Note: saved with the current date and time.
   - Question: Jarvis looks up the matching saved items and the model words a
     short answer from those items only.
   - Change, delete or mark done: Jarvis finds the item, applies it, and names
     the item in the confirmation.
   - A reminder or meeting with an incomplete time: Jarvis asks back once and
     listens again. Nothing is saved until the time is complete.
5. **Confirm.** Jarvis speaks the result in the glasses and lets go of the
   microphone.

**Alerts.** When a reminder or meeting is saved, Jarvis generates the spoken
alert as a short audio file and uses it as that notification's sound, so the
text is spoken even when Jarvis is closed. If generating the file fails, the
notification uses a standard chime. The phone banner always shows the text.

**Repeating reminders.** Supported patterns: every day, every weekday, every
week on a named day, every month on a date. Anything else is refused with a
spoken explanation.

**Screens.** Mock-ups of every screen are on the canvas at
https://claude.ai/artifact/WMUFuNcJN2mf3dk2diw8xF (rows four and five, "H. Blue").

- Version 1 builds: Today (next item as the headline, the day as a track, the
  list, and a "Needs you" card for overdue items), Listening (what Dev is
  saying, then what Jarvis understood, with "Cancel that" and "Looks right"),
  Notes, and Status (glasses, voice start, Action Button, speech, alerts, app
  renewal, with the two settings).
- Clients, Client brief, Business card and Money are designed but arrive with
  versions 2, 3 and 4. Their tabs are hidden until then.
- Each item can be edited, marked done, or deleted by hand as well as by voice.
  The talk button in the bottom bar does the same as the voice start.

## Look (decided by Dev on the canvas)

- Charcoal ground with a soft S-shaped ribbon of electric blue light and a
  small cyan glow; the ribbon's direction alternates between screens.
- Clear glass panels: see-through, bright top edge, soft shadow beneath.
- Tilted 3D rings as the only decorative shapes, one large and one small per
  screen. No 3D balls.
- The mascot is the 3D-style character Gemini made from Dev's photo, in five
  moods (calm, thinking, happy, oops, asleep). The source images are in
  `D:\Vivekanand\designs\devi\` and must be copied into this project. He is
  large on the Listening screen inside a glowing sphere with a ring around
  him, and small on every other screen beside one line of what Jarvis has to
  report. Mood follows state: calm when listening, thinking while working it
  out, happy when saved, oops when not understood or something is overdue,
  asleep when the glasses are not connected.
- One typeface (Sora on the canvas), pale lavender-blue as the single accent,
  amber for overdue or near a limit, green for working or new.
- The canvas is a still picture. The glow, rings and mascot move in the app.

## What changes in the project

- **Removed:** `windows/`, `tests/test_helper.py`, `app/Bridge.swift`,
  `app/LaptopScreen.swift`, `app/SilentScreen.swift`, `app/SilentStore.swift`,
  `app/SensorsScreen.swift`, `app/GlassesSession.swift`, `app/VoiceScreen.swift`,
  and in JarvisCore `Silent.swift`, `BridgeProtocol.swift`, `RateMeter.swift`
  with their tests.
- **Meta Wearables toolkit stays** and is updated to the current 1.x release
  for voice invocation. The motion-sensor product is dropped. Voice invocation
  needs Jarvis registered in Meta's Wearables Developer Center (free) with a
  real App ID and client token, a version assigned to a release channel, and
  glasses Developer Mode off. The app name "Jarvis" is the voice keyword. The
  repository is public, so the App ID and token must be supplied at build time
  from GitHub secrets, never committed. The local-network settings leave
  `Info.plist`.
- **Kept and reshaped:** the microphone handling from `VoiceCapture.swift` and
  `MicMonitor.swift`, feeding speech recognition instead of the laptop.
- **JarvisCore keeps its role:** pure logic with unit tests that run on Linux CI.
  It holds the item types, repeat rules, next-fire-time calculation, the lookup
  behind questions, and the wording of spoken confirmations.
- **Deployment target** rises from iOS 17.2 to iOS 26.
- `README.md` and `docs/JARVIS.md` are rewritten for the new direction.

## Risks to prove first, on the real phone

These decide whether the design stands, so the first build tests only these
five:

0. **"Hey Meta, start Jarvis" on this setup.** Meta marks it experimental;
   one developer reported the "Launch with Hey Meta" switch missing. Meta ties
   the app to its Apple bundle and team identifiers, which a free Apple ID and
   SideStore change. If it cannot be made to work, the Action Button is the
   start method.
1. **Action Button while locked.** iOS may demand Face ID before Jarvis can
   record. If it does, the fallback is a brief unlock; Dev decides then whether
   that is acceptable.
2. **Apple's model in a side-loaded app.** If it is unavailable, switch to B.
3. **Spoken alert as a notification sound,** heard through the glasses with
   Jarvis closed.
4. **SideStore renewal** keeps saved items and scheduled alerts.

## Calls made by the builder of this design (not Dev's decisions)

- Items are stored on the phone only, in the app's own storage.
- Recording stops on silence or at 30 seconds.
- The ask-back happens once. If the time is still incomplete after the second
  answer, nothing is saved and Jarvis says so.
- A voice change or delete names the item it matched and speaks it back. If
  more than one item matches, Jarvis reads the matches and asks which one.
- Repeat patterns are read by hand-written rules in JarvisCore, not by the
  model, because Apple's date detector does not read them.
- A time that has already passed today means the next day only when Dev did not
  name a day; otherwise Jarvis asks back.
- A meeting is a reminder with a lead time: it alerts once, at the lead time,
  has no end time, and can repeat with the same patterns as a reminder.
- Questions cover current items and the 7-day done list, not older history.
- If the spoken alert cannot be heard through the glasses with Jarvis closed,
  the alert is a chime plus the phone banner. If SideStore renewal loses data,
  an export and restore feature is added then, not before.
- Done and past items stay visible for 7 days, then move to a history list.
- iOS allows 64 pending notifications per app. Jarvis schedules the nearest
  ones and tops up whenever it runs.

## Left to the builder

File layout, storage technology, exact sounds and voice, how the look above is
rebuilt in the app (following the `dev-ui` house rules for sizes, spacing and
motion), and the order of the build after the risk tests.
