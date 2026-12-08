"""Tests for lumi_relay (stdlib unittest). Telegram is a fake local HTTP server; the clock is injected."""
import base64
import hashlib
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
            try:
                return e.code, json.loads(e.read().decode() or "null")
            except ValueError:
                return e.code, None

    # ----- signing -----

    def test_shared_vector_matches_swift(self):
        # The same vector is in Lumi's RelayChecks (Swift).
        self.assertEqual(base64.b64decode(KEY_B64), KEY)
        self.assertEqual(lr.sign(KEY, "PUT", "/v1/schedule", 1700000000, b'[{"key":"k"}]'),
                         "SWt5ASAE38V9c/sv0mIvzqa6KZMR0phQulrJJkikfkE=")
        self.assertEqual(lr.sign(KEY, "GET", "/v1/inbox?wait=25", 1700000000, b""),
                         "sms3FNNCtYvIURyUl44dMMd+9Z6/4QZGFDGkYicDZh0=")

    def test_unauthorized_says_why(self):
        base = self.start_api()
        status, body = self.call(base, "POST", "/v1/heartbeat", key=b"x" * 32)
        self.assertEqual((status, body["reason"]), (401, "key"))
        self.assertEqual(body["key_id"], hashlib.sha256(KEY).hexdigest()[:8], "server key id, not the key")
        self.assertNotIn(KEY_B64, json.dumps(body))
        status, body = self.call(base, "POST", "/v1/heartbeat", ts=self.clock.t - 400)
        self.assertEqual((status, body["reason"], body["server_time"]), (401, "clock", int(self.clock.t)))
        self.assertEqual(self.call(base, "POST", "/v1/heartbeat", sig="!!")[1]["reason"], "bad")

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



class FakeOpenRouter:
    """Queued replies: a message dict, or an int = HTTP error status. Records each request body and auth header."""

    def __init__(self):
        self.replies = []
        self.requests = []
        fake = self

        class H(BaseHTTPRequestHandler):
            def log_message(self, *a):
                pass

            def do_POST(self):
                body = json.loads(self.rfile.read(int(self.headers["Content-Length"])).decode())
                fake.requests.append((self.path, self.headers.get("Authorization"), body))
                r = fake.replies.pop(0) if fake.replies else {"role": "assistant", "content": "Okay."}
                if isinstance(r, int):
                    self.send_response(r)
                    self.end_headers()
                    return
                data = json.dumps({"choices": [{"message": r}]}).encode()
                self.send_response(200)
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)

        self.srv = ThreadingHTTPServer(("127.0.0.1", 0), H)
        threading.Thread(target=self.srv.serve_forever, daemon=True).start()
        self.base = "http://127.0.0.1:%d/api/v1" % self.srv.server_address[1]


def call(name, args, cid="c1"):
    return {"role": "assistant", "content": None,
            "tool_calls": [{"id": cid, "type": "function", "function": {"name": name, "arguments": json.dumps(args)}}]}


def say(text):
    return {"role": "assistant", "content": text}


ORKEY = "sk-or-test-geheim"


