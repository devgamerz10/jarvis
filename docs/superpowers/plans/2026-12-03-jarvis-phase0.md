# Jarvis Phase 0 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** An iPhone app that connects to Ray-Ban Meta Gen 2 through Meta's DAT toolkit and shows the measured motion sample rate and live values, built without a Mac.

**Architecture:** A pure Swift package `JarvisCore` (no UI, no SDK) holds the rate measurement and is tested with `swift test` on a Linux runner. A SwiftUI app target holds one `GlassesSession` class that owns the DAT session and Motion stream, and one screen. GitHub Actions generates the Xcode project with XcodeGen, builds unsigned, and uploads an `.ipa`.

**Tech Stack:** Swift (language mode 5), SwiftUI, iOS 17.2+, meta-wearables-dat-ios 1.1.0 (`MWDATCore`, `MWDATMotion`, `MWDATMockDevice`), XcodeGen, GitHub Actions, Sideloadly.

**Spec:** `docs/superpowers/specs/2026-12-03-jarvis-phase0-design.md` and the owner's brief `docs/JARVIS.md`.

## Global Constraints

- No paid APIs, no cloud ML, everything local on the phone.
- Few files, readable code, no heavy frameworks.
- DAT pinned to exactly `1.1.0`. Deployment target iOS 17.2. Xcode 26.4+ on the runner.
- Motion rates that exist: 60, 30, 24, 15, 10, 5 Hz. Fallback order on `sensorUnavailable`: 60 → 30 → 24 → 15 → 10. (The brief's 50 Hz does not exist in the SDK.)
- The rate is fixed per Motion capability: changing it means `removeMotion()` then `addMotion` again.
- Every sensor field is optional. Never drop a whole sample for one null field.
- `MetaAppID` and `ClientToken` are `0` (Developer Mode, no attestation). No entitlements file.
- Build is unsigned (`CODE_SIGNING_ALLOWED=NO`); Sideloadly signs on install.

## Review Focus

1. Timestamps that repeat or go backwards (session restart): the rate must not become negative or infinite.
2. A gap in the stream (glasses paused by a touchpad tap): the "stable for" timer restarts instead of counting the gap.
3. Session stops (hinges closed) and the user taps Connect again: old tasks and listeners are cancelled, no double streams.
4. All fallback rates fail: the screen says so plainly instead of retrying forever.
5. Meta AI app not installed or Developer Mode off: the registration error text is shown on screen.

1 and 2 are pinned by `RateMeterTests`. 3 to 5 cannot be unit-tested without the binary SDK and are checked by reading the code and on the device.

---

### Task 1: `JarvisCore` package with `RateMeter`

**Files:** `JarvisCore/Package.swift`, `JarvisCore/Sources/JarvisCore/RateMeter.swift`, `JarvisCore/Tests/JarvisCoreTests/RateMeterTests.swift`

**Produces:**

```swift
public struct RateMeter {
  public init(windowSeconds: Double = 2.0, gapSeconds: Double = 0.5)
  public mutating func add(timestampNs: Int64)
  public mutating func reset()
  public var rateHz: Double { get }        // samples per second over the window, 0 with < 2 samples
  public var stableSeconds: Double { get } // time since the last gap or reset
  public var sampleCount: Int { get }      // all samples accepted since reset
}
```

- [ ] Tests: 60 Hz for 3 s gives `rateHz` within 0.5 of 60 and `stableSeconds` near 3; 30 Hz likewise; a 1 s gap restarts `stableSeconds`; a duplicate timestamp is ignored; a backwards timestamp resets; fewer than 2 samples gives 0.
- [ ] Implement, run `swift test` in CI (no Swift toolchain on the Windows laptop).

### Task 2: App target

**Files:** `project.yml`, `app/Info.plist`, `app/JarvisApp.swift`, `app/GlassesSession.swift`, `app/SensorsScreen.swift`

**Consumes:** `RateMeter`.

- [ ] `GlassesSession` (`@MainActor`, `ObservableObject`): `Wearables.configure()`, registration state stream, `register()`, `handle(url:)`, `connect()`, `disconnect()`, mock switch. On session `.started` it attaches Motion at the first rate; on `MotionError.sensorUnavailable` it removes Motion and attaches at the next rate.
- [ ] `SensorsScreen`: registration state, session state, motion state, requested rate, measured rate, stable-for timer with a 2-minute pass mark, sample count, accel, gyro, orientation, last error, buttons Register / Connect / Disconnect, mock toggle.
- [ ] Mock mode writes a 14-column CSV feed to a temp file and hands it to `MockMotionKit.setMotionFeed(fileURL:)`.

### Task 3: CI and install guide

**Files:** `.github/workflows/build.yml`, `README.md`, `.gitignore`

- [ ] Job `core-tests` on `ubuntu-latest`: `swift test` in `JarvisCore`.
- [ ] Job `ios-build` on a macOS runner: select the newest Xcode, `brew install xcodegen`, `xcodegen`, `xcodebuild` unsigned for `generic/platform=iOS`, zip `Payload/Jarvis.app` into `Jarvis.ipa`, upload artifact.
- [ ] README: Sideloadly install, trusting the app, Developer Mode, what to look for on screen.
- [ ] Push, watch the run, fix compile errors until both jobs are green.
