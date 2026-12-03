# Project Jarvis — Hands-free Gujarati Voice + Silent Commands from Ray-Ban Meta Gen 2

> Build brief for an AI coding agent (v2). **The project is already in progress.**
> Don't restart from scratch. First audit the existing code against this spec, list what's done, what's missing and what conflicts, then continue from there. Where existing code already makes a reasonable choice, keep it unless this spec says otherwise.

---

## 1. What Jarvis is (one paragraph)

Jarvis turns **Ray-Ban Meta Gen 2** glasses into a hands-free input device for the owner's **Windows laptop**. There are two input modes:
1. **Voice mode:** speak or whisper in **Gujarati / Hindi / Hinglish / English**, and the text gets typed into whatever window is active on the laptop, like Hey Nixi but from the glasses.
2. **Silent mode (experimental):** silently mouth a small set of command words. The glasses' motion sensors (IMU) detect them, and each word triggers a key press or a full saved prompt on the laptop.

A phone app talks to the glasses (Meta only allows phone apps), and a small Windows helper receives text and commands over local Wi-Fi and types them.

---

## 2. Who it's for and the use cases

**Primary user:** the owner, a developer and business owner in Surat who runs AI coding agents (Claude Code, Claude remote control, Warp) on a Windows laptop, works in Gujarati/Hindi/English, and is often away from the keyboard (college lectures, meetings, the factory floor).

### Core use cases

| # | Situation | Mode | What happens |
|---|---|---|---|
| U1 | Agent (Claude Code / Warp / Claude remote control) asks for permission while the owner is away from the keyboard | Silent | Mouth **"haan"** → `y` + Enter is typed. Mouth **"naa"** → rejected. |
| U2 | Agent finished a step and is waiting | Silent | Mouth **"aage"** → types the saved prompt *"continue with the next step"* + Enter |
| U3 | Agent is going in the wrong direction | Silent | Mouth **"stop"** → sends `Esc` |
| U4 | Agent shows a numbered menu | Silent | Mouth **"ek" / "be" / "tran"** → types `1` / `2` / `3` + Enter |
| U5 | Owner wants to write a full prompt without typing | Voice | Speak or whisper in Gujarati/Hinglish → transcribed locally → typed into the active window (Claude chat, VS Code, terminal, browser, WhatsApp Web) |
| U6 | In a lecture or meeting where speaking aloud isn't possible | Silent | Approve, continue or stop running agents with no sound and no hands |
| U7 | On the factory floor, hands busy | Voice | Dictate notes, messages or prompts in Gujarati straight to the laptop |
| U8 | Quick saved actions | Silent | Mouth **"check"** → types *"run the tests and fix any failures"*. Owner can map any trained word to any prompt/macro. |

### What Jarvis is NOT (set expectations)
- Silent mode is **not** free-form dictation. Expect **5–10 reliable trained words**, specific to that user and possibly to that session.
- It doesn't run apps on the glasses. The glasses are a sensor/mic peripheral.
- It doesn't use cloud speech or paid APIs. Everything runs locally.

---

## 3. Hard constraints (owner preferences)

- **No paid APIs, no cloud services, no proxy dependencies.** Speech recognition and silent matching run locally (phone or laptop).
- **No LLM needed for silent mode.** Use classic DSP + template matching.
- **Keep things small:** few files, readable code. The Windows helper should ideally be a **single file**.
- The owner builds and modifies his own tools, so avoid heavy frameworks and magic.
- Works on **local Wi-Fi / hotspot**. Must still work with no internet.

---

## 4. System architecture

```
┌──────────────────────┐   Bluetooth (Meta DAT)   ┌────────────────────────────┐
│ Ray-Ban Meta Gen 2   │ ───────────────────────▶ │ Phone app: "Jarvis"        │
│ • IMU (accel/gyro)   │   Motion samples         │ • DAT session              │
│ • 5-mic array        │   Mic audio (HFP)        │ • Silent recognizer (DTW)  │
│ • Capture button /   │                          │ • Voice: VAD + capture     │
│   touchpad (if DAT   │                          │ • (optional) on-phone STT  │
│   exposes inputs)    │                          │ • Recorder / Train / Eval  │
└──────────────────────┘                          └─────────────┬──────────────┘
                                                                │ WebSocket over LAN
                                                                │ (JSON text/commands,
                                                                │  or audio chunks)
                                                  ┌─────────────▼──────────────┐
                                                  │ Windows helper (laptop)    │
                                                  │ • Tray app, single file    │
                                                  │ • Pairing + token auth     │
                                                  │ • (optional) local STT     │
                                                  │ • Command → action map     │
                                                  │ • Types into active window │
                                                  └────────────────────────────┘
```