class AssistantTest(RelayTest):
    """Lumi unterwegs: the relay answers itself while Lumi is stale.
    Inherits every RelayTest case too: with a key but no snapshot, everything behaves as before."""

    def setUp(self):
        self.ai = FakeOpenRouter()
        super().setUp()

    def tearDown(self):
        self.ai.srv.shutdown()
        self.ai.srv.server_close()
        super().tearDown()

    def make(self, key=ORKEY, daily=60):
        cfg = lr.Config("1:secret", [ME], KEY, data_dir=self.dir, telegram_base=self.tg.base, openrouter_key=key,
                        openrouter_base=self.ai.base, daily_calls=daily)
        return lr.Relay(cfg, clock=self.clock)

    def local(self, seconds):
        return self.relay._local(self.clock.t + seconds)

    def snap(self, **kw):
        s = {"enabled": True, "access": "confirmOnMac", "model": "",
             "tasks": [{"id": "t1", "title": "Steuer", "due": None, "status": "open"}],
             "events": [{"id": "e1", "title": "Zahnarzt", "start": self.local(86400), "end": self.local(86400 + 3600),
                         "allDay": False}],
             "work_hours": "Mo–Fr 08:00–17:00", "free_days": [], "persona": "Du antwortest direkt und knapp.",
             "chat": [{"role": "user", "text": "Hallo Lumi"}, {"role": "assistant", "text": "Hallo!"}]}
        s.update(kw)
        self.relay.put_snapshot(s)

    def msg(self, uid, text):
        self.tg.message(uid, ME, text)
        self.relay.poll_once(timeout=0)

    def ops(self, kind=None):
        return [o for o in self.relay.journal_list()["ops"] if kind is None or o["op"] == kind]

    def test_only_answers_when_lumi_is_stale(self):
        self.snap()
        self.relay.heartbeat()
        self.msg(1, "wach?")
        self.assertEqual(self.ai.requests, [], "Lumi awake: no model")
        self.assertEqual([m["text"] for m in self.relay.inbox(0)], ["wach?"])
        self.assertEqual(self.tg.sends(), [])
        self.clock.t += lr.HEARTBEAT_STALE + 1
        self.ai.replies = [say("Klar, ich bin da.")]
        self.msg(2, "bist du da?")
        self.assertEqual([s["text"] for s in self.tg.sends()], ["Klar, ich bin da."])
        self.assertEqual(len(self.relay.inbox(0)), 1, "answered here, not queued for Lumi")
        path, auth, body = self.ai.requests[0]
        self.assertEqual((path, auth, body["model"]), ("/api/v1/chat/completions", "Bearer " + ORKEY, lr.DEFAULT_MODEL))
        self.assertEqual(body["messages"][0]["role"], "system")
        self.assertIn("direkt und knapp", body["messages"][0]["content"])
        self.assertEqual([m["content"] for m in body["messages"][1:]], ["Hallo Lumi", "Hallo!", "bist du da?"])
        self.assertEqual([(o["args"]["role"], o["args"]["text"]) for o in self.ops("chat")],
                         [("user", "bist du da?"), ("assistant", "Klar, ich bin da.")])
        self.assertTrue(all(o["source"] == "telegram" for o in self.ops()))
        # Strangers never reach the model.
        self.tg.message(3, 999, "hallo")
        self.relay.poll_once(timeout=0)
        self.assertEqual(len(self.ai.requests), 1)
        # Model from the snapshot wins over the default.
        self.snap(model="anthropic/claude-haiku")
        self.msg(4, "und jetzt?")
        self.assertEqual(self.ai.requests[-1][2]["model"], "anthropic/claude-haiku")

    def test_tool_loop_journal_and_own_changes_visible(self):
        self.clock.t += lr.HEARTBEAT_STALE + 1
        self.snap()
        self.ai.replies = [call("add_task", {"title": "Milch kaufen", "due": self.local(0)[:10], "duration": 15}),
                           call("list_tasks", {}, "c2"),
                           call("complete_task", {"id": "t1"}, "c3"),
                           say("Milch steht drauf, Steuer ist abgehakt.")]
        self.msg(1, "Milch kaufen, und Steuer ist erledigt")
        self.assertEqual(len(self.ai.requests), 4)
        tool_msgs = [m for m in self.ai.requests[2][2]["messages"] if m["role"] == "tool"]
        listed = json.loads(tool_msgs[-1]["content"])["tasks"]
        self.assertEqual([t["title"] for t in listed], ["Steuer", "Milch kaufen"], "own offline task visible")
        self.assertEqual([o["op"] for o in self.ops()], ["add_task", "complete_task", "chat", "chat"])
        self.assertEqual(self.ops("add_task")[0]["args"], {"title": "Milch kaufen", "due": self.local(0)[:10], "duration": 15})
        self.assertEqual([t["title"] for t in self.relay.view_tasks()], ["Milch kaufen"], "t1 done offline")
        self.assertEqual(self.tg.sends()[-1]["text"], "Milch steht drauf, Steuer ist abgehakt.")
        # Next message: the offline conversation so far is history.
        self.ai.replies = [say("Gern.")]
        self.msg(2, "danke")
        texts = [m.get("content") for m in self.ai.requests[-1][2]["messages"]]
        self.assertIn("Milch kaufen, und Steuer ist erledigt", texts)
        # Invalid arguments never reach the journal; max 6 steps.
        self.ai.replies = [call("add_task", {"title": "x", "due": "morgen"})] * 10
        self.msg(3, "loop")
        self.assertEqual(len(self.ai.requests), 4 + 1 + lr.ASSIST_STEPS)
        self.assertEqual(len(self.ops("add_task")), 1)

    def test_journal_api_ack_and_restart(self):
        self.clock.t += lr.HEARTBEAT_STALE + 1
        self.snap()
        self.ai.replies = [call("add_task", {"title": "A"}), say("ok")]
        self.msg(1, "A notieren")
        base = self.start_api()
        status, body = self.call(base, "GET", "/v1/journal")
        self.assertEqual(status, 200)
        ops = body["ops"]
        self.assertEqual([o["seq"] for o in ops], [1, 2, 3])
        self.assertEqual(len({o["op_id"] for o in ops}), 3, "unique op ids")
        again = self.make()
        self.assertEqual(again.journal_list()["ops"], ops, "journal survives a restart")
        self.assertEqual(self.call(base, "POST", "/v1/journal/ack", body=b'{"up_to": 2}')[1]["removed"], 2)
        self.clock.t += 1
        self.assertEqual(self.call(base, "POST", "/v1/journal/ack", body=b'{"up_to": 2}')[1]["removed"], 0, "ack twice is fine")
        self.clock.t += 1
        self.assertEqual([o["seq"] for o in self.call(base, "GET", "/v1/journal")[1]["ops"]], [3])
        self.clock.t += 1
        self.assertEqual(self.call(base, "POST", "/v1/journal/ack", body=b'{"up_to": "x"}')[0], 400)

    def test_add_event_overlap_note(self):
        self.clock.t += lr.HEARTBEAT_STALE + 1
        self.snap()
        self.ai.replies = [call("add_event", {"title": "Friseur", "start": self.local(86400 + 1800)}), say("Eingetragen, aber da ist der Zahnarzt.")]
        self.msg(1, "morgen Friseur")
        result = json.loads([m for m in self.ai.requests[1][2]["messages"] if m["role"] == "tool"][0]["content"])
        self.assertEqual(result["overlap"], ["Zahnarzt"])
        self.assertIn("Überschneidet", result["note"])
        self.assertEqual(self.ops("add_event")[0]["args"], {"title": "Friseur", "start": self.local(86400 + 1800), "end": None})
        # No overlap: no note. The offline event itself now counts for the next check.
        r = self.relay.run_tool("add_event", {"title": "Sport", "start": self.local(3 * 86400), "end": self.local(3 * 86400 + 3600)},
                                "confirmOnMac", ME)
        self.assertNotIn("overlap", r)
        r = self.relay.run_tool("add_event", {"title": "Yoga", "start": self.local(3 * 86400 + 600)}, "confirmOnMac", ME)
        self.assertEqual(r["overlap"], ["Sport"])
        self.assertFalse(self.relay.run_tool("add_event", {"title": "X", "start": "morgen"}, "confirmOnMac", ME)["ok"])

    def test_capture_only_blocks_reads(self):
        self.clock.t += lr.HEARTBEAT_STALE + 1
        self.snap(access="captureOnly")
        self.ai.replies = [call("list_tasks", {}), call("add_event", {"title": "Friseur", "start": self.local(86400)}, "c2"),
                           say("Notiert.")]
        self.msg(1, "was steht an? und morgen Friseur")
        body = self.ai.requests[0][2]
        self.assertEqual(sorted(t["function"]["name"] for t in body["tools"]), ["add_event", "add_task", "remind_me"])
        self.assertEqual([m["role"] for m in body["messages"]], ["system", "user"], "no chat copy for capture-only")
        results = [json.loads(m["content"]) for m in self.ai.requests[2][2]["messages"] if m["role"] == "tool"]
        self.assertFalse(results[0]["ok"])
        self.assertEqual(results[1]["overlap"], ["ein bestehender Termin"], "no titles leak")
        self.assertNotIn("Zahnarzt", json.dumps(self.ai.requests[2][2]))
        self.assertNotIn("Steuer", json.dumps(self.ai.requests[2][2]))
        self.assertEqual([o["op"] for o in self.ops()], ["add_event", "chat", "chat"])

    def test_remind_me_uses_scheduler(self):
        self.clock.t += lr.HEARTBEAT_STALE + 1
        self.snap()
        self.ai.replies = [call("remind_me", {"text": "Wäsche", "at": self.local(600)}), say("Mach ich.")]
        self.msg(1, "erinner mich in 10 min an die Wäsche")
        self.relay.put_schedule([])  # Lumi's schedule replacement keeps it
        self.clock.t += 600
        self.relay.tick()
        self.assertEqual(self.tg.sends()[-1]["text"], "Erinnerung: Wäsche")
        self.assertEqual(self.ops("remind_me")[0]["args"]["text"], "Wäsche")
        self.assertFalse(self.relay.run_tool("remind_me", {"text": "x", "at": self.local(-120)}, "confirmOnMac", ME)["ok"])

    def test_daily_cap(self):
        self.relay = self.make(daily=3)
        self.clock.t += lr.HEARTBEAT_STALE + 1
        self.snap()
        self.ai.replies = [call("add_task", {"title": "A"}), say("ok"), say("auch ok")]
        self.msg(1, "eins")
        self.msg(2, "zwei")
        self.msg(3, "drei")
        self.assertEqual(len(self.ai.requests), 3)
        self.assertEqual(self.tg.sends()[-1]["text"], lr.ASSIST_CAPPED)
        self.assertEqual([m["text"] for m in self.relay.inbox(0)], ["drei"], "kept for Lumi")
        self.clock.t += 86400  # next day
        self.msg(4, "vier")
        self.assertEqual(len(self.ai.requests), 4)

    def test_openrouter_error_friendly_fallback(self):
        self.clock.t += lr.HEARTBEAT_STALE + 1
        self.snap()
        self.ai.replies = [500]
        self.msg(1, "hallo")
        self.assertEqual(self.tg.sends()[-1]["text"], lr.ASSIST_FAILED)
        self.assertEqual([m["text"] for m in self.relay.inbox(0)], ["hallo"])
        self.assertEqual(self.ops(), [])
        # After a change, an error never re-queues (it would run twice).
        self.ai.replies = [call("add_task", {"title": "A"}), 502]
        self.msg(2, "A")
        self.assertEqual(self.tg.sends()[-1]["text"], lr.ASSIST_PARTIAL)
        self.assertEqual(len(self.relay.inbox(0)), 1)
        self.assertEqual([o["op"] for o in self.ops()], ["add_task", "chat", "chat"])

    def test_no_key_or_switch_off_keeps_old_auto_reply(self):
        self.relay = self.make(key="")
        self.snap()
        self.msg(1, "eins")
        self.assertEqual([s["text"] for s in self.tg.sends()], [lr.OFFLINE_TEXT])
        self.assertEqual(self.ai.requests, [])
        self.assertFalse(self.relay.heartbeat()["assistant"])
        # Key set, but Lumi's switch is off: the copy is deleted, old behaviour.
        self.relay = self.make()
        self.assertTrue(self.relay.heartbeat()["assistant"])
        self.clock.t += lr.OFFLINE_EVERY + lr.HEARTBEAT_STALE + 1
        self.snap()
        self.relay.put_snapshot({"enabled": False})
        self.assertFalse(os.path.exists(os.path.join(self.dir, "snapshot.json")))
        self.msg(2, "zwei")
        self.assertEqual(self.tg.sends()[-1]["text"], lr.OFFLINE_TEXT)
        self.assertEqual(self.ai.requests, [])

    def test_snapshot_via_api_private_files(self):
        base = self.start_api()
        body = json.dumps({"enabled": True, "tasks": [], "events": [], "chat": []}).encode()
        status, r = self.call(base, "PUT", "/v1/snapshot", body=body)
        self.assertEqual((status, r), (200, {"ok": True, "assistant": True}))
        self.clock.t += 1
        self.assertEqual(self.call(base, "PUT", "/v1/snapshot", body=b'{"enabled": true, "tasks": 5}')[0], 400)
        self.relay.run_tool("add_task", {"title": "A"}, "confirmOnMac", ME)
        self.relay.put_schedule([])
        for name in ("snapshot.json", "journal.json", "state.json"):
            mode = os.stat(os.path.join(self.dir, name)).st_mode & 0o777
            self.assertEqual(mode, 0o600, name)
        self.assertTrue(self.make().assistant_ready(), "snapshot survives a restart")

    def test_no_texts_or_keys_in_logs(self):
        self.clock.t += lr.HEARTBEAT_STALE + 1
        self.snap()
        self.ai.replies = [call("add_task", {"title": "Geheimprojekt"}), say("Antworttext XYZ"), 500]
        with self.assertLogs("lumi-relay", level="INFO") as logs:
            self.msg(1, "Nachrichtentext ABC")
            self.msg(2, "Zweiter Text DEF")
        out = "\n".join(logs.output)
        self.assertIn("assistant answered", out)
        for secret in ("Geheimprojekt", "Antworttext", "Nachrichtentext", "Zweiter Text", ORKEY, "Steuer", "Zahnarzt"):
            self.assertNotIn(secret, out)

    def test_config_reads_openrouter_env(self):
        env = {"TELEGRAM_BOT_TOKEN": "1:x", "ALLOWED_CHAT_IDS": "1", "RELAY_KEY": KEY_B64}
        cfg = lr.Config.from_env(env)
        self.assertEqual((cfg.openrouter_key, cfg.daily_calls), ("", lr.DAILY_CALLS))
        cfg = lr.Config.from_env(dict(env, OPENROUTER_API_KEY="k", OPENROUTER_MODEL="openai/gpt-4o-mini", ASSISTANT_DAILY_CALLS="10"))
        self.assertEqual((cfg.openrouter_key, cfg.openrouter_model, cfg.daily_calls), ("k", "openai/gpt-4o-mini", 10))
        with self.assertRaises(ValueError):
            lr.Config.from_env(dict(env, OPENROUTER_MODEL="bad model; rm"))


