# Jarvis

Jarvis turns Ray-Ban Meta Gen 2 glasses into a hands-free input device for a Windows laptop: speak in Gujarati or English and the text is typed into the active window, or silently mouth a trained word to press a key or send a saved prompt. The full brief is in [docs/JARVIS.md](docs/JARVIS.md).

**Built so far**

- **Phase 0, glasses connection:** the phone app connects to the glasses and shows the measured motion sample rate, live values, and a glasses microphone check. Waiting to be confirmed on real glasses.
- **Phase 1, Windows bridge:** a one-file helper on the laptop types whatever the phone sends. Tested on the laptop; the phone side is waiting to be tried on a real iPhone.

Voice mode and silent mode are not built yet.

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

Then check the microphone: tap **Start mic test** and speak. **Input** should name the glasses, **Bluetooth mic** should say yes, and **Level** should move. Note the reported and measured rates.

To check the app without glasses, turn on **Use mock glasses** and tap **Connect**. This plays a synthetic recording through Meta's simulated glasses.

## Windows helper (Phase 1)

One-time setup on the laptop:

```
python -m pip install websockets pystray pillow
```

Start it:

```
python windows\jarvis_helper.py
```

A blue Jarvis icon appears in the system tray. The first time, Windows Firewall asks whether to allow Python on private networks. Allow it.

Pair the phone:

1. Put the phone and the laptop on the same Wi-Fi or hotspot.
2. Right-click the tray icon and choose **Pair a phone...**. A box shows the laptop address and a 6-digit code.
3. In the Jarvis app, open the **Laptop** tab, type the address and the code, and tap **Pair**. The first time, iOS asks to allow local network access. Allow it.
4. Click into Notepad on the laptop and tap **Type Gujarati test text** on the phone.

The tray menu also has **Pause Jarvis**, **Typing method** (typed Unicode, or paste from the clipboard for apps that mishandle typed Unicode), and **Open log**. Every message received is written to `windows/jarvis_helper.log`.

Settings live in `windows/config.json`, created on first run. Add entries under `"commands"` there to override what a command word does.

Limits:

- The helper cannot type into a window that runs as administrator unless the helper itself is started as administrator.
- Only devices on the local network can connect, and only with the pairing token. Do not forward port 8765 to the internet.

Run the helper tests with `python -m unittest discover tests`.

## Layout

```
app/                 the iPhone app
  GlassesSession.swift   link to the glasses, Motion stream, rate fallback
  MicMonitor.swift       glasses microphone check
  SensorsScreen.swift    Glasses tab
  Bridge.swift           link to the Windows helper
  LaptopScreen.swift     Laptop tab
  JarvisApp.swift        app entry point
  Info.plist
JarvisCore/          pure logic, no UI and no glasses SDK, unit-tested
  Sources/JarvisCore/RateMeter.swift
  Sources/JarvisCore/BridgeProtocol.swift
windows/
  jarvis_helper.py       the Windows helper, one file
tests/
  test_helper.py         helper tests
project.yml          XcodeGen spec that CI turns into the Xcode project
ci/                  build and test scripts run by GitHub Actions
docs/                brief, design, plan
```

## Voice typing (Phase 2)

Speak into the glasses and the laptop types what you said.

1. Start the helper on the laptop (`python windows\jarvis_helper.py`). It loads the
   speech models in the background, which takes about a minute. The tray menu shows
   **Speech: ready** when it is done.
2. On the phone, open the **Voice** tab, pick the language, click into a window on
   the laptop, tap **Start talking**, speak, and tap **Stop and type**.

How it works: the phone sends the glasses' microphone audio to the helper over
Wi-Fi. The helper passes it to `windows\jarvis_stt.py`, which runs two models on
the laptop. Nothing goes to the internet.

| Language | Model | Where it comes from |
|---|---|---|
| Gujarati, Hindi | AI4Bharat IndicConformer 600M | `D:\GUJU` (its Python and its model files) |
| English | NVIDIA Parakeet TDT 0.6B v3 | `models\parakeet-tdt-0.6b-v3`, copied from the Hey Nixi install |

`models\` and `windows\stt_libs\` are not in git. To set them up again: copy the
Parakeet folder from Hey Nixi, and run
`python -m pip install --no-deps --target windows\stt_libs onnx-asr`.
The paths are under `"stt"` in `windows\config.json`.

Saying exactly "jarvis send" (in English mode) presses Enter instead of typing the
words. The phrases are under `"voice_phrases"` in `windows\config.json`.

Do not run `D:\GUJU\START.bat` at the same time: both load models onto the same
8 GB graphics card.
