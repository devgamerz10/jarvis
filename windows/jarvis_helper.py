"""Jarvis Windows helper.

Receives text, keys and commands from the Jarvis phone app over a WebSocket on
the local network and types them into whatever window is active.

Run:      python jarvis_helper.py            (tray icon)
          python jarvis_helper.py --pair     (tray icon, and print a pairing code now)
          python jarvis_helper.py --no-tray  (console only)
Needs:    pip install websockets pystray pillow   (pystray and pillow only for the tray)

Security: only private (LAN) addresses may connect, every connection must
present the pairing token, and the tray has a Pause switch. Never forward this
port to the internet: whoever holds the token can type on this laptop.
"""

import asyncio
import ctypes
import hmac
import ipaddress
import json
import logging
import os
import secrets
import socket
import sys
import threading
import time
from pathlib import Path

VERSION = 1
HERE = Path(__file__).resolve().parent
CONFIG_PATH = HERE / "config.json"
LOG_PATH = HERE / "jarvis_helper.log"
MAX_TEXT = 10_000          # longest text typed from one message
CHAR_DELAY_S = 0.025       # pause after each typed character; Notepad garbles text below ~0.02
MAX_BAD_CODES = 5          # wrong pairing codes before the code is thrown away
CODE_LIFETIME_S = 300      # a pairing code works for five minutes

log = logging.getLogger("jarvis")

# What each silent or spoken command does. The phone can replace these with a
# "config" message, and config.json "commands" overrides both.
DEFAULT_COMMANDS = {
    "haan": [{"type": "text", "text": "y"}, {"type": "key", "key": "Enter"}],
    "yes": [{"type": "text", "text": "y"}, {"type": "key", "key": "Enter"}],
    "naa": [{"type": "text", "text": "n"}, {"type": "key", "key": "Enter"}],
    "no": [{"type": "text", "text": "n"}, {"type": "key", "key": "Enter"}],
    "aage": [{"type": "text", "text": "continue with the next step"}, {"type": "key", "key": "Enter"}],
    "next": [{"type": "text", "text": "continue with the next step"}, {"type": "key", "key": "Enter"}],
    "stop": [{"type": "key", "key": "Esc"}],
    "ek": [{"type": "text", "text": "1"}, {"type": "key", "key": "Enter"}],
    "be": [{"type": "text", "text": "2"}, {"type": "key", "key": "Enter"}],
    "tran": [{"type": "text", "text": "3"}, {"type": "key", "key": "Enter"}],
    "check": [{"type": "text", "text": "run the tests and fix any failures"}, {"type": "key", "key": "Enter"}],
    "send": [{"type": "key", "key": "Enter"}],
}

# ---------------------------------------------------------------- key events

KEYEVENTF_KEYUP = 0x0002
KEYEVENTF_UNICODE = 0x0004

VK = {
    "enter": 0x0D, "esc": 0x1B, "escape": 0x1B, "tab": 0x09, "backspace": 0x08,
    "space": 0x20, "delete": 0x2E, "home": 0x24, "end": 0x23,
    "up": 0x26, "down": 0x28, "left": 0x25, "right": 0x27,
    "ctrl": 0x11, "shift": 0x10, "alt": 0x12,
}
MODIFIERS = ("ctrl", "shift", "alt")


def text_events(text):
    """Key events that type `text`, as (virtual_key, scan_code, flags) tuples.

    Each character goes as a Unicode event, so Gujarati and Devanagari need no
    keyboard layout. Characters outside the basic plane become two UTF-16 units.
    """
    events = []
    for ch in text:
        if ch == "\r":
            continue
        if ch == "\n":
            events += key_events("Enter")
            continue
        if ch == "\t":
            events += key_events("Tab")
            continue
        units = ch.encode("utf-16-le")
        for i in range(0, len(units), 2):
            unit = int.from_bytes(units[i:i + 2], "little")
            events.append((0, unit, KEYEVENTF_UNICODE))
            events.append((0, unit, KEYEVENTF_UNICODE | KEYEVENTF_KEYUP))
    return events


def key_events(combo):
    """Key events for a named key or combination such as "Esc" or "Ctrl+C".

    Raises ValueError for a name it does not know.
    """
    parts = [p.strip().lower() for p in str(combo).split("+") if p.strip()]
    if not parts:
        raise ValueError("empty key")
    *mods, key = parts
    for m in mods:
        if m not in MODIFIERS:
            raise ValueError(f"unknown modifier: {m}")
    if key in VK:
        vk = VK[key]
    elif len(key) == 1 and (key.isascii() and key.isalnum()):
        vk = ord(key.upper())
    else:
        raise ValueError(f"unknown key: {key}")
    events = [(VK[m], 0, 0) for m in mods]
    events += [(vk, 0, 0), (vk, 0, KEYEVENTF_KEYUP)]
    events += [(VK[m], 0, KEYEVENTF_KEYUP) for m in reversed(mods)]
    return events