PIN_VECTOR = "v1$00112233445566778899aabbccddeeff$1e9ef96d63e619bcf02903e549e9286cc0e3b1daecbae8ce625d6195e4efbaea"
HKEY = "hermes-test-key"


class FakeHermes:
    def __init__(self):
        self.requests = []
        self.status = 200
        self.answer = "Fertig: 3 Dateien."
        fake = self

        class H(BaseHTTPRequestHandler):
            def log_message(self, *a):
                pass

            def do_POST(self):
                body = json.loads(self.rfile.read(int(self.headers["Content-Length"])).decode())
                fake.requests.append((self.path, self.headers.get("Authorization"), body))
                data = json.dumps({"choices": [{"message": {"content": fake.answer}}]}).encode()
                self.send_response(fake.status)
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)

        self.srv = ThreadingHTTPServer(("127.0.0.1", 0), H)
        threading.Thread(target=self.srv.serve_forever, daemon=True).start()
        self.base = "http://127.0.0.1:%d" % self.srv.server_address[1]


class HermesTest(RelayTest):
    """Hermes unterwegs: PIN-protected, only while Lumi sleeps."""

    def setUp(self):
        self.hm = FakeHermes()
        super().setUp()
        self.clock.t += lr.HEARTBEAT_STALE + 1
        self.snap()

    def tearDown(self):
        self.hm.srv.shutdown()
        self.hm.srv.server_close()
        super().tearDown()

    def make(self):
        cfg = lr.Config("1:secret", [ME], KEY, data_dir=self.dir, telegram_base=self.tg.base,
                        hermes_url=self.hm.base + "/", hermes_key=HKEY)
        return lr.Relay(cfg, clock=self.clock)

    def snap(self, **kw):
        s = {"enabled": True, "pin_hash": PIN_VECTOR, "hermes": True, "tasks": [], "events": [], "chat": [], "free_days": []}
        s.update(kw)
        self.relay.put_snapshot(s)

    def msg(self, uid, text):
        self.tg.message(uid, ME, text)
        self.relay.poll_once(timeout=0)
        for t in list(self.relay.hermes_threads):
            t.join(10)

    def texts(self):
        return [x["text"] for x in self.tg.sends()]

    def test_pin_vector_matches_swift(self):
        self.assertTrue(lr.pin_verify("482915", PIN_VECTOR))
        self.assertFalse(lr.pin_verify("482916", PIN_VECTOR))
        self.assertFalse(lr.pin_verify("482915", "v2$00$11"))
        self.assertFalse(lr.pin_verify("482915", "kaputt"))

    def test_valid_pin_runs_hermes_journals_and_replies(self):
        self.msg(1, "PIN 482915 /hermes räum den Download-Ordner auf")
        self.assertEqual(self.hm.requests, [("/v1/chat/completions", "Bearer " + HKEY,
                         {"model": "hermes-agent", "stream": False,
                          "messages": [{"role": "user", "content": "räum den Download-Ordner auf"}]})])
        self.assertEqual(self.texts(), [lr.HERMES_WAIT, "Hermes: Fertig: 3 Dateien."])
        ops = self.relay.journal_list()["ops"]
        self.assertEqual([(o["op"], o["args"]) for o in ops],
                         [("hermes", {"task": "räum den Download-Ordner auf", "answer": "Fertig: 3 Dateien."})])
        self.assertEqual(self.relay.inbox(0), [], "not queued for Lumi")
        self.assertNotIn("482915", json.dumps(ops) + json.dumps(self.relay.state))
        self.assertEqual(os.stat(self.relay.journal_path).st_mode & 0o777, 0o600)
        self.msg(2, "pin:482915 Hermes, was gibt es Neues?")
        self.assertEqual(len(self.hm.requests), 2)

    def test_no_or_wrong_pin_never_forwards(self):
        self.msg(1, "/hermes lösch alles")
        self.msg(2, "PIN 111111 /hermes lösch alles")
        self.assertEqual(self.hm.requests, [])
        self.assertEqual(self.texts(), [lr.HERMES_NEED_PIN] * 2)
        self.assertNotIn("111111", json.dumps(self.relay.state))

    def test_lockout_after_three_fails_then_expires(self):
        for i in range(3):
            self.msg(i + 1, "PIN 000000 /hermes x")
        self.msg(4, "PIN 482915 /hermes jetzt richtig")
        self.assertEqual(self.hm.requests, [], "locked even with the right PIN")
        self.clock.t += lr.PIN_LOCK + 1
        self.msg(5, "PIN 482915 /hermes jetzt richtig")
        self.assertEqual(len(self.hm.requests), 1)

    def test_only_when_mac_is_stale_and_enabled(self):
        self.relay.heartbeat()
        self.msg(1, "PIN 482915 /hermes x")
        self.assertEqual(self.hm.requests, [])
        self.assertEqual(len(self.relay.inbox(0)), 1, "Mac awake: queued for Lumi as before")
        self.clock.t += lr.HEARTBEAT_STALE + 1
        self.snap(hermes=False)
        self.msg(2, "PIN 482915 /hermes x")
        self.snap(pin_hash=None)
        self.msg(3, "PIN 482915 /hermes x")
        self.assertEqual(self.hm.requests, [])

    def test_hermes_error_replies_without_journal(self):
        self.hm.status = 500
        self.msg(1, "PIN 482915 Hermes mach was")
        self.assertEqual(self.texts()[-1], lr.HERMES_FAILED)
        self.assertEqual(self.relay.journal_list()["ops"], [])

    def test_plain_message_without_hermes_word_is_untouched(self):
        self.msg(1, "PIN 482915 wie spät ist es")
        self.assertEqual(self.hm.requests, [])
        self.assertEqual(len(self.relay.inbox(0)), 1)

    def test_config_reads_hermes_env(self):
        env = {"TELEGRAM_BOT_TOKEN": "1:x", "RELAY_KEY": KEY_B64, "ALLOWED_CHAT_IDS": "1",
               "HERMES_API_URL": "http://host.docker.internal:8642/", "HERMES_API_KEY": "k"}
        c = lr.Config.from_env(env)
        self.assertEqual((c.hermes_url, c.hermes_key), ("http://host.docker.internal:8642", "k"))
        with self.assertRaises(ValueError):
            lr.Config.from_env(dict(env, HERMES_API_URL="ftp://x"))



