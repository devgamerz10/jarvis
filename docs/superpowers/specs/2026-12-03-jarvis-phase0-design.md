# Jarvis Phase 0 design: iPhone app built without a Mac

Date: 2026-12-03. Source brief: `JARVIS.md` (owner's build brief). This doc covers only what the brief left open.

## Intent

Answer the first question in the brief: do motion samples from Ray-Ban Meta Gen 2 actually arrive on the phone, and at what measured rate? Nothing else is built until the owner confirms this on real glasses.

## Decisions made by the owner

- Phone platform: **iOS (Swift)**. The owner has an iPhone and a Windows laptop, no Mac and no Android phone.
- Apple account: **free Apple ID** (no paid developer program).
- GitHub: public repo under the **devgamerz10** account.
- First-delivery scope: left to the builder ("do what's best").

## Approaches considered

1. **Android app built on Windows.** Simplest build loop, but the owner has no Android phone. Ruled out.
2. **iOS app, paid Apple Developer program or rented cloud Mac.** Works, costs money. Ruled out by the brief's no-paid rule.
3. **iOS app compiled on GitHub Actions macOS runners, installed from Windows with a sideloading tool and a free Apple ID.** Free. Each build takes about 10 minutes, and the installed app expires every 7 days and must be reinstalled. **Chosen**, because it is the only free route with the hardware the owner has.

## How approach 3 works

- Code is written on the Windows laptop in `D:\jarvis` and pushed to GitHub.
- A GitHub Actions workflow on a macOS runner builds the app with `xcodebuild` with code signing turned off, packs it as an unsigned `.ipa`, and uploads it as a build artifact.
- The Xcode project is generated in CI from a small `project.yml` (XcodeGen), so no Xcode project file is edited by hand on Windows.
- The owner downloads the `.ipa` and installs it on the iPhone with Sideloadly on Windows, which signs it with the free Apple ID. This needs Apple's device drivers (iTunes from apple.com) on the laptop.
- The glasses are put in **Developer Mode** in the Meta AI app (Settings > Your glasses > Developer Mode). In this mode the toolkit skips app attestation, so no Meta developer account or app registration is needed.

## Why a free Apple ID should be enough (from Meta's iOS guide, release 1.1.0)

- Registration with the Meta AI app uses a custom URL scheme, not universal links.
- The session runs over Bluetooth LE, which needs only an Info.plist usage string and the `bluetooth-central` background mode.
- The capabilities a free Apple ID cannot use (Hotspot Configuration, Wi-Fi info) are needed only for camera streaming, which Jarvis does not use.

## Risks, in order

1. **Unverified:** nobody has confirmed here that the toolkit's registration and Motion work in a sideloaded, free-signed app. Phase 0 is the test. If it fails, the fallbacks are a paid Apple account or an Android phone, both the owner's decision.
2. Motion is marked experimental and may accept start but deliver no samples on Gen 2 (the brief's known issue).
3. The toolkit needs Xcode 26.4+ and iOS 17.2+. The GitHub runner image must offer that Xcode version.
4. Free signing: the app expires after 7 days; at most 3 sideloaded apps per device.
5. Developer Mode switches off after glasses firmware updates and must be re-enabled.

## Scope of the first delivery (builder's call)

**Phase 0 only**, as the brief says. Reason: risks 1 and 2 can each end the project, so no signal code is written before they are cleared.

- `GlassesSession.swift`: toolkit configure, registration, device session, Motion at 60 Hz with fallback 50 → 30 → 10 on `sensorUnavailable`, per-field null handling.
- One screen: connection state, requested rate, **measured** rate, live accel and gyro values, seconds of stable streaming, last error.
- A debug switch to run against the Mock Device Kit, so the screen can be checked without glasses.
- `README.md`: install steps for the owner (Sideloadly, Developer Mode, trusting the app on the iPhone).

Exit: samples arrive at a stable measured rate for 2 minutes on the real glasses, confirmed by the owner.

## Not in this delivery

Recording, plots, training, evaluation, decoding, and the pure signal module (Phases 1 to 3 of the brief).

## Left to the builder

Bundle identifier and URL scheme names, CI details, screen layout.
