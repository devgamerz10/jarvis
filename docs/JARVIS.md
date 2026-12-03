# Project Jarvis — Silent Speech from Ray-Ban Meta Gen 2 Motion Data

> Build brief for an AI coding agent. Read fully before writing code.

## 1. Goal

Find out whether the IMU (accelerometer + gyroscope) in **Ray-Ban Meta Gen 2** glasses carries enough signal to recognize **silently mouthed words**, and if it does, turn them into text.

This is an **experiment first, product second**. Phase 1 must answer a yes/no question with statistics before any "real" decoding UI is built.

**Inspiration / reference implementation:** [joeblau/subvox](https://github.com/joeblau/subvox) is a macOS app that does the same thing with AirPods Pro head-motion data (`CMHeadphoneMotionManager`). Jarvis ports its approach to Meta glasses. Clone it and read `MotionFeatures`, `DTW`, `TemplateClassifier`, `Evaluation` and `CaptureController` before starting.

## 2. Hard constraints (owner preferences)

- **No paid APIs, no proxy dependencies.** Everything runs locally on the phone.
- **No LLM / ML cloud services.** Classic signal processing + template matching only (same as Subvox).
- Keep the architecture small and readable. Prefer few files over many layers.
- Owner builds his own tooling, so favour code he can understand and modify over heavy frameworks.

## 3. Platform & SDK

- **Hardware:** Ray-Ban Meta Gen 2, firmware **v20+**, paired with the **Meta AI** app.
- **SDK:** Meta Wearables Device Access Toolkit (DAT) **1.0+**. It's free and supports both iOS and Android.
  - Docs home: https://wearables.developer.meta.com/docs/develop/dat
  - Getting started: https://wearables.developer.meta.com/docs/develop/dat/getting-started-toolkit/
  - **Motion capability (the key one):** https://wearables.developer.meta.com/docs/develop/dat/motion/
  - AI-assisted setup / docs MCP: https://wearables.developer.meta.com/docs/develop/dat/ai-assisted-mcp/
  - iOS SDK repo: https://github.com/meta/meta-wearables-dat-ios (Android equivalent under the same org)
- **Phone platform:** `TODO: owner to confirm — Android (Kotlin) or iOS (Swift)`. Pick one; don't build both.

### Key SDK facts (verify against the current docs; the SDK changes often)

- The app runs **on the phone**, not on the glasses. The glasses stream sensor data over Bluetooth during a **device session**.
- Motion streams IMU samples (accelerometer, gyroscope, orientation). Each reading in a sample is **independently nullable**, so handle nulls per field and don't drop the whole sample.
- Sampling rate is set via `MotionConfiguration(samplingRate:)`. Supported range is **5–60 Hz, default 10 Hz**. The requested rate is a **target, not a guarantee**, so always measure the actual rate.
- On `sensorUnavailable`, the docs suggest retrying at a lower rate.
- Known issue: on some models (Oakley Vanguard) Motion accepts start but never delivers samples. **Step 1 is to confirm samples actually arrive on Gen 2.**
- Motion only runs during a foreground session. Background motion isn't supported yet.
- A **Mock Device Kit** exists for testing without hardware.

## 4. Why this might (or might not) work

| | AirPods (Subvox) | Ray-Ban Meta Gen 2 (Jarvis) |
|---|---|---|
| Sample rate | ~25 Hz, processed | up to 60 Hz, raw accel/gyro |
| Coupling to jaw | Earbud sits in ear canal, which deforms with jaw motion | Frame rests on nose + ear tops, so coupling is weaker |
| Risk | Low signal rate | **Mouthing may barely move the frame** |

The statistical test in Phase 2 is what decides. Don't skip it.

## 5. Phases

### Phase 0: Connection smoke test
- [ ] Integrate DAT, register the app, start a device session with the glasses.
- [ ] Add Motion at 60 Hz (fall back 50 → 30 → 10 on `sensorUnavailable`).
- [ ] Screen shows: connection state, **measured** sample rate, live accel + gyro values.
- **Exit criteria:** samples arrive at a stable, measured rate for at least 2 minutes.

### Phase 1: Sensors + recording
- [ ] Live scrolling plots: accel (x,y,z), gyro (x,y,z), orientation.
- [ ] **Hold-to-record** button (big on-screen button, since there's no Space key on a phone). Optionally also use a glasses touch/capture gesture if DAT exposes inputs.
- [ ] Session recorder writes to app documents:
  - `motion.csv`: `t, ax, ay, az, gx, gy, gz, qw, qx, qy, qz` (t = seconds from session start, empty cell for null fields)
  - `events.csv`: `start_t, end_t, label, prediction`
  - `meta.json`: condition (`normal` / `whisper` / `silent`), word list, requested vs measured rate, firmware, timestamp
- [ ] Share/export a session folder as a zip.

### Phase 2: Train + Evaluate (the "is it real?" test)
- [ ] Word picker (default 5 words, e.g. `yes, no, stop, next, call`).
- [ ] Hold → mouth word → release = one template stored with its label.
- [ ] Dataset persisted as JSON in app storage.
- [ ] **Evaluate** button runs:
  - Leave-one-out 1-NN classification accuracy
  - **500× label-permutation test**, giving the p-value
  - Accuracy vs chance (1 / n_words)
  - Confusion matrix
- [ ] Feature-set checkboxes: accel / gyro / orientation, so you can test which channels carry the signal.
- **Exit criteria:** with ~10 reps per word, silent-mouthing **p < 0.05** means continue to Phase 3. Otherwise document the results and stop (or try mounting variations).

### Phase 3: Decode (only if Phase 2 passes)
- [ ] Live decode: hold-to-capture, or auto-segmentation with energy trigger above a calibrated noise floor (pre-roll + hangover).
- [ ] Each segment is DTW-matched against templates and appended to a transcript.
- [ ] Reject if best distance > `maxDistance` or margin to runner-up < `minConfidence` (both adjustable with sliders).
- [ ] Optional: phone mic speech transcript side-by-side for comparison (on-device recognizer only, no cloud).

## 6. Algorithm spec (port from Subvox)

1. **Segmentation:** button hold, or energy (e.g. gyro magnitude) above noise floor × k, with ~200 ms pre-roll and ~300 ms hangover.
2. **Features per frame:** user accel (3), gyro / rotation rate (3), orientation change since segment start (3, e.g. Euler deltas from quaternion).
   - Mean-centre each channel per segment.
   - Trim quiet lead-in/lead-out frames.
   - Resample to a uniform rate if timestamps jitter.
3. **Normalisation:** z-scale each channel using mean/std over the whole training set.
4. **Matching:** multivariate DTW with **Sakoe–Chiba band** (start at 10–15% of length), 1-nearest-neighbour per word.
5. **Rejection:** distance threshold + margin threshold.
6. **Evaluation:** LOO accuracy; permutation test shuffles labels 500×, reruns LOO, and p = (count(shuffled ≥ real) + 1) / 501.

Put the DSP + DTW + evaluation in **one pure module** with no UI or SDK imports, so it can be unit-tested on synthetic data.

## 7. Experiment protocol

1. Same 5-word script, 10 reps each, in three conditions: **Normal speech → Whisper → Silent mouthing**.
2. Don't touch or re-seat the glasses between conditions in a run, and note it in `meta.json` if you do.
3. Run Evaluate per condition and per feature set; record the table:

| Condition | Features | LOO acc | Chance | p-value |
|---|---|---|---|---|
| normal | all | | 20% | |
| whisper | all | | 20% | |
| silent | all | | 20% | |
| silent | gyro only | | 20% | |

4. Also try **60 Hz vs 30 Hz** to see if the higher rate matters.

## 8. Known limits (set expectations)

- Templates will be **user- and session-specific**. Re-seating glasses will likely shift the signal.
- Small vocabulary only (5–20 words), so this isn't free dictation.
- IMU captures head/jaw movement, not vocal vibration.
- Glasses battery drain at 60 Hz is unknown, so measure it.

## 9. Testing

- Unit tests for DTW (identical sequences → 0, band respected), z-scaling, trimming and the permutation test (random data → p ≈ uniform, perfectly separable data → p ≈ 1/501).
- Use Mock Device Kit for UI/session flow without glasses.

## 10. Suggested structure (keep it small)

```
jarvis/
  README.md
  app/                      # Android or iOS project
    GlassesSession.*        # DAT session + Motion stream, rate fallback
    Recorder.*              # CSV/JSON session writer + export
    SignalCore.*            # features, z-scale, DTW, 1-NN, LOO, permutation test (pure, no SDK)
    Screens: Sensors, Train, Decode
  tests/
    SignalCoreTests.*
  docs/
    results.md              # experiment table from §7
```

## 11. First task for the agent

1. Ask the owner: **Android or iOS?**
2. Set up DAT using the official getting-started guide and docs MCP.
3. Deliver **Phase 0** only, and stop for the owner to confirm samples arrive from the Gen 2 glasses before continuing.