class FakeMac:
    """Stub of Lumi's MCP server on the Mac: records headers and bodies."""

    def __init__(self):
        self.seen = []
        self.sessions = set()
        outer = self

        class H(BaseHTTPRequestHandler):
            def log_message(self, *a):
                pass

            def do_POST(self):
                body = json.loads(self.rfile.read(int(self.headers["Content-Length"])).decode())
                outer.seen.append((dict(self.headers), body))
                sid = self.headers.get("Mcp-Session-Id")
                out, code, hdr = None, 200, {}
                if body["method"] == "initialize":
                    sid = "s%d" % len(outer.sessions)
                    outer.sessions.add(sid)
                    hdr["Mcp-Session-Id"] = sid
                    out = {"protocolVersion": "2025-06-18"}
                elif body["method"] == "notifications/initialized":
                    code = 202
                elif sid not in outer.sessions:
                    code = 404
                else:
                    out = {"content": [{"type": "text", "text": "vom Mac: " + body["params"]["name"]}], "isError": False}
                data = json.dumps({"jsonrpc": "2.0", "id": body.get("id"), "result": out}).encode() if out is not None else b""
                self.send_response(code)
                for k, v in hdr.items():
                    self.send_header(k, v)
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)

        self.srv = ThreadingHTTPServer(("127.0.0.1", 0), H)
        threading.Thread(target=self.srv.serve_forever, daemon=True).start()
        self.url = "http://127.0.0.1:%d/mcp" % self.srv.server_address[1]

    def stop(self):
        self.srv.shutdown()
        self.srv.server_close()


