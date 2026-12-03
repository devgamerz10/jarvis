# Jarvis

An experiment: can the motion sensors in Ray-Ban Meta Gen 2 glasses pick up silently mouthed words? The full brief is in [docs/JARVIS.md](docs/JARVIS.md).

**Current stage: Phase 0.** The app connects to the glasses and shows whether motion samples arrive, and at what measured rate. Nothing else is built until that is confirmed on real glasses.

## How it is built (no Mac needed)

The app is an iPhone app, but it is written on Windows. Every push to `main` runs a GitHub Actions workflow that compiles it on a cloud Mac and produces an unsigned `Jarvis.ipa`. You install that file on the iPhone from Windows with Sideloadly, signed with a free Apple ID.

## Install on the iPhone

One-time setup on the Windows laptop:

1. Install **iTunes from apple.com** (not the Microsoft Store version). It provides the iPhone drivers.
2. Install **Sideloadly** from sideloadly.io.

Each install:

1. On GitHub, open **Actions**, pick the newest green **build** run, and download the **Jarvis-ipa** artifact. Unzip it to get `Jarvis.ipa`.
2. Connect the iPhone by cable and tap **Trust** on the phone.
3. In Sideloadly, drop in `Jarvis.ipa`, enter your Apple ID, and press **Start**.
4. On the iPhone, open **Settings > General > VPN & Device Management**, tap your Apple ID, and tap **Trust**.
5. On iOS 16 or newer, turn on **Settings > Privacy & Security > Developer Mode** and restart the phone when asked.

With a free Apple ID the app stops opening after 7 days. Repeat steps 2 and 3 to renew it.

## Prepare the glasses

1. Update the glasses and the Meta AI app.
2. In the Meta AI app, open **Settings > App Info** and tap the **App version** number five times. A **Developer Mode** toggle appears. Turn it on.
3. Developer Mode switches off after a glasses firmware update. Turn it on again if the app stops connecting.

## Run the Phase 0 test

1. Wear the glasses, open Jarvis, and tap **Register with Meta AI**. The Meta AI app opens. Approve Jarvis, and you are sent back.
2. Tap **Connect**.
3. Watch the screen:
   - **Session** should reach `started`.
   - **Motion** should reach `started`.
   - **Requested** shows the rate the app asked for. It starts at 60 Hz and steps down (30, 24, 15, 10) if the glasses refuse.
   - **Measured** is the real rate. It should settle near the requested rate.
   - **Stable for** counts unbroken streaming. Phase 0 passes when it reaches 2:00 and turns green.
4. Note the requested rate, the measured rate, and any text under **Last message**.

To check the app without glasses, turn on **Use mock glasses** and tap **Connect**. This plays a synthetic recording through Meta's simulated glasses.

## Layout

```
app/                 the iPhone app
  GlassesSession.swift   link to the glasses, Motion stream, rate fallback
  SensorsScreen.swift    the one Phase 0 screen
  JarvisApp.swift        app entry point
  Info.plist
JarvisCore/          pure logic, no UI and no glasses SDK, unit-tested
  Sources/JarvisCore/RateMeter.swift
project.yml          XcodeGen spec that CI turns into the Xcode project
.github/workflows/build.yml
docs/                brief, design, plan
```
