import base64
"""Tests for the Windows helper's protocol and key-event logic.

They use a fake typer, so nothing is typed and they also run on Linux.
Run from the repo root:  python -m unittest discover tests
"""

import json
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "windows"))
import jarvis_helper as jh  # noqa: E402


class FakeTyper:
    def __init__(self, ok=True):
        self.calls = []
        self.ok = ok

    def type_text(self, text, method="unicode"):
        self.calls.append(("text", text, method))
        return self.ok

    def press(self, combo):
        self.calls.append(("key", combo))
        return self.ok


def make(ok=True):
    config = {"port": 8765, "token": "secret-token", "typing_method": "unicode",
              "commands": {}, "phone_commands": {}}
    typer = FakeTyper(ok)
    return jh.Helper(config, typer), typer


def send(helper, session, message):
    raw = message if isinstance(message, str) else json.dumps(message)
    return helper.handle(session, raw)


def authed(helper):
    session = {}
    send(helper, session, {"type": "hello", "token": "secret-token", "version": 1})
    assert session["authed"]
    return session


class KeyEvents(unittest.TestCase):
    def test_gujarati_text_is_sent_as_unicode_units(self):
        events = jh.text_events("નમ")
        self.assertEqual(events, [
            (0, 0x0AA8, jh.KEYEVENTF_UNICODE),
            (0, 0x0AA8, jh.KEYEVENTF_UNICODE | jh.KEYEVENTF_KEYUP),
            (0, 0x0AAE, jh.KEYEVENTF_UNICODE),
            (0, 0x0AAE, jh.KEYEVENTF_UNICODE | jh.KEYEVENTF_KEYUP),
        ])

    def test_devanagari_text(self):
        self.assertEqual(jh.text_events("न")[0], (0, 0x0928, jh.KEYEVENTF_UNICODE))

    def test_character_outside_basic_plane_becomes_surrogate_pair(self):
        units = [scan for _, scan, flags in jh.text_events("😀") if not flags & jh.KEYEVENTF_KEYUP]
        self.assertEqual(units, [0xD83D, 0xDE00])

    def test_newline_becomes_enter_and_carriage_return_is_dropped(self):
        self.assertEqual(jh.text_events("\r\n"), jh.key_events("Enter"))

    def test_named_key(self):
        self.assertEqual(jh.key_events("Esc"), [(0x1B, 0, 0), (0x1B, 0, jh.KEYEVENTF_KEYUP)])

    def test_combination_presses_modifier_around_key(self):
        self.assertEqual(jh.key_events("Ctrl+C"), [
            (0x11, 0, 0), (0x43, 0, 0),
            (0x43, 0, jh.KEYEVENTF_KEYUP), (0x11, 0, jh.KEYEVENTF_KEYUP)])

    def test_unknown_key_raises(self):
        for bad in ("", "Hyper+X", "NoSuchKey", "+"):
            with self.assertRaises(ValueError):
                jh.key_events(bad)


class Auth(unittest.TestCase):
    def test_wrong_token_is_rejected_and_closed(self):
        helper, typer = make()
        session = {}
        replies, close = send(helper, session, {"type": "hello", "token": "nope"})
        self.assertEqual(replies[0]["status"], "bad_token")
        self.assertTrue(close)
        self.assertFalse(session.get("authed"))

    def test_nothing_is_typed_before_hello(self):
        helper, typer = make()
        replies, close = send(helper, {}, {"type": "text", "text": "hi"})
        self.assertTrue(close)
        self.assertEqual(typer.calls, [])

    def test_missing_token_is_rejected(self):
        helper, _ = make()
        _, close = send(helper, {}, {"type": "hello"})
        self.assertTrue(close)

    def test_good_token_is_accepted(self):
        helper, _ = make()
        session = {}
        replies, close = send(helper, session, {"type": "hello", "token": "secret-token"})
        self.assertEqual(replies[0]["status"], "ok")
        self.assertFalse(close)

    def test_pairing_code_returns_token_once(self):
        helper, _ = make()
        code = helper.new_pair_code()
        replies, close = send(helper, {}, {"type": "pair", "code": code})
        self.assertEqual(replies[0], {"type": "paired", "token": "secret-token", "version": 1, "stt": []})
        self.assertFalse(close)
        replies, close = send(helper, {}, {"type": "pair", "code": code})
        self.assertEqual(replies[0]["status"], "bad_code")
        self.assertTrue(close)

    def test_pairing_without_a_shown_code_fails(self):
        helper, _ = make()
        replies, close = send(helper, {}, {"type": "pair", "code": ""})
        self.assertEqual(replies[0]["status"], "bad_code")
        self.assertTrue(close)

    def test_code_is_dropped_after_too_many_wrong_guesses(self):
        helper, _ = make()
        code = helper.new_pair_code()
        wrong = "000000" if code != "000000" else "111111"
        for _ in range(jh.MAX_BAD_CODES):
            send(helper, {}, {"type": "pair", "code": wrong})
        replies, _ = send(helper, {}, {"type": "pair", "code": code})
        self.assertEqual(replies[0]["status"], "bad_code")

    def test_expired_code_fails(self):
        helper, _ = make()
        code = helper.new_pair_code()
        helper.pair_expires = 0
        replies, _ = send(helper, {}, {"type": "pair", "code": code})
        self.assertEqual(replies[0]["status"], "bad_code")