class HermesMCPTest(RelayTest):
    TOKEN = "hermes-test-token"

    def setUp(self):
        super().setUp()
        self.mac = FakeMac()

    def tearDown(self):
        self.mac.stop()
        super().tearDown()

    def snap(self, write=True, url=None, **kw):
        import hashlib
        day = time.strftime("%Y-%m-%d", time.localtime(self.clock.t + 86400))  # tomorrow: still ahead of the clock
        s = {"enabled": True, "generated_at": "2026-01-01T10:00", "work_hours": "Mo–Fr 08:00–17:00",
             "tasks": [{"id": "t1", "title": "Steuer", "due": "2026-02-01", "status": "open", "tags": ["geld"]}],
             "events": [{"id": "e1", "title": "Zahnarzt", "start": day + "T10:00", "end": day + "T11:00", "allDay": False}],
             "chat": [], "free_days": [],
             "hermes_mcp": {"key_sha256": hashlib.sha256(self.TOKEN.encode()).hexdigest(),
                            "mac_url": url or self.mac.url, "write": write}}
        s.update(kw)
        self.relay.put_snapshot(s)
        return day

    def rpc(self, base, method, params=None, token=None, headers=None, rid=1):
        body = {"jsonrpc": "2.0", "method": method}
        if rid is not None:
            body["id"] = rid
        if params is not None:
            body["params"] = params
        h = {"Content-Type": "application/json", "Authorization": "Bearer " + (token or self.TOKEN)}
        h.update(headers or {})
        req = urllib.request.Request(base + "/mcp", data=json.dumps(body).encode(), headers=h, method="POST")
        try:
            with urllib.request.urlopen(req, timeout=10) as r:
                raw = r.read()
                return r.status, (json.loads(raw.decode()) if raw else None)
        except urllib.error.HTTPError as e:
            return e.code, None

    def call_tool(self, base, name, args=None):
        st, out = self.rpc(base, "tools/call", {"name": name, "arguments": args or {}})
        self.assertEqual(st, 200)
        return out["result"]

    def stale(self):
        self.relay.state["heartbeat_at"] = self.clock.t - lr.HEARTBEAT_STALE - 1

    def test_404_without_hermes_mcp(self):
        base = self.start_api()
        self.assertEqual(self.rpc(base, "tools/list")[0], 404)
        self.snap()
        self.assertEqual(self.rpc(base, "tools/list")[0], 200)
        self.relay.put_snapshot({"enabled": True, "tasks": [], "events": []})
        self.assertEqual(self.rpc(base, "tools/list")[0], 404)

    def test_auth_origin_and_lockout(self):
        base = self.start_api()
        self.snap()
        self.assertEqual(self.rpc(base, "initialize", {"protocolVersion": "2025-06-18"})[1]["result"]["protocolVersion"], "2025-06-18")
        self.assertEqual(self.rpc(base, "tools/list", token="falsch")[0], 401)
        self.assertEqual(self.rpc(base, "tools/list", headers={"Origin": "http://evil"})[0], 403)
        for _ in range(9):
            self.rpc(base, "tools/list", token="falsch")
        self.assertEqual(self.rpc(base, "tools/list")[0], 401, "blocked after 10 fails, even with the right key")
        self.clock.t += lr.MCP_LOCK + 1
        self.assertEqual(self.rpc(base, "tools/list")[0], 200)
        self.assertEqual(self.rpc(base, "notifications/initialized", rid=None)[0], 202)

    def test_tools_list_write_switch(self):
        base = self.start_api()
        self.snap(write=False)
        names = [t["name"] for t in self.rpc(base, "tools/list")[1]["result"]["tools"]]
        self.assertEqual(names, ["get_overview", "list_tasks", "list_events", "find_free_time", "list_notes",
                                 "search_notes", "list_memories"])
        self.snap(write=True)
        names = [t["name"] for t in self.rpc(base, "tools/list")[1]["result"]["tools"]]
        self.assertIn("create_task", names)

    def test_offline_reads_from_snapshot(self):
        base = self.start_api()
        day = self.snap()
        self.stale()
        r = self.call_tool(base, "list_tasks")
        self.assertFalse(r["isError"])
        text = r["content"][0]["text"]
        self.assertTrue(text.startswith("(Stand: 2026-01-01T10:00, Mac schläft)"))
        self.assertIn("Steuer (fällig 2026-02-01) [geld]", text)
        self.assertIn("Zahnarzt", self.call_tool(base, "list_events")["content"][0]["text"])
        ov = self.call_tool(base, "get_overview")["content"][0]["text"]
        self.assertIn("Offene Aufgaben: 1", ov)
        self.assertIn("Mo–Fr 08:00–17:00", ov)
        free = self.call_tool(base, "find_free_time", {"date": day, "duration_minutes": 30})["content"][0]["text"]
        self.assertIn("08:00–10:00", free)
        self.assertIn("11:00–17:00", free)
        self.assertEqual(self.mac.seen, [])

    def test_offline_notes_error(self):
        base = self.start_api()
        self.snap()
        self.stale()
        for n in ("list_notes", "search_notes", "list_memories"):
            r = self.call_tool(base, n, {"query": "x"})
            self.assertTrue(r["isError"])
            self.assertEqual(r["content"][0]["text"], "Nur verfügbar, wenn der Mac wach ist.")

    def test_scrub_pin(self):
        on = {"pin_enabled": True}
        self.assertEqual(lr.scrub_pin("PIN 1234 schick Anna: hi", on), "schick Anna: hi")
        self.assertEqual(lr.scrub_pin("1234 schick Anna", on), "schick Anna")
        self.assertEqual(lr.scrub_pin("schick 1234 an Anna", on), "schick 1234 an Anna")
        self.assertEqual(lr.scrub_pin("1234 schick Anna", {}), "1234 schick Anna")

    def test_offline_create_task(self):
        base = self.start_api()
        self.snap()
        self.stale()
        r = self.call_tool(base, "create_task", {"title": "Hermes-Aufgabe", "due": "2026-03-01"})
        self.assertFalse(r["isError"])
        self.assertIn("Aufgabe vorgemerkt", r["content"][0]["text"])
        op = self.relay.journal_list()["ops"][-1]
        self.assertEqual((op["op"], op["args"]["title"], op["args"]["due"]), ("add_task", "Hermes-Aufgabe", "2026-03-01"))
        self.assertTrue(self.call_tool(base, "create_task", {"title": ""})["isError"])
        self.assertTrue(self.call_tool(base, "create_task", {"title": "x" * 301})["isError"])
        self.assertTrue(self.call_tool(base, "create_task", {"title": "x", "due": "morgen"})["isError"])
        self.snap(write=False)
        r = self.call_tool(base, "create_task", {"title": "nein"})
        self.assertEqual((r["isError"], r["content"][0]["text"]), (True, "Hermes darf nur lesen."))
        self.assertEqual(len(self.relay.journal_list()["ops"]), 1)

    def test_forward_to_mac_when_awake(self):
        base = self.start_api()
        self.snap()
        self.relay.state["heartbeat_at"] = self.clock.t
        r = self.call_tool(base, "list_tasks")
        self.assertEqual(r["content"][0]["text"], "vom Mac: list_tasks")
        methods = [b["method"] for _, b in self.mac.seen]
        self.assertEqual(methods, ["initialize", "notifications/initialized", "tools/call"])
        self.assertTrue(all(h.get("Authorization") == "Bearer " + self.TOKEN for h, _ in self.mac.seen))
        self.call_tool(base, "list_events")
        self.assertEqual(len(self.mac.seen), 4, "session cached: only one more call")
        self.mac.sessions.clear()  # Mac restarted: session unknown -> 404 -> initialize again
        self.assertEqual(self.call_tool(base, "list_events")["content"][0]["text"], "vom Mac: list_events")

    def test_fallback_when_mac_down(self):
        base = self.start_api()
        self.snap(url="http://127.0.0.1:1/mcp")
        self.relay.state["heartbeat_at"] = self.clock.t
        text = self.call_tool(base, "list_tasks")["content"][0]["text"]
        self.assertIn("Mac schläft", text)
        self.assertIn("Steuer", text)

if __name__ == "__main__":
    unittest.main()
