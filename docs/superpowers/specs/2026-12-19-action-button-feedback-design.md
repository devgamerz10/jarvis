# Action Button feedback and the Gujarati check (step 1)

Approved by Dev on 2026-12-19, from the mock-up "Jarvis listening: iPhone 15 Pro mock-up" (blue theme).

**Why.** Dev uses the Action Button when the glasses are not around or are flat. Today nothing shows
or buzzes, so there is no way to tell whether Jarvis is listening.

## What is built
1. **Ding and buzz** the moment the microphone is open, when started by the Action Button. It replaces
   "Yes?" there. The glasses button and the in-app button keep "Yes?".
2. **A Live Activity** from press to result: ready, listening (mascot, bars, words), thinking, then
   saved / answer / problem. After a saved reminder the small island shows the mascot and the time for
   about four seconds, then goes away.
3. **A Gujarati section on the test screen**: Apple recogniser, offline or not, voice, on-device model,
   and an 8-second listening test. Nothing is sent to a server; if it cannot run offline it stops.

## What iOS decides (from Apple's ActivityKit documentation)
- Locked phone: the activity is a card on the Lock Screen, not the open island in the mock-up.
- Unlocked: the island is small. It opens by itself only briefly, on an update sent with an alert, so
  Jarvis sends an alert when listening starts and when there is a result.
- Looping animations are ignored. The bars therefore move by updates, set from the real microphone level.
- An activity can start from the background only inside a `LiveActivityIntent`, and recording from an
  `AudioRecordingIntent` stops unless one is running. `StartIntent` adopts both. Conversations started by
  the glasses button do not get an activity.
- Images larger than the presentation can stop an activity from starting, so the widget has its own
  small mascots.

## Approaches
- **Chosen: Live Activity plus our own ding.** Works locked, and is Apple's route for recording from a button.
- Open the app on press: clear, but needs Face ID when locked.
- Sound only: smallest, but shows nothing, and Dev asked for the island.

## Not in this step
Gujarati commands, replies and recaps. The result of item 3 decides between Apple's recogniser and a
local model.

## Checks
Core rules (bars, level, trimming) have unit tests. Ding, buzz, island and locked recording can only be
checked on the phone.