class Messages(unittest.TestCase):
    def test_gujarati_text_is_typed(self):
        helper, typer = make()
        replies, _ = send(helper, authed(helper),
                          {"type": "text", "id": 7, "text": "નમસ્તે, આ ફાઇલ ઠીક કર", "lang": "gu"})
        self.assertEqual(typer.calls, [("text", "નમસ્તે, આ ફાઇલ ઠીક કર", "unicode")])
        self.assertEqual(replies[0], {"type": "ack", "ref": 7, "status": "typed"})

    def test_text_with_enter(self):
        helper, typer = make()
        send(helper, authed(helper), {"type": "text", "text": "ok", "enter": True})
        self.assertEqual(typer.calls, [("text", "ok", "unicode"), ("key", "Enter")])

    def test_paste_method_is_passed_to_typer(self):
        helper, typer = make()
        helper.config["typing_method"] = "paste"
        send(helper, authed(helper), {"type": "text", "text": "ok"})
        self.assertEqual(typer.calls, [("text", "ok", "paste")])

    def test_key(self):
        helper, typer = make()
        replies, _ = send(helper, authed(helper), {"type": "key", "key": "Esc"})
        self.assertEqual(typer.calls, [("key", "Esc")])
        self.assertEqual(replies[0]["status"], "typed")

    def test_bad_key_is_refused(self):
        helper, typer = make()
        for bad in ({"type": "key", "key": "Win+R+Q"}, {"type": "key"}, {"type": "key", "key": 5}):
            replies, close = send(helper, authed(helper), bad)
            self.assertEqual(replies[0]["status"], "bad_key")
            self.assertFalse(close)
        self.assertEqual(typer.calls, [])

    def test_default_commands(self):
        helper, typer = make()
        session = authed(helper)
        send(helper, session, {"type": "command", "name": "haan", "confidence": 0.82})
        send(helper, session, {"type": "command", "name": "stop"})
        send(helper, session, {"type": "command", "name": "aage"})
        self.assertEqual(typer.calls, [
            ("text", "y", "unicode"), ("key", "Enter"),
            ("key", "Esc"),
            ("text", "continue with the next step", "unicode"), ("key", "Enter")])

    def test_unknown_command_types_nothing(self):
        helper, typer = make()
        replies, _ = send(helper, authed(helper), {"type": "command", "name": "dance"})
        self.assertEqual(replies[0]["status"], "unknown_command")
        self.assertEqual(typer.calls, [])

    def test_phone_config_replaces_default_and_local_override_wins(self):
        helper, typer = make()
        session = authed(helper)
        replies, _ = send(helper, session, {"type": "config", "commands": {
            "haan": [{"type": "text", "text": "yes"}],
            "stop": [{"type": "key", "key": "Ctrl+C"}]}})
        self.assertEqual(replies[0]["status"], "ok")
        helper.config["commands"] = {"stop": [{"type": "key", "key": "Esc"}]}
        send(helper, session, {"type": "command", "name": "haan"})
        send(helper, session, {"type": "command", "name": "stop"})
        self.assertEqual(typer.calls, [("text", "yes", "unicode"), ("key", "Esc")])

    def test_bad_config_is_refused_whole(self):
        helper, _ = make()
        session = authed(helper)
        for bad in ({"type": "config"},
                    {"type": "config", "commands": {"x": [{"type": "run", "cmd": "calc"}]}},
                    {"type": "config", "commands": {"x": [{"type": "key", "key": "Bogus"}]}},
                    {"type": "config", "commands": {"x": []}}):
            replies, _ = send(helper, session, bad)
            self.assertEqual(replies[0]["status"], "bad_config")
        self.assertEqual(helper.config["phone_commands"], {})

    def test_paused_types_nothing(self):
        helper, typer = make()
        helper.paused = True
        session = authed(helper)
        for message in ({"type": "text", "text": "x"}, {"type": "key", "key": "Enter"},
                        {"type": "command", "name": "haan"}):
            replies, _ = send(helper, session, message)
            self.assertEqual(replies[0]["status"], "paused")
        self.assertEqual(typer.calls, [])

    def test_blocked_input_is_reported(self):
        helper, _ = make(ok=False)
        replies, _ = send(helper, authed(helper), {"type": "text", "text": "x"})
        self.assertEqual(replies[0]["status"], "blocked")

    def test_malformed_json_keeps_an_authed_connection_open(self):
        helper, typer = make()
        session = authed(helper)
        for raw in ("{not json", "[1,2]", '"text"', ""):
            replies, close = send(helper, session, raw)
            self.assertEqual(replies[0]["status"], "bad_json")
            self.assertFalse(close)
        self.assertEqual(typer.calls, [])

    def test_malformed_json_before_hello_closes(self):
        helper, _ = make()
        _, close = send(helper, {}, "{not json")
        self.assertTrue(close)

    def test_unknown_type_and_unknown_fields(self):
        helper, typer = make()
        session = authed(helper)
        replies, close = send(helper, session, {"type": "teleport"})
        self.assertEqual(replies[0]["status"], "unknown_type")
        self.assertFalse(close)
        send(helper, session, {"type": "text", "text": "a", "future_field": [1, 2]})
        self.assertEqual(typer.calls, [("text", "a", "unicode")])

    def test_wrong_text_types_and_oversize_are_refused(self):
        helper, typer = make()
        session = authed(helper)
        for bad in ({"type": "text"}, {"type": "text", "text": 5},
                    {"type": "text", "text": "x" * (jh.MAX_TEXT + 1)}):
            replies, _ = send(helper, session, bad)
            self.assertEqual(replies[0]["status"], "bad_text")
        self.assertEqual(typer.calls, [])

    def test_ping(self):
        helper, _ = make()
        replies, _ = send(helper, authed(helper), {"type": "ping", "t": 123})
        self.assertEqual(replies, [{"type": "pong", "t": 123}])