### Where speech-to-text runs (decide once, document it)
- **Option A, on the laptop (recommended to start):** the phone streams 16 kHz mono PCM chunks to the helper, and the helper runs the owner's Gujarati model. Easiest because the model already runs on PC (Hey Nixi-style setup).
- **Option B, on the phone:** a quantized model runs in the app and only text is sent. Better battery/latency later, harder to set up.
- The interface must allow switching between A and B without changing the protocol for typed text.

---

## 5. Platform & SDK

- **Glasses:** Ray-Ban Meta Gen 2, firmware **v20+**, paired with the **Meta AI** app.
- **SDK:** Meta Wearables Device Access Toolkit (DAT) **1.0+** (free, iOS + Android).
  - Docs: https://wearables.developer.meta.com/docs/develop/dat
  - Getting started: https://wearables.developer.meta.com/docs/develop/dat/getting-started-toolkit/
  - **Motion (IMU):** https://wearables.developer.meta.com/docs/develop/dat/motion/
  - Docs MCP for AI agents: https://wearables.developer.meta.com/docs/develop/dat/ai-assisted-mcp/
  - iOS SDK: https://github.com/meta/meta-wearables-dat-ios (Android SDK under the same org)
- **Phone platform:** `TODO: owner to confirm — Android (Kotlin) or iOS (Swift)`. If code already exists, use whatever it uses.
- **Laptop:** Windows 10/11.

### Key SDK facts (verify against current docs; the SDK changes often)
- Apps run **on the phone**, not on the glasses. Sensor data streams during a foreground **device session**.
- **Motion:** accelerometer, gyroscope and orientation samples. Each field is **independently nullable**, so handle nulls per field and never drop the whole sample.
- Sampling rate via `MotionConfiguration(samplingRate:)`, **5–60 Hz, default 10 Hz**. The rate is a target, not a guarantee, so **measure the actual rate**. On `sensorUnavailable`, retry one rate lower.
- **Known issue:** on some models (Oakley Vanguard) Motion starts but never delivers samples. Confirm Gen 2 actually delivers.
- **Mic:** comes over the Bluetooth hands-free profile (HFP), so expect **8–16 kHz mono**. Design STT input for 16 kHz mono PCM and resample if needed.
- No background motion yet. A foreground session is required.
- **Mock Device Kit** is available for testing without glasses.
- Windows can't use DAT. **All glasses access goes through the phone.**

---

## 6. Reference projects