class Typer:
    """Sends key events to the active window with the Windows SendInput call."""

    def __init__(self):
        from ctypes import wintypes
        self.w = wintypes
        self.user32 = ctypes.WinDLL("user32", use_last_error=True)
        self.kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
        ULONG_PTR = ctypes.c_size_t

        class KEYBDINPUT(ctypes.Structure):
            _fields_ = [("wVk", wintypes.WORD), ("wScan", wintypes.WORD),
                        ("dwFlags", wintypes.DWORD), ("time", wintypes.DWORD),
                        ("dwExtraInfo", ULONG_PTR)]

        class MOUSEINPUT(ctypes.Structure):  # only here so the union has the right size
            _fields_ = [("dx", wintypes.LONG), ("dy", wintypes.LONG),
                        ("mouseData", wintypes.DWORD), ("dwFlags", wintypes.DWORD),
                        ("time", wintypes.DWORD), ("dwExtraInfo", ULONG_PTR)]

        class _U(ctypes.Union):
            _fields_ = [("ki", KEYBDINPUT), ("mi", MOUSEINPUT)]

        class INPUT(ctypes.Structure):
            _fields_ = [("type", wintypes.DWORD), ("u", _U)]

        self.INPUT, self.KEYBDINPUT, self._U = INPUT, KEYBDINPUT, _U
        self.user32.SendInput.argtypes = [wintypes.UINT, ctypes.POINTER(INPUT), ctypes.c_int]
        self.user32.SendInput.restype = wintypes.UINT

    def send(self, events):
        """Sends the events in one batch. Returns False if Windows blocked them
        (this happens when the active window runs as administrator)."""
        if not events:
            return True
        array = (self.INPUT * len(events))()
        for slot, (vk, scan, flags) in zip(array, events):
            slot.type = 1  # INPUT_KEYBOARD
            slot.u.ki = self.KEYBDINPUT(vk, scan, flags, 0, 0)
        sent = self.user32.SendInput(len(events), array, ctypes.sizeof(self.INPUT))
        return sent == len(events)

    def type_text(self, text, method="unicode"):
        if method == "paste":
            return self.paste(text)
        # One character per call with a short pause. Sent as one big batch,
        # apps such as the Windows 11 Notepad fall behind and repeat the last
        # character in place of the ones they missed.
        ok = True
        for ch in text:
            ok = self.send(text_events(ch)) and ok
            time.sleep(CHAR_DELAY_S)
        return ok

    def press(self, combo):
        return self.send(key_events(combo))

    # Clipboard method: some terminals handle a paste better than typed Unicode.
    def paste(self, text):
        old = self._clipboard_get()
        if not self._clipboard_set(text):
            return self.send(text_events(text))
        ok = self.send(key_events("Ctrl+V"))
        time.sleep(0.2)  # let the app read the clipboard before it is restored
        if old is not None:
            self._clipboard_set(old)
        return ok

    def _open_clipboard(self):
        for _ in range(10):
            if self.user32.OpenClipboard(None):
                return True
            time.sleep(0.02)
        return False

    def _clipboard_get(self):
        CF_UNICODETEXT = 13
        self.user32.GetClipboardData.restype = ctypes.c_void_p
        self.kernel32.GlobalLock.restype = ctypes.c_void_p
        self.kernel32.GlobalLock.argtypes = [ctypes.c_void_p]
        self.kernel32.GlobalUnlock.argtypes = [ctypes.c_void_p]
        if not self._open_clipboard():
            return None
        try:
            handle = self.user32.GetClipboardData(CF_UNICODETEXT)
            if not handle:
                return None
            pointer = self.kernel32.GlobalLock(handle)
            if not pointer:
                return None
            try:
                return ctypes.wstring_at(pointer)
            finally:
                self.kernel32.GlobalUnlock(handle)
        finally:
            self.user32.CloseClipboard()

    def _clipboard_set(self, text):
        CF_UNICODETEXT, GMEM_MOVEABLE = 13, 0x0002
        data = (text + "\0").encode("utf-16-le")
        self.kernel32.GlobalAlloc.restype = ctypes.c_void_p
        self.kernel32.GlobalAlloc.argtypes = [ctypes.c_uint, ctypes.c_size_t]
        self.kernel32.GlobalLock.restype = ctypes.c_void_p
        self.kernel32.GlobalLock.argtypes = [ctypes.c_void_p]
        self.kernel32.GlobalUnlock.argtypes = [ctypes.c_void_p]
        self.user32.SetClipboardData.argtypes = [ctypes.c_uint, ctypes.c_void_p]
        self.user32.SetClipboardData.restype = ctypes.c_void_p
        if not self._open_clipboard():
            return False
        try:
            self.user32.EmptyClipboard()
            handle = self.kernel32.GlobalAlloc(GMEM_MOVEABLE, len(data))
            if not handle:
                return False
            pointer = self.kernel32.GlobalLock(handle)
            ctypes.memmove(pointer, data, len(data))
            self.kernel32.GlobalUnlock(handle)
            return bool(self.user32.SetClipboardData(CF_UNICODETEXT, handle))
        finally:
            self.user32.CloseClipboard()


