#!/usr/bin/env python3
"""lumi-relay: always-on helper for Lumi (macOS) so Telegram reminders and messages keep working while the Mac sleeps.

Standard library only. One process, three jobs:
  * the only Telegram `getUpdates` poller for the bot (allowed private chats only),
  * a 1 s scheduler that sends the reminders Lumi pushed (text already formatted by Lumi),
  * a small HMAC-signed HTTP API for Lumi (schedule, inbox long-poll + ack, heartbeat, health).

Never logs message texts, tokens or keys: only counts and errors.
"""
import base64
import hashlib
import hmac
import json
import logging
import os
import re
import sys
import threading
import time
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

VERSION = "1.0.0"
MAX_BODY = 256 * 1024
MAX_SKEW = 300
REPLAY_KEEP = 2 * MAX_SKEW
SENT_KEEP = 2 * 86400
INBOX_CAP = 200
MAX_SCHEDULE = 1000
MAX_TEXT = 4000
HEARTBEAT_STALE = 180
OFFLINE_EVERY = 1800
OFFLINE_TEXT = ("Lumi ist gerade nicht erreichbar (Mac schläft). "
                "Ich gebe deine Nachricht weiter, sobald er wieder wach ist.")
SNOOZE_WINDOW = 3 * 3600
STALE_FIRE = 300           # a reminder whose first try is this late (relay was down) is dropped, not sent late
RETRY_DELAYS = (10, 60)    # seconds before try 2 and 3
MAX_TRIES = 3
LONG_POLL = 25

log = logging.getLogger("lumi-relay")

# ---------- snooze (same rules as Lumi's TelegramReminderRules.snoozeMinutes) ----------

_FILLER = {"nochmal", "noch", "mal", "erinner", "erinnere", "erinnern", "mich", "mir", "uns", "bitte", "in", "ok",
           "okay", "snooze", "min", "minuten", "m", "später", "spaeter", "wieder", "gerne"}
_TRIGGER = {"nochmal", "erinner", "erinnere", "erinnern", "snooze"}
_NUMBER = re.compile(r"(\d{1,3})\s*(?:minuten|min|m)?(?![^\W\d_]|\d)")
_WORD = re.compile(r"[^\W\d_]+")
_PREFIX = re.compile(r"^(?:In \d+ Min|Jetzt|Nochmal zur Erinnerung): ")


def snooze_minutes(text):
    """'nochmal in 10 Min', 'in 10 min erinnern' -> 10; just 'später' -> 10; anything else -> None."""
    t = (text or "").strip().lower()
    if len(t) > 60:
        return None
    if t.rstrip(".!") in ("später", "spaeter", "später bitte", "bitte später"):
        return 10
    hits = list(_NUMBER.finditer(t))
    if len(hits) != 1:
        return None
    n = int(hits[0].group(1))
    if not 1 <= n <= 180:
        return None
    rest = t[:hits[0].start()] + " " + t[hits[0].end():]
    words = _WORD.findall(rest)
    if "in" not in words or not any(w in _TRIGGER for w in words) or not all(w in _FILLER for w in words):
        return None
    return n


# ---------- signing ----------

def sign(key, method, path, ts, body):
    msg = method.encode() + b"\n" + path.encode() + b"\n" + str(ts).encode() + b"\n" + body
    return base64.b64encode(hmac.new(key, msg, hashlib.sha256).digest()).decode()


# ---------- config ----------

def _secret(env, name):
    path = env.get(name + "_FILE")
    if path:
        with open(path, encoding="utf-8") as f:
            return f.read().strip()
    return (env.get(name) or "").strip()