class FakeSpeech:
    langs = ["gu", "hi", "en"]
    status = "ready"

    def __init__(self, text="આ ફાઇલ ઠીક કર"):
        self.text = text
        self.heard = []

    def transcribe(self, pcm, lang):
        if lang not in self.langs:
            raise RuntimeError("no model")
        self.heard.append((pcm, lang))
        return self.text, 0.2


def speak(helper, session, pcm=b"\x01\x00" * 800, lang="gu", **end):
    send(helper, session, {"type": "audio_start", "rate": 16000, "channels": 1,
                           "format": "s16le", "lang": lang})
    half = len(pcm) // 2
    for seq, part in enumerate((pcm[:half], pcm[half:])):
        send(helper, session, {"type": "audio_chunk", "seq": seq,
                               "b64": base64.b64encode(part).decode()})
    replies, _ = send(helper, session, {"type": "audio_end", "id": 7, **end})
    return replies[0]


class Voice(unittest.TestCase):
    def make(self, text="આ ફાઇલ ઠીક કર"):
        helper, typer = make()
        helper.speech = FakeSpeech(text)
        helper.config["voice_phrases"] = {"jarvis send": "send"}
        return helper, typer, authed(helper)

    def test_recording_is_joined_transcribed_and_typed(self):
        helper, typer, session = self.make()
        reply = speak(helper, session, pcm=b"\x01\x00\x02\x00" * 400)
        self.assertEqual(helper.speech.heard, [(b"\x01\x00\x02\x00" * 400, "gu")])
        self.assertEqual(typer.calls, [("text", "આ ફાઇલ ઠીક કર ", "unicode")])
        self.assertEqual((reply["type"], reply["status"], reply["text"], reply["ref"]),
                         ("transcript", "typed", "આ ફાઇલ ઠીક કર", 7))

    def test_enter_is_pressed_when_asked(self):
        helper, typer, session = self.make("run the tests")
        speak(helper, session, lang="en", enter=True)
        self.assertEqual(typer.calls[-1], ("key", "Enter"))

    def test_spoken_command_phrase_runs_the_command(self):
        helper, typer, session = self.make("Jarvis, send.")
        reply = speak(helper, session, lang="en")
        self.assertEqual(typer.calls, [("key", "Enter")])
        self.assertEqual(reply["command"], "send")

    def test_silence_types_nothing(self):
        helper, typer, session = self.make("  ")
        self.assertEqual(speak(helper, session)["status"], "empty")
        self.assertEqual(typer.calls, [])

    def test_paused_types_nothing_and_does_not_transcribe(self):
        helper, typer, session = self.make()
        helper.paused = True
        self.assertEqual(speak(helper, session)["status"], "paused")
        self.assertEqual((typer.calls, helper.speech.heard), ([], []))

    def test_no_speech_program(self):
        helper, typer, session = self.make()
        helper.speech = None
        self.assertEqual(speak(helper, session)["status"], "stt_unavailable")
        self.assertEqual(typer.calls, [])

    def test_stray_chunk_bad_base64_and_end_without_start_are_harmless(self):
        helper, typer, session = self.make()
        self.assertEqual(send(helper, session, {"type": "audio_chunk", "seq": 9, "b64": "AA=="}), ([], False))
        replies, _ = send(helper, session, {"type": "audio_end"})
        self.assertEqual(replies[0]["status"], "no_audio")
        send(helper, session, {"type": "audio_start", "lang": "gu"})
        send(helper, session, {"type": "audio_chunk", "seq": 0, "b64": "not base64!"})
        send(helper, session, {"type": "audio_chunk", "seq": 1, "b64": 5})
        replies, _ = send(helper, session, {"type": "audio_end"})
        self.assertEqual(helper.speech.heard, [(b"", "gu")])

    def test_wrong_format_or_language_is_refused(self):
        helper, typer, session = self.make()
        for bad in ({"rate": 8000}, {"lang": "fr"}, {"format": "f32"}, {"channels": 2}):
            replies, _ = send(helper, session, {"type": "audio_start", **bad})
            self.assertEqual(replies[0]["status"], "bad_audio", bad)

    def test_recording_is_capped(self):
        helper, typer, session = self.make()
        send(helper, session, {"type": "audio_start", "lang": "gu"})
        chunk = base64.b64encode(b"\x00" * 600_000).decode()
        for seq in range(8):
            send(helper, session, {"type": "audio_chunk", "seq": seq, "b64": chunk})
        send(helper, session, {"type": "audio_end"})
        self.assertEqual(len(helper.speech.heard[0][0]), jh.MAX_AUDIO_BYTES)

    def test_hello_lists_speech_languages(self):
        helper, typer = make()
        helper.speech = FakeSpeech()
        replies, _ = send(helper, {}, {"type": "hello", "token": "secret-token"})
        self.assertEqual(replies[0]["stt"], ["gu", "hi", "en"])