# ------------------------------------------------------------------- config

def load_config(path=CONFIG_PATH):
    config = {"port": 8765, "token": "", "typing_method": "unicode",
              "commands": {}, "phone_commands": {}}
    try:
        saved = json.loads(Path(path).read_text(encoding="utf-8"))
        if isinstance(saved, dict):
            config.update(saved)
    except FileNotFoundError:
        pass
    except (OSError, ValueError) as error:
        log.warning("config.json could not be read (%s); using defaults", error)
    if not config["token"]:
        config["token"] = secrets.token_hex(16)
    if config["typing_method"] not in ("unicode", "paste"):
        config["typing_method"] = "unicode"
    return config


def save_config(config, path=CONFIG_PATH):
    try:
        Path(path).write_text(json.dumps(config, indent=2, ensure_ascii=False), encoding="utf-8")
    except OSError as error:
        log.warning("config.json could not be saved: %s", error)


def clean_actions(actions):
    """Returns a validated copy of an action list, or None if it is not valid."""
    if not isinstance(actions, list) or not 0 < len(actions) <= 20:
        return None
    cleaned = []
    for action in actions:
        if not isinstance(action, dict):
            return None
        if action.get("type") == "text" and isinstance(action.get("text"), str) \
                and len(action["text"]) <= MAX_TEXT:
            cleaned.append({"type": "text", "text": action["text"]})
        elif action.get("type") == "key" and isinstance(action.get("key"), str):
            try:
                key_events(action["key"])
            except ValueError:
                return None
            cleaned.append({"type": "key", "key": action["key"]})
        else:
            return None
    return cleaned


# ------------------------------------------------------------------ protocol

