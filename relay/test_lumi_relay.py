"""Tests for lumi_relay (stdlib unittest). Telegram is a fake local HTTP server; the clock is injected."""
import base64
import http.client
import json
import os
import shutil
import tempfile
import threading
import time
import unittest
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import lumi_relay as lr

KEY = bytes(range(32))
KEY_B64 = "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8="
ME = 111


class FakeTelegram:
    """Records calls; getUpdates hands out queued updates; sendMessage can fail N times."""

    def __init__(self):
        self.calls = []
        self.updates = []
        self.fail_sends = 0
        self.next_id = 1000
        fake = self

        class H(BaseHTTPRequestHandler):
            def log_message(self, *a):
                pass

            def do_POST(self):
                body = json.loads(self.rfile.read(int(self.headers["Content-Length"])).decode())
                method = self.path.rsplit("/", 1)[-1]
                fake.calls.append((method, body))
                if method == "sendMessage" and fake.fail_sends > 0:
                    fake.fail_sends -= 1
                    fake.calls[-1] = ("sendMessage!failed", body)
                    self.send_response(502)
                    self.end_headers()
                    return
                if method == "getUpdates":
                    res = [u for u in fake.updates if u["update_id"] >= body.get("offset", 0)]
                elif method == "sendMessage":
                    fake.next_id += 1
                    res = {"message_id": fake.next_id}
                else:
                    res = True
                data = json.dumps({"ok": True, "result": res}).encode()
                self.send_response(200)
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)

        self.srv = ThreadingHTTPServer(("127.0.0.1", 0), H)
        threading.Thread(target=self.srv.serve_forever, daemon=True).start()
        self.base = "http://127.0.0.1:%d" % self.srv.server_address[1]

    def sends(self):
        return [b for m, b in self.calls if m == "sendMessage"]

    def message(self, uid, chat, text, kind="private", sender=None, reply_to=None, forwarded=False):
        m = {"message_id": uid + 500, "date": 1, "chat": {"id": chat, "type": kind}, "from": {"id": sender or chat},
             "text": text}
        if reply_to:
            m["reply_to_message"] = {"message_id": reply_to}
        if forwarded:
            m["forward_date"] = 1
        self.updates.append({"update_id": uid, "message": m})


class Clock:
    def __init__(self, t=1_700_000_000):
        self.t = t

    def __call__(self):
        return self.t