class Recordings(unittest.TestCase):
    def test_recording_is_saved_under_its_id_and_bad_ids_are_refused(self):
        import tempfile
        from pathlib import Path
        helper, _ = make()
        session = authed(helper)
        with tempfile.TemporaryDirectory() as folder:
            old, jh.RECORDINGS = jh.RECORDINGS, Path(folder) / "recordings"
            try:
                good = {"id": "6F9619FF-8B86-D011-B42D-00C04FC964FF", "word": "aage", "samples": []}
                replies, _ = send(helper, session, {"type": "recording", "id": 1, "recording": good})
                self.assertEqual(replies[0]["status"], "saved")
                saved = jh.RECORDINGS / "6f9619ff-8b86-d011-b42d-00c04fc964ff.json"
                self.assertEqual(json.loads(saved.read_text(encoding="utf-8"))["word"], "aage")
                for bad in ({"id": "../../evil"}, {"id": 5}, {}, "text", None):
                    replies, _ = send(helper, session, {"type": "recording", "recording": bad})
                    self.assertEqual(replies[0]["status"], "bad_recording", bad)
                self.assertEqual(len(list(jh.RECORDINGS.iterdir())), 1)
            finally:
                jh.RECORDINGS = old


class Network(unittest.TestCase):
    def test_only_local_addresses_are_allowed(self):
        for good in ("127.0.0.1", "192.168.1.20", "10.0.0.5", "172.20.10.2", "::1", "::ffff:192.168.1.9"):
            self.assertTrue(jh.is_local(good), good)
        for bad in ("8.8.8.8", "1.1.1.1", "2001:4860:4860::8888", "not-an-ip", ""):
            self.assertFalse(jh.is_local(bad), bad)


if __name__ == "__main__":
    unittest.main()