class Helper:
    """All helper state plus the handling of one message. No network code here,
    so the tests can drive it with plain strings and a fake typer."""

    def __init__(self, config, typer, save=lambda config: None):
        self.config = config
        self.typer = typer
        self.save = save
        self.paused = False
        self.clients = 0
        self.pair_code = None
        self.pair_expires = 0.0
        self.bad_codes = 0

    # Pairing ---------------------------------------------------------------

    def new_pair_code(self):
        self.pair_code = f"{secrets.randbelow(1_000_000):06d}"
        self.pair_expires = time.time() + CODE_LIFETIME_S
        self.bad_codes = 0
        return self.pair_code

    def _check_code(self, code):
        if not self.pair_code or time.time() > self.pair_expires:
            self.pair_code = None
            return False
        if hmac.compare_digest(str(code).replace(" ", ""), self.pair_code):
            self.pair_code = None  # a code works once
            return True
        self.bad_codes += 1
        if self.bad_codes >= MAX_BAD_CODES:
            self.pair_code = None
        return False

    # Commands --------------------------------------------------------------

    def actions_for(self, name):
        for source in (self.config.get("commands"), self.config.get("phone_commands"),
                       DEFAULT_COMMANDS):
            if isinstance(source, dict) and name in source:
                return clean_actions(source[name])
        return None

    def run_actions(self, actions):
        """Performs the actions. Returns "typed" or "blocked"."""
        for action in actions:
            if action["type"] == "text":
                ok = self.typer.type_text(action["text"], self.config["typing_method"])
            else:
                ok = self.typer.press(action["key"])
            if not ok:
                return "blocked"
        return "typed"

    # Messages --------------------------------------------------------------

    def handle(self, session, raw):
        """Handles one incoming message.

        `session` is a dict kept per connection; `session["authed"]` is set
        here. Returns (replies, close) where `close` asks for the connection
        to be dropped after the replies are sent.
        """
        try:
            message = json.loads(raw)
        except (ValueError, TypeError):
            return [{"type": "ack", "status": "bad_json"}], not session.get("authed")
        if not isinstance(message, dict):
            return [{"type": "ack", "status": "bad_json"}], not session.get("authed")
        kind = message.get("type")
        ref = message.get("id", message.get("seq"))

        def ack(status, **extra):
            return {"type": "ack", "ref": ref, "status": status, **extra}

        if not session.get("authed"):
            if kind == "hello" and isinstance(message.get("token"), str) and \
                    hmac.compare_digest(message["token"], self.config["token"]):
                session["authed"] = True
                return [ack("ok", version=VERSION, paused=self.paused)], False
            if kind == "pair" and self._check_code(message.get("code", "")):
                session["authed"] = True
                log.info("paired a new phone")
                return [{"type": "paired", "token": self.config["token"], "version": VERSION}], False
            status = "bad_code" if kind == "pair" else "bad_token"
            log.warning("rejected connection: %s", status)
            return [ack(status)], True

        if kind == "ping":
            return [{"type": "pong", "t": message.get("t")}], False

        if kind == "config":
            commands = message.get("commands")
            if not isinstance(commands, dict):
                return [ack("bad_config")], False
            cleaned = {}
            for name, actions in commands.items():
                good = clean_actions(actions)
                if good is None or not isinstance(name, str):
                    return [ack("bad_config")], False
                cleaned[name] = good
            self.config["phone_commands"] = cleaned
            self.save(self.config)
            log.info("config: %d command(s) from phone", len(cleaned))
            return [ack("ok")], False

        if kind in ("text", "key", "command"):
            if kind == "text":
                text = message.get("text")
                if not isinstance(text, str) or len(text) > MAX_TEXT:
                    return [ack("bad_text")], False
                actions = [{"type": "text", "text": text}]
                if message.get("enter") is True:
                    actions.append({"type": "key", "key": "Enter"})
                what = f"text {text!r}"
            elif kind == "key":
                actions = clean_actions([{"type": "key", "key": message.get("key")}])
                if actions is None:
                    return [ack("bad_key")], False
                what = f"key {message.get('key')}"
            else:
                name = message.get("name")
                actions = self.actions_for(name) if isinstance(name, str) else None
                if actions is None:
                    log.info("command %r: unknown", name)
                    return [ack("unknown_command")], False
                what = f"command {name} ({message.get('confidence')})"
            if self.paused:
                log.info("%s: ignored, Jarvis is paused", what)
                return [ack("paused")], False
            status = self.run_actions(actions)
            log.info("%s: %s", what, status)
            return [ack(status)], False

        if kind in ("audio_start", "audio_chunk", "audio_end"):
            # Voice mode (speech-to-text on the laptop) is Phase 2.
            return ([ack("audio_unsupported")] if kind != "audio_chunk" else []), False

        return [ack("unknown_type")], False


# ------------------------------------------------------------------- network

def is_local(address):
    """True for loopback and private (LAN, hotspot) addresses only."""
    try:
        ip = ipaddress.ip_address(address)
    except ValueError:
        return False
    if getattr(ip, "ipv4_mapped", None):
        ip = ip.ipv4_mapped
    return ip.is_loopback or ip.is_private or ip.is_link_local


def local_addresses():
    """This laptop's private IPv4 addresses, for the pairing screen."""
    found = []
    try:
        for info in socket.getaddrinfo(socket.gethostname(), None, socket.AF_INET):
            found.append(info[4][0])
    except OSError:
        pass
    try:  # the address used for outgoing traffic, without sending anything
        probe = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        probe.connect(("10.255.255.255", 1))
        found.insert(0, probe.getsockname()[0])
        probe.close()
    except OSError:
        pass
    unique = []
    for address in found:
        if address not in unique and is_local(address) and not address.startswith("127."):
            unique.append(address)
    return unique