class Config:
    def __init__(self, token, allowed, key, data_dir="/data", port=8740, bind="0.0.0.0",
                 telegram_base="https://api.telegram.org"):
        self.token = token
        self.allowed = set(allowed)
        self.key = key
        self.data_dir = data_dir
        self.port = port
        self.bind = bind
        self.telegram_base = telegram_base.rstrip("/")

    @classmethod
    def from_env(cls, env=None):
        env = os.environ if env is None else env
        token = _secret(env, "TELEGRAM_BOT_TOKEN")
        raw_key = _secret(env, "RELAY_KEY")
        if not token:
            raise ValueError("TELEGRAM_BOT_TOKEN fehlt")
        try:
            key = base64.b64decode(raw_key, validate=True)
        except Exception:
            raise ValueError("RELAY_KEY ist kein Base64")
        if len(key) < 32:
            raise ValueError("RELAY_KEY braucht mindestens 32 zufällige Bytes (Base64)")
        allowed = []
        for part in (env.get("ALLOWED_CHAT_IDS") or "").split(","):
            part = part.strip()
            if part:
                allowed.append(int(part))
        if not allowed:
            raise ValueError("ALLOWED_CHAT_IDS fehlt")
        return cls(token, allowed, key, data_dir=env.get("DATA_DIR", "/data"),
                   port=int(env.get("PORT", "8740")), bind=env.get("BIND", "0.0.0.0"),
                   telegram_base=env.get("TELEGRAM_API_BASE", "https://api.telegram.org"))


class TelegramError(Exception):
    def __init__(self, msg, network=False, code=None):
        super().__init__(msg)
        self.network = network
        self.code = code


# ---------- the relay ----------

