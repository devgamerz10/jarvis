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
        self.assertEqual(replies[0], {"type": "paired", "token": "secret-token", "version": 1})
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

    def test_audio_is_answered_as_unsupported_and_out_of_order_chunks_are_harmless(self):
        helper, typer = make()
        session = authed(helper)
        self.assertEqual(send(helper, session, {"type": "audio_chunk", "seq": 9, "b64": "AA=="}), ([], False))
        replies, _ = send(helper, session, {"type": "audio_start", "rate": 16000})
        self.assertEqual(replies[0]["status"], "audio_unsupported")
        self.assertEqual(typer.calls, [])

    def test_ping(self):
        helper, _ = make()
        replies, _ = send(helper, authed(helper), {"type": "ping", "t": 123})
        self.assertEqual(replies, [{"type": "pong", "t": 123}])


class Network(unittest.TestCase):
    def test_only_local_addresses_are_allowed(self):
        for good in ("127.0.0.1", "192.168.1.20", "10.0.0.5", "172.20.10.2", "::1", "::ffff:192.168.1.9"):
            self.assertTrue(jh.is_local(good), good)
        for bad in ("8.8.8.8", "1.1.1.1", "2001:4860:4860::8888", "not-an-ip", ""):
            self.assertFalse(jh.is_local(bad), bad)


if __name__ == "__main__":
    unittest.main()