async def serve(helper, stop):
    from websockets.asyncio.server import serve as ws_serve

    async def connection(ws):
        peer = ws.remote_address[0] if ws.remote_address else "?"
        if not is_local(peer):
            log.warning("refused non-local address %s", peer)
            await ws.close(1008, "local network only")
            return
        session = {"authed": False}
        helper.clients += 1
        log.info("connected: %s", peer)
        try:
            # The first message must arrive quickly and must authenticate.
            first = await asyncio.wait_for(ws.recv(), timeout=5)
            pending = [first]
            while True:
                for raw in pending:
                    # Typing can block briefly (paste waits), so keep it off the loop.
                    replies, close = await asyncio.to_thread(helper.handle, session, raw)
                    for reply in replies:
                        await ws.send(json.dumps(reply, ensure_ascii=False))
                    if close:
                        await ws.close(1008, "not authenticated")
                        return
                pending = [await ws.recv()]
        except asyncio.TimeoutError:
            await ws.close(1008, "no hello")
        except Exception as error:  # a dropped connection ends here
            if type(error).__name__ not in ("ConnectionClosedOK", "ConnectionClosedError"):
                log.warning("connection error from %s: %r", peer, error)
        finally:
            helper.clients -= 1
            log.info("disconnected: %s", peer)

    port = int(helper.config["port"])
    async with ws_serve(connection, "0.0.0.0", port, max_size=1_000_000):
        log.info("listening on port %d, addresses: %s", port, ", ".join(local_addresses()) or "none")
        await stop.wait()


# ---------------------------------------------------------------------- tray

def pairing_text(helper):
    code = helper.new_pair_code()
    addresses = local_addresses() or ["(no network found)"]
    return ("In the Jarvis phone app, enter:\n\n"
            f"Laptop address:  {'   or   '.join(addresses)}\n"
            f"Port:  {helper.config['port']}\n"
            f"Code:  {code[:3]} {code[3:]}\n\n"
            "The code works once and expires in 5 minutes.")


def message_box(text, title="Jarvis"):
    threading.Thread(
        target=lambda: ctypes.windll.user32.MessageBoxW(None, text, title, 0x40 | 0x40000),
        daemon=True).start()


def run_tray(helper, quit_all):
    import pystray
    from PIL import Image, ImageDraw

    image = Image.new("RGBA", (64, 64), (0, 0, 0, 0))
    draw = ImageDraw.Draw(image)
    draw.ellipse((4, 4, 60, 60), fill=(32, 96, 220, 255))
    draw.line((40, 16, 40, 40), fill="white", width=7)
    draw.arc((18, 26, 42, 50), 0, 180, fill="white", width=7)

    def set_method(method):
        def apply(icon, item):
            helper.config["typing_method"] = method
            helper.save(helper.config)
        return apply

    def toggle_pause(icon, item):
        helper.paused = not helper.paused
        log.info("paused" if helper.paused else "resumed")

    menu = pystray.Menu(
        pystray.MenuItem(
            lambda item: "Phone connected" if helper.clients else "Phone not connected",
            None, enabled=False),
        pystray.MenuItem("Pause Jarvis", toggle_pause, checked=lambda item: helper.paused),
        pystray.MenuItem("Typing method", pystray.Menu(
            pystray.MenuItem("Type Unicode", set_method("unicode"), radio=True,
                             checked=lambda item: helper.config["typing_method"] == "unicode"),
            pystray.MenuItem("Paste from clipboard", set_method("paste"), radio=True,
                             checked=lambda item: helper.config["typing_method"] == "paste"))),
        pystray.MenuItem("Pair a phone...", lambda icon, item: message_box(pairing_text(helper))),
        pystray.MenuItem("Open log", lambda icon, item: os.startfile(LOG_PATH)),
        pystray.MenuItem("Quit", lambda icon, item: (quit_all(), icon.stop())),
    )
    pystray.Icon("jarvis", image, "Jarvis helper", menu).run()


def main():
    logging.basicConfig(
        level=logging.INFO, format="%(asctime)s  %(message)s",
        handlers=[logging.FileHandler(LOG_PATH, encoding="utf-8"), logging.StreamHandler()])
    config = load_config()
    save_config(config)
    helper = Helper(config, Typer(), save_config)

    loop = asyncio.new_event_loop()
    stop = asyncio.Event()

    def run_server():
        asyncio.set_event_loop(loop)
        try:
            loop.run_until_complete(serve(helper, stop))
        except OSError as error:
            log.error("could not start the server: %s", error)
            os._exit(1)

    def quit_all():
        loop.call_soon_threadsafe(stop.set)

    server = threading.Thread(target=run_server, daemon=True)
    server.start()

    if "--no-tray" in sys.argv:
        print(pairing_text(helper))
        try:
            while server.is_alive():
                server.join(0.5)
        except KeyboardInterrupt:
            quit_all()
        return
    if "--pair" in sys.argv:  # show a pairing code right away, as well as the tray
        print(pairing_text(helper), flush=True)
    try:
        run_tray(helper, quit_all)
    except ImportError:
        log.error("pystray or pillow is missing; run with --no-tray or install them")
        quit_all()


if __name__ == "__main__":
    main()