1. **Subvox:** https://github.com/joeblau/subvox, a macOS silent-speech prototype using AirPods head motion. **Clone it and read** `MotionFeatures`, `DTW`, `TemplateClassifier`, `Evaluation` and `CaptureController`. Jarvis silent mode ports this approach.
2. **Owner's Gujarati Hey Nixi-style dictation:** the owner has already built a Gujarati version of a local dictation pipeline (Hey Nixi uses NVIDIA Parakeet TDT 0.6B for STT and Qwen3.5-0.8B for local grammar cleanup; Parakeet has no Indic support, so the Gujarati build swaps the STT model).
   - `TODO: owner to fill in — path/repo of the Gujarati build, STT model name, runtime (ONNX / whisper.cpp / other), and whether it runs on CPU or GPU.`
   - Jarvis voice mode should **reuse that pipeline** rather than build a new STT stack. Wrap it behind a simple interface: `transcribe(pcm16k_mono) -> text`.
   - Optional cleanup step (local small LLM, like Nixi's Qwen) for punctuation/grammar. It's toggleable and off by default for commands.

---

## 7. Feature spec

### 7.1 Phone app: screens
1. **Connect:** DAT session state, glasses battery (if exposed), **measured** IMU rate, mic level, laptop connection state (paired / connected / latency ms).
2. **Sensors:** live plots of accel (x,y,z), gyro (x,y,z) and orientation, plus a session recorder.
3. **Train (silent):** pick a word → hold → mouth → release = one template. **Evaluate** shows LOO accuracy, chance, permutation-test p-value, a confusion matrix and feature-set checkboxes (accel / gyro / orientation).
4. **Live:** mode switch **Voice / Silent / Both**, a transcript log of what was sent to the laptop, and the last recognized command with its confidence.
5. **Commands:** map each trained silent word to an action (see 7.4). Mappings are stored on the phone and synced to the helper.

### 7.2 Triggering (push-to-talk / push-to-mouth)
- Default: **hold an on-screen button** on the phone.
- Preferred, if DAT exposes glasses inputs: **glasses capture button or touchpad tap** to start/stop capture, which makes it truly hands-free. Check the docs for what input events are available.
- Later: **auto-detect** (energy above a calibrated noise floor with ~200 ms pre-roll and ~300 ms hangover) for silent mode, and VAD for voice mode.

### 7.3 Voice mode
- Capture glasses mic audio during a trigger → 16 kHz mono PCM.
- Option A: stream chunks to the helper → helper runs Gujarati STT → types the text.
- Option B: STT on the phone → send `{type:"text"}`.
- Support Gujarati script output (ગુજરાતી), Hindi (Devanagari), Hinglish and English.
- **Spoken commands:** if the final transcript exactly matches a command phrase (e.g. "jarvis send", "jarvis stop"), run the action instead of typing it. Keep the phrase list configurable.

### 7.4 Silent mode
- Segment → features → DTW 1-NN → reject if distance > `maxDistance` or margin < `minConfidence` (sliders).
- On accept, send `{type:"command", name:"<word>"}` to the helper.
- **Default command map** (editable):

| Word | Action |
|---|---|
| haan / yes | type `y` + Enter |
| naa / no | type `n` + Enter |
| aage / next | type "continue with the next step" + Enter |
| stop | key `Esc` |
| ek / be / tran | type `1` / `2` / `3` + Enter |
| check | type "run the tests and fix any failures" + Enter |
| send | key `Enter` |

- Low confidence means **do nothing** and show it on the phone. A wrong approval is worse than a missed one.
- Optional **safety setting:** for `haan` (approve), require it twice within 2 s, or confirm with a glasses tap.

### 7.5 Windows helper
- **A single-file app** (agent's choice of language, consistent with existing code; Python with a small dependency list, C#, Rust or Go are all fine). It runs in the system tray and auto-starts optionally.
- **Discovery/pairing:** shows a QR code or 6-digit code. The phone scans or enters it and gets the IP + port + token. Optional mDNS discovery.
- **Server:** WebSocket on LAN, listening only on the local network interface. Reject anything without a valid token.
- **Typing into the active window:**
  - Use `SendInput` with `KEYEVENTF_UNICODE` for text so **Gujarati/Devanagari Unicode works**, or a clipboard-paste fallback (save clipboard → set text → Ctrl+V → restore clipboard). Make the method configurable, since some apps (terminals) behave differently.
  - Special keys: Enter, Esc, Tab, arrows, Ctrl+C.
- **Command → action map** from the phone, plus local overrides in a JSON config.
- **Tray menu:** connected status, pause Jarvis, choose typing method, open log, quit.
- **Log:** every received message with time and action taken (helps debug false triggers).
- **Optional STT host (Option A):** loads the owner's Gujarati model once at startup and transcribes incoming audio.

### 7.6 Protocol (phone ↔ helper), JSON over WebSocket
```json
{ "type": "hello",   "token": "...", "device": "phone", "version": 1 }
{ "type": "text",    "text": "નમસ્તે, આ ફાઇલ ઠીક કર", "lang": "gu", "enter": false }
{ "type": "command", "name": "haan", "confidence": 0.82 }
{ "type": "key",     "key": "Esc" }
{ "type": "audio_start", "rate": 16000, "channels": 1, "format": "s16le" }
{ "type": "audio_chunk", "seq": 12, "b64": "..." }
{ "type": "audio_end" }
{ "type": "config",  "commands": { "haan": [{"type":"text","text":"y"},{"type":"key","key":"Enter"}] } }
{ "type": "ack",     "ref": 12, "status": "typed" }
```
Keep it versioned (`version`) and ignore unknown fields.

---

## 8. Silent recognizer algorithm (port from Subvox)

1. **Segmentation:** trigger hold, or energy (gyro magnitude) > noise floor × k, with pre-roll and hangover.
2. **Features per frame:** user accel (3), gyro (3), orientation change since segment start (3). Mean-centre each channel per segment, trim quiet lead-in/out frames, and resample to uniform timing if timestamps jitter.
3. **Normalisation:** z-scale each channel with mean/std over the training set.
4. **Matching:** multivariate DTW with a Sakoe–Chiba band (start at 10–15% of length), 1-nearest-neighbour per word.
5. **Rejection:** distance threshold + margin to runner-up.
6. **Evaluation:** leave-one-out accuracy, then a **500× label-permutation test**, where p = (count(shuffled ≥ real) + 1) / 501. **p < 0.05 means the signal is real.**

Put this in **one pure module** (no UI, no SDK imports) with unit tests.

---

## 9. Phases & status checklist

> Agent: mark each item ✅ done / 🟡 partial / ❌ missing after auditing the existing code.

### Phase 0: Glasses connection
- [ ] DAT integrated, app registered, device session starts
- [ ] Motion at 60 Hz with fallback 50 → 30 → 10
- [ ] Measured IMU rate shown and stable for 2+ min on **Gen 2**
- [ ] Glasses mic audio captured, sample rate measured

### Phase 1: Windows bridge (high value, independent of silent-mode results)
- [ ] Windows helper: tray, pairing, token, WebSocket server
- [ ] Phone sends `text` / `key` / `command` and the helper types it into the active window
- [ ] Gujarati Unicode typed correctly in Notepad, the Claude web chat, VS Code and Windows Terminal
- [ ] Latency under 300 ms on LAN

### Phase 2: Voice mode
- [ ] Glasses mic → helper → owner's Gujarati STT → typed text
- [ ] Spoken command phrases
- [ ] Optional cleanup LLM toggle

### Phase 3: Silent mode, record + evaluate
- [ ] Recorder (`motion.csv`, `events.csv`, `meta.json`, zip export)
- [ ] Train screen + Evaluate (LOO, permutation p-value, confusion matrix, feature checkboxes)
- [ ] Experiment run per §10, results in `docs/results.md`
- **Gate:** continue to Phase 4 only if silent p < 0.05 with usable accuracy

### Phase 4: Silent commands live
- [ ] Live recognition → `command` messages → helper actions
- [ ] Command mapping UI + default map
- [ ] Safety setting for approve
- [ ] Auto-detect segmentation (optional)

### Phase 5: Polish
- [ ] Glasses button/touch trigger (if DAT exposes it)
- [ ] Reconnect handling (glasses, Wi-Fi, laptop sleep)
- [ ] Battery check at 60 Hz vs 30 Hz
- [ ] Settings export/import

---

## 10. Silent-mode experiment protocol

1. The same 5-word script (`haan, naa, aage, stop, check`), 10 reps each, under three conditions: **Normal speech → Whisper → Silent mouthing**.
2. Don't re-seat the glasses during a run. Note it in `meta.json` if they move.
3. Fill in:

| Condition | Features | Rate | LOO acc | Chance | p-value |
|---|---|---|---|---|---|
| normal | all | 60 Hz | | 20% | |
| whisper | all | 60 Hz | | 20% | |
| silent | all | 60 Hz | | 20% | |
| silent | gyro only | 60 Hz | | 20% | |
| silent | all | 30 Hz | | 20% | |

4. Repeat silent on a second day to check whether templates survive re-wearing.

---

## 11. Known limits & risks

- **Silent signal may be weak on glasses.** The frame rests on the nose and ear tops (AirPods sit in the ear canal, which moves with the jaw). Phase 3 decides. Voice mode + the Windows bridge are useful even if silent mode fails.
- Silent templates are user- and session-specific.
- HFP mic audio is narrowband compared with a laptop mic, so test Gujarati STT accuracy on glasses audio specifically.
- Typing into terminals and elevated (admin) windows may need the clipboard method or an elevated helper.
- Security: the helper types keystrokes, so it must be LAN-only, token-authenticated and pausable. Never expose it to the internet.

---

## 12. Testing

- Unit tests for the silent module: DTW (identical → 0, band respected), z-scaling, trimming, permutation test (random → p roughly uniform, separable → p ≈ 1/501).
- Helper tests: Unicode typing of Gujarati/Devanagari strings, special keys, rejection of bad tokens.
- Protocol tests: malformed JSON, unknown types, out-of-order audio chunks.
- Use Mock Device Kit for phone flows without glasses.

---

## 13. Suggested structure (adapt to what already exists)

```
jarvis/
  README.md
  JARVIS.md                 # this file
  phone/                    # Android or iOS app
    GlassesSession.*        # DAT session, motion + mic, rate fallback
    Recorder.*              # CSV/JSON writer + export
    SignalCore.*            # silent recognizer (pure)
    Bridge.*                # WebSocket client, pairing, protocol
    Screens: Connect, Sensors, Train, Live, Commands
  windows/
    jarvis_helper.*         # single-file tray helper (server, typing, actions, optional STT host)
    config.json
  tests/
  docs/
    results.md
```

---

## 14. First tasks for the agent

1. **Audit** the existing code against §9 and post the status checklist.
2. Ask the owner for the open TODOs: **phone platform** (if not obvious from the code) and **Gujarati STT model details/path** (§6).
3. Clone Subvox for reference.
4. Continue with the highest-priority missing item, in this order: **Phase 0 → Phase 1 (Windows bridge) → Phase 2 (voice) → Phase 3/4 (silent)**.
5. Stop and report after each phase so the owner can test on the real Gen 2 glasses.