class Relay:
    def __init__(self, config, clock=time.time):
        self.cfg = config
        self.now = clock
        self.lock = threading.Condition()
        self.replay = {}
        self.stop_event = threading.Event()
        self.path = os.path.join(config.data_dir, "state.json")
        self.state = self._load()

    # ----- state -----

    def _empty(self):
        return {"schedule": [], "snoozes": [], "sent": {}, "attempts": {}, "inbox": [], "last_update_id": 0,
                "reminder_msgs": {}, "last_reminder": {}, "heartbeat_at": 0, "offline_replied": {}}

    def _load(self):
        st = self._empty()
        try:
            with open(self.path, encoding="utf-8") as f:
                loaded = json.load(f)
            if isinstance(loaded, dict):
                for k in st:
                    if k in loaded and isinstance(loaded[k], type(st[k])):
                        st[k] = loaded[k]
        except FileNotFoundError:
            pass
        except Exception as e:  # broken file: start empty instead of crashing forever
            log.error("state unreadable, starting empty (%s)", type(e).__name__)
        return st

    def _save(self):
        """Atomic write: temp file, fsync, rename. Caller holds the lock."""
        os.makedirs(self.cfg.data_dir, exist_ok=True)
        tmp = self.path + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(self.state, f, ensure_ascii=False)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, self.path)

    def recent_sent(self):
        return sorted(k for k in self.state["sent"] if "#snooze" not in k)

    # ----- telegram -----

    def telegram(self, method, payload, timeout=20):
        url = "%s/bot%s/%s" % (self.cfg.telegram_base, self.cfg.token, method)
        req = urllib.request.Request(url, data=json.dumps(payload).encode(), method="POST",
                                     headers={"Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(req, timeout=timeout) as r:
                data = json.loads(r.read().decode() or "{}")
        except urllib.error.HTTPError as e:
            try:
                data = json.loads(e.read().decode() or "{}")
            except Exception:
                data = {}
            raise TelegramError("telegram %s failed (%d)" % (method, e.code), network=e.code >= 500 or e.code == 429, code=e.code)
        except Exception:
            # Never include the exception text: urllib errors can contain the URL, and the URL contains the token.
            raise TelegramError("telegram %s unreachable" % method, network=True)
        if not data.get("ok"):
            raise TelegramError("telegram %s refused (%s)" % (method, data.get("error_code")), code=data.get("error_code"))
        return data.get("result")

    def send(self, chat_id, text, reply_to=None):
        payload = {"chat_id": chat_id, "text": text[:MAX_TEXT]}
        if reply_to:
            payload["reply_to_message_id"] = reply_to
        return self.telegram("sendMessage", payload)

    # ----- incoming -----

    def poll_once(self, timeout=LONG_POLL):
        with self.lock:
            offset = self.state["last_update_id"] + 1
        updates = self.telegram("getUpdates", {"offset": offset, "timeout": timeout, "allowed_updates": ["message"]},
                                timeout=timeout + 15) or []
        handled = 0
        for u in updates:
            uid = u.get("update_id")
            if not isinstance(uid, int):
                continue
            with self.lock:
                if uid <= self.state["last_update_id"]:
                    continue
                self.state["last_update_id"] = uid
                self._save()
            if self.handle_update(u):
                handled += 1
        return handled

    def handle_update(self, u):
        m = u.get("message") or {}
        chat = m.get("chat") or {}
        cid = chat.get("id")
        sender = (m.get("from") or {}).get("id")
        # Only private chats, sender is the chat itself, and on the allow-list. Strangers never get an answer.
        if chat.get("type") != "private" or sender != cid or cid not in self.cfg.allowed:
            return False
        text = m.get("text") or ""
        if not text.strip():
            return False
        forwarded = any(k in m for k in ("forward_from", "forward_origin", "forward_date"))
        reply_to = (m.get("reply_to_message") or {}).get("message_id")
        now = self.now()
        replies = []
        with self.lock:
            ref = self.state["reminder_msgs"].get("%s:%s" % (cid, reply_to)) if reply_to else None
            n = None if forwarded else snooze_minutes(text)
            target = ref
            if n and not target:
                last = self.state["last_reminder"].get(str(cid))
                if last and now - last["at"] <= SNOOZE_WINDOW:
                    target = last
            if n and target:
                key = target["key"] + "#snooze"
                self.state["snoozes"] = [s for s in self.state["snoozes"] if not (s["key"] == key and s["chat_ids"] == [cid])]
                line = _PREFIX.sub("", target["text"])
                self.state["snoozes"].append({"key": key, "fire_at": int(now + n * 60), "chat_ids": [cid],
                                              "text": "Nochmal zur Erinnerung: " + line})
                self.state["sent"].pop(key, None)
                self.state["attempts"].pop(key, None)
                self._save()
                replies.append("Okay, ich erinnere dich in %d Min nochmal." % n)
            else:
                self.state["inbox"].append({"update_id": u["update_id"], "chat_id": cid, "message_id": m.get("message_id"),
                                            "text": text, "forwarded": forwarded, "date": m.get("date"),
                                            "reply_to_key": ref["key"] if ref else None})
                dropped = len(self.state["inbox"]) - INBOX_CAP
                if dropped > 0:
                    self.state["inbox"] = self.state["inbox"][dropped:]
                    log.info("inbox full, dropped %d oldest", dropped)
                if now - self.state["heartbeat_at"] > HEARTBEAT_STALE:
                    last = self.state["offline_replied"].get(str(cid), 0)
                    if now - last >= OFFLINE_EVERY:
                        self.state["offline_replied"][str(cid)] = now
                        replies.append(OFFLINE_TEXT)
                self._save()
                self.lock.notify_all()
        for r in replies:
            try:
                self.send(cid, r)
            except TelegramError as e:
                log.error("reply failed: %s", e)
        return True

    # ----- scheduler -----

    def tick(self):
        """Send what is due. Called every second."""
        now = self.now()
        with self.lock:
            items = list(self.state["schedule"]) + list(self.state["snoozes"])
            sent, attempts = self.state["sent"], self.state["attempts"]
            due = []
            for it in items:
                k = it["key"]
                if k in sent or it["fire_at"] > now:
                    continue
                a = attempts.get(k)
                if a is None and now - it["fire_at"] > STALE_FIRE:
                    sent[k] = now  # missed while the relay was down: drop, a late "In 15 Min" would be wrong
                    continue
                if a and a["next"] > now:
                    continue
                chats = a["chats"] if a else list(it["chat_ids"])
                tries = (a["tries"] if a else 0) + 1
                # Record the try before sending: a crash mid-send never double-sends.
                attempts[k] = {"tries": tries, "next": now + RETRY_DELAYS[min(tries - 1, len(RETRY_DELAYS) - 1)],
                               "chats": chats}
                due.append((it, chats, tries))
            self._prune(now)
            if due:
                self._save()
        sent_count = 0
        for it, chats, tries in due:
            failed, msgs = [], {}
            for c in chats:
                try:
                    res = self.send(c, it["text"])
                    msgs[c] = (res or {}).get("message_id")
                except TelegramError as e:
                    if e.network:
                        failed.append(c)
                    else:
                        log.error("reminder refused: %s", e)
            with self.lock:
                k = it["key"]
                for c, mid in msgs.items():
                    rec = {"key": k.split("#")[0], "text": it["text"], "at": now}
                    if mid:
                        self.state["reminder_msgs"]["%s:%s" % (c, mid)] = rec
                    self.state["last_reminder"][str(c)] = rec
                a = self.state["attempts"].get(k)
                if failed and tries < MAX_TRIES and a:
                    a["chats"] = failed
                else:
                    if failed:
                        log.error("reminder gave up after %d tries", tries)
                    self.state["sent"][k] = now
                    self.state["attempts"].pop(k, None)
                    self.state["snoozes"] = [s for s in self.state["snoozes"] if s["key"] != k]
                self._save()
            sent_count += len(msgs)
        if sent_count:
            log.info("sent %d reminder message(s)", sent_count)
        return sent_count

    def _prune(self, now):
        st = self.state
        st["sent"] = {k: t for k, t in st["sent"].items() if now - t < SENT_KEEP}
        st["reminder_msgs"] = {k: v for k, v in st["reminder_msgs"].items() if now - v["at"] < SENT_KEEP}
        live = {i["key"] for i in st["schedule"]} | {i["key"] for i in st["snoozes"]}
        st["attempts"] = {k: v for k, v in st["attempts"].items() if k in live}

    # ----- API -----

    def put_schedule(self, items):
        allowed = self.cfg.allowed
        clean = []
        for it in items[:MAX_SCHEDULE]:
            if not isinstance(it, dict):
                raise ValueError("item")
            key, fire_at, chats, text = it.get("key"), it.get("fire_at"), it.get("chat_ids"), it.get("text")
            if not isinstance(key, str) or not key or len(key) > 300 or not isinstance(text, str) or not text \
                    or not isinstance(fire_at, (int, float)) or isinstance(fire_at, bool) or not isinstance(chats, list):
                raise ValueError("item")
            # Only ever to allowed chats, whatever the request says.
            chats = [c for c in chats if isinstance(c, int) and not isinstance(c, bool) and c in allowed]
            if chats:
                clean.append({"key": key, "fire_at": int(fire_at), "chat_ids": chats, "text": text[:MAX_TEXT]})
        with self.lock:
            self.state["schedule"] = clean
            self._prune(self.now())
            self._save()
            return {"ok": True, "count": len(clean), "sent": self.recent_sent()}

    def heartbeat(self):
        with self.lock:
            self.state["heartbeat_at"] = self.now()
            return {"ok": True, "sent": self.recent_sent()}

    def inbox(self, wait):
        deadline = time.monotonic() + wait
        with self.lock:
            while not self.state["inbox"] and not self.stop_event.is_set():
                left = deadline - time.monotonic()
                if left <= 0:
                    break
                self.lock.wait(min(left, 1.0))
            return list(self.state["inbox"])

    def ack(self, up_to):
        with self.lock:
            before = len(self.state["inbox"])
            self.state["inbox"] = [m for m in self.state["inbox"] if m["update_id"] > up_to]
            self._save()
            return {"ok": True, "removed": before - len(self.state["inbox"])}

    def check_auth(self, method, path, ts_header, sig_header, body):
        try:
            ts = int(ts_header)
            sig = base64.b64decode(sig_header or "", validate=True)
        except Exception:
            return False
        now = self.now()
        if abs(now - ts) > MAX_SKEW:
            return False
        expected = base64.b64decode(sign(self.cfg.key, method, path, ts, body))
        if not hmac.compare_digest(expected, sig):
            return False
        with self.lock:
            self.replay = {s: t for s, t in self.replay.items() if now - t <= REPLAY_KEEP}
            if sig in self.replay:
                return False
            self.replay[sig] = now
            self.state["heartbeat_at"] = now  # any signed call means Lumi is awake
        return True

    # ----- running -----

    def make_server(self, bind=None, port=None):
        relay = self

        class Handler(BaseHTTPRequestHandler):
            server_version = "lumi-relay"
            sys_version = ""

            def log_message(self, fmt, *args):  # no access log: paths are harmless, but keep logs to counts/errors
                pass

            def _reply(self, status, obj):
                data = json.dumps(obj).encode()
                self.send_response(status)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)

            def _handle(self, method):
                if method == "GET" and self.path == "/v1/health":
                    return self._reply(200, {"ok": True, "version": VERSION})
                try:
                    length = int(self.headers.get("Content-Length") or 0)
                except ValueError:
                    return self._reply(400, {"ok": False, "error": "bad length"})
                if length < 0 or length > MAX_BODY:
                    self.close_connection = True
                    return self._reply(413, {"ok": False, "error": "too large"})
                body = self.rfile.read(length) if length else b""
                if not relay.check_auth(method, self.path, self.headers.get("X-Lumi-Time"),
                                        self.headers.get("X-Lumi-Sig"), body):
                    return self._reply(401, {"ok": False, "error": "unauthorized"})
                route = self.path.split("?", 1)[0]
                try:
                    payload = json.loads(body.decode()) if body else None
                    if method == "PUT" and route == "/v1/schedule":
                        if not isinstance(payload, list):
                            raise ValueError("list")
                        return self._reply(200, relay.put_schedule(payload))
                    if method == "POST" and route == "/v1/heartbeat":
                        return self._reply(200, relay.heartbeat())
                    if method == "GET" and route == "/v1/inbox":
                        wait = 0
                        m = re.search(r"[?&]wait=(\d+)", self.path)
                        if m:
                            wait = min(int(m.group(1)), 30)
                        return self._reply(200, relay.inbox(wait))
                    if method == "POST" and route == "/v1/inbox/ack":
                        up_to = (payload or {}).get("up_to")
                        if not isinstance(up_to, int) or isinstance(up_to, bool):
                            raise ValueError("up_to")
                        return self._reply(200, relay.ack(up_to))
                except (ValueError, UnicodeDecodeError, AttributeError):
                    return self._reply(400, {"ok": False, "error": "bad request"})
                return self._reply(404, {"ok": False, "error": "not found"})

            def do_GET(self):
                self._handle("GET")

            def do_POST(self):
                self._handle("POST")

            def do_PUT(self):
                self._handle("PUT")

        srv = ThreadingHTTPServer((bind or self.cfg.bind, self.cfg.port if port is None else port), Handler)
        srv.daemon_threads = True
        return srv

    def poll_loop(self):
        fails = 0
        while not self.stop_event.is_set():
            try:
                n = self.poll_once()
                if n:
                    log.info("received %d message(s)", n)
                fails = 0
            except TelegramError as e:
                fails = min(fails + 1, 6)
                log.error("%s", e)
                self.stop_event.wait(5 if e.code == 409 else 2 ** fails)

    def scheduler_loop(self):
        while not self.stop_event.wait(1.0):
            try:
                self.tick()
            except Exception as e:
                log.error("scheduler error (%s)", type(e).__name__)

    def run(self):
        srv = self.make_server()
        for target in (self.poll_loop, self.scheduler_loop):
            threading.Thread(target=target, daemon=True).start()
        log.info("lumi-relay %s on port %d, %d allowed chat(s)", VERSION, self.cfg.port, len(self.cfg.allowed))
        try:
            srv.serve_forever()
        finally:
            self.stop_event.set()


def main():
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s", stream=sys.stdout)
    try:
        cfg = Config.from_env()
    except (ValueError, OSError) as e:
        log.error("config: %s", e)
        sys.exit(2)
    Relay(cfg).run()


if __name__ == "__main__":
    main()