class RelayTest(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp()
        self.tg = FakeTelegram()
        self.clock = Clock()
        self.relay = self.make()

    def tearDown(self):
        self.tg.srv.shutdown()
        self.tg.srv.server_close()
        if getattr(self, "api", None):
            self.relay.stop_event.set()
            self.api.shutdown()
            self.api.server_close()
        shutil.rmtree(self.dir, ignore_errors=True)

    def make(self):
        cfg = lr.Config("1:secret", [ME], KEY, data_dir=self.dir, telegram_base=self.tg.base)
        return lr.Relay(cfg, clock=self.clock)

    def start_api(self):
        self.api = self.relay.make_server(bind="127.0.0.1", port=0)
        threading.Thread(target=self.api.serve_forever, daemon=True).start()
        return "http://127.0.0.1:%d" % self.api.server_address[1]

    def call(self, base, method, path, body=b"", ts=None, key=KEY, sig=None):
        ts = self.clock.t if ts is None else ts
        req = urllib.request.Request(base + path, data=body if method != "GET" else None, method=method)
        req.add_header("X-Lumi-Time", str(ts))
        req.add_header("X-Lumi-Sig", sig or lr.sign(key, method, path, ts, body))
        try:
            with urllib.request.urlopen(req, timeout=10) as r:
                return r.status, json.loads(r.read().decode())
        except urllib.error.HTTPError as e:
            return e.code, None

    # ----- signing -----

    def test_shared_vector_matches_swift(self):
        # The same vector is in Lumi's RelayChecks (Swift).
        self.assertEqual(base64.b64decode(KEY_B64), KEY)
        self.assertEqual(lr.sign(KEY, "PUT", "/v1/schedule", 1700000000, b'[{"key":"k"}]'),
                         "SWt5ASAE38V9c/sv0mIvzqa6KZMR0phQulrJJkikfkE=")
        self.assertEqual(lr.sign(KEY, "GET", "/v1/inbox?wait=25", 1700000000, b""),
                         "sms3FNNCtYvIURyUl44dMMd+9Z6/4QZGFDGkYicDZh0=")

    def test_hmac_ok_bad_skew_and_replay(self):
        base = self.start_api()
        self.assertEqual(self.call(base, "POST", "/v1/heartbeat")[0], 200)
        self.assertEqual(self.call(base, "POST", "/v1/heartbeat", key=b"x" * 32)[0], 401, "wrong key")
        self.assertEqual(self.call(base, "POST", "/v1/heartbeat", sig="bm9wZQ==")[0], 401, "bad signature")
        self.assertEqual(self.call(base, "POST", "/v1/heartbeat", ts=self.clock.t - 301)[0], 401, "skew past")
        self.assertEqual(self.call(base, "POST", "/v1/heartbeat", ts=self.clock.t + 301)[0], 401, "skew future")
        self.assertEqual(self.call(base, "POST", "/v1/heartbeat", ts=self.clock.t - 299)[0], 200, "inside skew")
        # Replay: exact same request (same time, same signature) a second time.
        ts = self.clock.t - 10
        self.assertEqual(self.call(base, "POST", "/v1/heartbeat", ts=ts)[0], 200)
        self.assertEqual(self.call(base, "POST", "/v1/heartbeat", ts=ts)[0], 401, "replay")
        # Body is signed: tampering fails.
        sig = lr.sign(KEY, "PUT", "/v1/schedule", self.clock.t, b"[]")
        self.assertEqual(self.call(base, "PUT", "/v1/schedule", body=b'[{"x":1}]', sig=sig)[0], 401)
        # Health needs no auth and returns no data.
        with urllib.request.urlopen(base + "/v1/health", timeout=5) as r:
            self.assertEqual(json.loads(r.read().decode()), {"ok": True, "version": lr.VERSION})

    def test_body_limit(self):
        base = self.start_api()
        # Only the header claims a big body: the relay must refuse before reading or checking anything.
        conn = http.client.HTTPConnection("127.0.0.1", self.api.server_address[1], timeout=5)
        conn.putrequest("PUT", "/v1/schedule")
        conn.putheader("Content-Length", str(lr.MAX_BODY + 1))
        conn.endheaders()
        self.assertEqual(conn.getresponse().status, 413)
        conn.close()
        ok = b"[" + b" " * (lr.MAX_BODY - 10) + b"]"
        self.assertEqual(self.call(base, "PUT", "/v1/schedule", body=ok)[0], 200)

    # ----- schedule -----

    def test_schedule_fires_once_and_only_to_allowed(self):
        t = self.clock.t
        r = self.relay.put_schedule([{"key": "cal|e1|2026-10-12T08:10", "fire_at": t + 5, "chat_ids": [ME, 999],
                                      "text": "In 15 Min: Termin"}])
        self.assertEqual(r["count"], 1)
        self.relay.tick()
        self.assertEqual(self.tg.sends(), [], "not yet")
        self.clock.t += 5
        self.relay.tick()
        self.relay.tick()
        self.clock.t += 60
        self.relay.tick()
        self.assertEqual([(s["chat_id"], s["text"]) for s in self.tg.sends()], [(ME, "In 15 Min: Termin")])
        self.assertEqual(self.relay.heartbeat()["sent"], ["cal|e1|2026-10-12T08:10"])
        # Lumi pushes the same item again: still not sent twice.
        self.relay.put_schedule([{"key": "cal|e1|2026-10-12T08:10", "fire_at": t + 5, "chat_ids": [ME], "text": "x"}])
        self.relay.tick()
        self.assertEqual(len(self.tg.sends()), 1)

    def test_retry_with_backoff_max_three(self):
        self.tg.fail_sends = 1
        self.relay.put_schedule([{"key": "k1", "fire_at": self.clock.t, "chat_ids": [ME], "text": "A"}])
        self.relay.tick()
        self.assertEqual(len(self.tg.sends()), 0)
        self.relay.tick()
        self.assertEqual(len(self.tg.calls), 1, "waits for backoff")
        self.clock.t += lr.RETRY_DELAYS[0]
        self.relay.tick()
        self.assertEqual([s["text"] for s in self.tg.sends()], ["A"])
        # Always failing: gives up after 3 tries.
        self.tg.fail_sends = 10
        self.relay.put_schedule([{"key": "k2", "fire_at": self.clock.t, "chat_ids": [ME], "text": "B"}])
        for _ in range(6):
            self.relay.tick()
            self.clock.t += 120
        self.assertEqual(sum(1 for m, b in self.tg.calls if m.startswith("sendMessage") and b["text"] == "B"), 3)

    def test_stale_reminder_is_dropped(self):
        self.relay.put_schedule([{"key": "old", "fire_at": self.clock.t - 3600, "chat_ids": [ME], "text": "late"}])
        self.relay.tick()
        self.assertEqual(self.tg.sends(), [])

    def test_snooze_handled_locally(self):
        self.relay.put_schedule([{"key": "cal|e1|x", "fire_at": self.clock.t, "chat_ids": [ME],
                                  "text": "In 15 Min: Kundentermin · 08:10"}])
        self.relay.tick()
        reminder_id = self.tg.next_id
        self.tg.message(1, ME, "nochmal in 10 Min", reply_to=reminder_id)
        self.relay.poll_once(timeout=0)
        self.assertEqual(self.tg.sends()[-1]["text"], "Okay, ich erinnere dich in 10 Min nochmal.")
        self.assertEqual(self.relay.inbox(0), [], "not queued for Lumi")
        self.clock.t += 9 * 60
        self.relay.tick()
        self.assertEqual(len(self.tg.sends()), 2)
        self.clock.t += 60
        self.relay.tick()
        self.assertEqual(self.tg.sends()[-1]["text"], "Nochmal zur Erinnerung: Kundentermin · 08:10")
        self.relay.tick()
        self.assertEqual(len(self.tg.sends()), 3, "snooze fires once")
        # Lumi's next full schedule replacement keeps nothing double.
        self.relay.put_schedule([])
        self.relay.tick()
        self.assertEqual(len(self.tg.sends()), 3)
        # Just "später" = 10 min; a reply to a reminder is marked for Lumi with reply_to_key otherwise.
        self.assertEqual(lr.snooze_minutes("später"), 10)
        self.assertEqual(lr.snooze_minutes("in 5 min erinnern"), 5)
        self.assertIsNone(lr.snooze_minutes("erinner mich in 10 Min an Peter"))
        self.tg.message(2, ME, "danke!", reply_to=reminder_id)
        self.relay.poll_once(timeout=0)
        self.assertEqual(self.relay.inbox(0)[0]["reply_to_key"], "cal|e1|x")

    def test_unknown_chat_and_groups_ignored(self):
        self.relay.heartbeat()
        self.tg.message(1, 999, "hallo")
        self.tg.message(2, -5, "gruppe", kind="group", sender=ME)
        self.tg.message(3, ME, "fremd", sender=999)
        self.relay.poll_once(timeout=0)
        self.assertEqual(self.relay.inbox(0), [])
        self.assertEqual(self.tg.sends(), [], "strangers never get an answer")
        self.assertEqual(self.relay.state["last_update_id"], 3, "but they are confirmed")

    def test_offline_auto_reply_rate_limited(self):
        self.tg.message(1, ME, "eins")
        self.relay.poll_once(timeout=0)
        self.assertEqual([s["text"] for s in self.tg.sends()], [lr.OFFLINE_TEXT])
        self.clock.t += 600
        self.tg.message(2, ME, "zwei")
        self.relay.poll_once(timeout=0)
        self.assertEqual(len(self.tg.sends()), 1, "once per 30 min")
        self.clock.t += 1200
        self.tg.message(3, ME, "drei")
        self.relay.poll_once(timeout=0)
        self.assertEqual(len(self.tg.sends()), 2, "again after 30 min")
        self.relay.heartbeat()
        self.clock.t += 3600
        self.relay.heartbeat()  # Lumi is awake again
        self.tg.message(4, ME, "vier")
        self.relay.poll_once(timeout=0)
        self.assertEqual(len(self.tg.sends()), 2, "Lumi awake: no auto-reply")
        self.assertEqual([m["text"] for m in self.relay.inbox(0)], ["eins", "zwei", "drei", "vier"])

    def test_inbox_cap(self):
        self.relay.heartbeat()
        for i in range(1, lr.INBOX_CAP + 6):
            self.tg.message(i, ME, "m%d" % i)
        self.relay.poll_once(timeout=0)
        box = self.relay.inbox(0)
        self.assertEqual(len(box), lr.INBOX_CAP)
        self.assertEqual(box[0]["text"], "m6", "oldest dropped")

    def test_inbox_long_poll_and_ack(self):
        base = self.start_api()
        out = {}

        def pull():
            out["r"] = self.call(base, "GET", "/v1/inbox?wait=5")

        th = threading.Thread(target=pull)
        started = time.monotonic()
        th.start()
        time.sleep(0.3)
        self.assertTrue(th.is_alive(), "long-poll waits")
        self.tg.message(7, ME, "hallo", forwarded=True)
        self.relay.poll_once(timeout=0)
        th.join(5)
        self.assertLess(time.monotonic() - started, 4)
        status, msgs = out["r"]
        self.assertEqual(status, 200)
        self.assertEqual(len(msgs), 1)
        m = msgs[0]
        self.assertEqual((m["update_id"], m["chat_id"], m["message_id"], m["text"], m["forwarded"], m["reply_to_key"]),
                         (7, ME, 507, "hallo", True, None))
        self.assertEqual(self.call(base, "POST", "/v1/inbox/ack", body=b'{"up_to": 7}')[0], 200)
        self.clock.t += 1  # new timestamp, so the next GET is not a replay
        status, msgs = self.call(base, "GET", "/v1/inbox?wait=0")
        self.assertEqual((status, msgs), (200, []))

    def test_persistence_across_restart(self):
        self.relay.put_schedule([{"key": "a", "fire_at": self.clock.t, "chat_ids": [ME], "text": "A"},
                                 {"key": "b", "fire_at": self.clock.t + 100, "chat_ids": [ME], "text": "B"}])
        self.relay.tick()
        self.relay.heartbeat()
        self.tg.message(1, ME, "behalten")
        self.relay.poll_once(timeout=0)
        again = self.make()
        again.tick()
        self.assertEqual(len(self.tg.sends()), 1, "a not sent twice after restart")
        self.assertEqual([m["text"] for m in again.inbox(0)], ["behalten"])
        self.assertEqual(again.state["last_update_id"], 1)
        self.clock.t += 100
        again.tick()
        self.assertEqual([s["text"] for s in self.tg.sends()], ["A", "B"], "schedule survived")
        self.assertFalse(os.path.exists(os.path.join(self.dir, "state.json.tmp")), "atomic write leaves no temp")
        # Sent keys are pruned after 2 days.
        self.clock.t += lr.SENT_KEEP + 1
        again.tick()
        self.assertEqual(again.state["sent"], {})

    def test_config_from_env_and_files(self):
        path = os.path.join(self.dir, "key")
        with open(path, "w") as f:
            f.write(KEY_B64 + "\n")
        cfg = lr.Config.from_env({"TELEGRAM_BOT_TOKEN": "1:x", "ALLOWED_CHAT_IDS": "111, 222", "RELAY_KEY_FILE": path})
        self.assertEqual((cfg.key, cfg.allowed, cfg.port), (KEY, {111, 222}, 8740))
        with self.assertRaises(ValueError):
            lr.Config.from_env({"TELEGRAM_BOT_TOKEN": "1:x", "ALLOWED_CHAT_IDS": "1", "RELAY_KEY": "c2hvcnQ="})


if __name__ == "__main__":
    unittest.main()
