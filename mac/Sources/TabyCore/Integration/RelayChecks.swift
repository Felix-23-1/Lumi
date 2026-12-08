// Prüfungen für den eigenen Relay-Server (RelayClient.swift). Grenzen: Relay-HTTP, Telegram-HTTP und Modell als Stub,
// Uhr steuerbar. Der Python-Server hat eigene Tests (relay/test_lumi_relay.py) mit demselben Signatur-Testvektor.
import Foundation

/// Antworten des Relay-Stubs der Reihe nach; leer = `fallback`. `down` simuliert ein nicht erreichbares Relay.
private final class RelayScript: @unchecked Sendable {
  private let lock = NSLock()
  private var queue: [String] = []
  var down = false
  var fallback = #"{"ok":true,"sent":[]}"#
  func push(_ bodies: String...) { lock.withLock { queue += bodies } }
  func next() -> StubReply {
    lock.withLock {
      if down { return .transportError(.cannotConnectToHost) }
      return .json(status: 200, body: queue.isEmpty ? fallback : queue.removeFirst())
    }
  }
}

@MainActor
enum RelayChecks {
  typealias C = ConnectionMessagingChecks
  typealias T = TelegramReminderChecks
  static let keyB64 = "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8="
  static let token = "123:bottokengeheim"

  struct Rig {
    let base: C.Rig
    let relay: StubServer
    fileprivate let script: RelayScript
    var svc: CoreServices { base.svc }
  }

  private static func rig(model: [StubReply]? = nil, tele: [StubReply] = [.json(status: 200, body: #"{"ok":true,"result":{}}"#)], reminders: Bool = true,
                          access: TelegramAccess = .confirmOnMac, pin: Bool = false) async throws -> Rig {
    let script = RelayScript()
    let relay = StubServer([.dynamic { script.next() }])
    let conn = ConnectionSettings(telegramEnabled: true, telegramAllowedChats: ["111"], telegramAccess: access,
                                  telegramReminders: reminders, telegramReminderLead: 15, telegramPinEnabled: pin,
                                  relayEnabled: true, relayURL: "https://\(relay.host)/")
    let r = try await C.rig(model: model, tele: tele, connections: conn)
    _ = r.svc.storeTelegramToken(token)
    try r.svc.connectionSecret(RelayRules.keyAccount).set(keyB64)
    return Rig(base: r, relay: relay, script: script)
  }

  private static func paths(_ s: StubServer?) -> [String] {
    (s?.requests ?? []).map { "\($0.method) \($0.url.path)" }
  }

  static var cases: [CheckCase] {
    [
      CheckCase("Relay: Signatur wie im Python-Server (gemeinsamer Testvektor), Schlüssel hat 32 Bytes") {
        let key = try expectNotNil(Data(base64Encoded: keyB64), "Base64")
        try expectEqual(key, Data(0..<32))
        try expectEqual(RelayRules.signature(key: key, method: "PUT", path: "/v1/schedule", time: 1_700_000_000,
                                             body: Data(#"[{"key":"k"}]"#.utf8)), "SWt5ASAE38V9c/sv0mIvzqa6KZMR0phQulrJJkikfkE=")
        try expectEqual(RelayRules.signature(key: key, method: "GET", path: "/v1/inbox?wait=25", time: 1_700_000_000, body: Data()),
                        "sms3FNNCtYvIURyUl44dMMd+9Z6/4QZGFDGkYicDZh0=")
        let a = RelayRules.newKey(), b = RelayRules.newKey()
        try expect(a != b && Data(base64Encoded: a)?.count == 32, "zufällig, 32 Bytes")
      },

      CheckCase("Relay: Schlüssel-Kennung wie im Python-Server; Ablehnung nennt Grund; alte Server-Version erkannt") {
        let key = try expectNotNil(Data(base64Encoded: keyB64), "Base64")
        try expectEqual(RelayRules.keyId(key), "630dcd29", "gleiche Kennung wie hashlib.sha256(key)[:8]")
        let wrong = RelayRules.authProblem(.object(["reason": "key", "key_id": "aaaa1111"]), lumiKeyId: "630dcd29", now: 1000)
        try expect(wrong.contains("aaaa1111") && wrong.contains("630dcd29"), wrong)
        let clock = RelayRules.authProblem(.object(["reason": "clock", "server_time": .number(1000 - 7 * 60)]), lumiKeyId: "x", now: 1000)
        try expect(clock.contains("7 Min"), clock)
        try expect(RelayRules.authProblem(nil, lumiKeyId: "630dcd29", now: 0).contains("630dcd29"), "alter Server: Lumi-Kennung")
        try expect(RelayRules.isOlder("1.0.0", than: "1.1.0") && !RelayRules.isOlder("1.1.0", than: "1.1.0")
                   && !RelayRules.isOlder("1.10.0", than: "1.1.0"), "Versionsvergleich")
        let env = RelayRules.envFile(token: "t", chats: ["1"], key: keyB64, timeZone: "Europe/Berlin")
        try expect(env.contains("Schlüssel-Kennung 630dcd29"), "Kennung in der Einrichtungsdatei")
      },
      CheckCase("Relay: http nur im Heimnetz, Loopback, Tailscale, .local und .ts.net; sonst https; keine Zugangsdaten") {
        for ok in ["http://192.168.1.20:8740", "http://10.0.0.5:8740", "http://172.16.0.1", "http://172.31.255.1",
                   "http://127.0.0.1:8740", "http://localhost:8740", "http://100.64.0.1:8740", "http://100.127.255.254",
                   "http://relay.local:8740", "http://relay.tail1234.ts.net:8740", "http://[::1]:8740", "http://[fd7a:115c:a1e0::1]:8740",
                   "https://relay.example.com", "https://8.8.8.8:8740", " http://192.168.1.20:8740/ "] {
          try expect(RelayRules.problem(ok) == nil, "erlaubt: \(ok)")
        }
        for bad in ["http://relay.example.com", "http://8.8.8.8:8740", "http://172.32.0.1", "http://100.128.0.1", "http://100.63.0.1",
                    "http://192.168.1.20.evil.com", "http://2130706433", "http://localhost.evil.com", "http://ts.net.evil.com",
                    "ftp://192.168.1.20", "https://u:p@relay.example.com", "", "relay", "http://[2001:db8::1]"] {
          try expect(RelayRules.problem(bad) != nil, "abgelehnt: \(bad)")
        }
      },

      CheckCase("Relay: Zeitplan mit gleichen Regeln und Text, über Mitternacht, ohne ganztägig, abgelehnt und schon gesendet") {
        let s = TabySettings(connections: ConnectionSettings(telegramReminders: true, telegramReminderLead: 15))
        let now = LocalTime.parse("2026-10-12T08:00")!
        let events = [T.ev("e1", "Kundentermin Müller", "2026-10-12T08:10", end: "2026-10-12T08:55"),
                      T.ev("e2", "Später", "2026-10-12T09:00"), T.ev("e3", "Mitternacht", "2026-10-13T00:10"),
                      T.ev("a", "Ganztägig", "2026-10-12", allDay: true), T.ev("v", "Vorbei", "2026-10-12T07:50"),
                      CalendarEvent(id: "d", sourceId: "cal", title: "Abgelehnt", start: "2026-10-12T10:00", declined: true),
                      T.ev("s", "Gesendet", "2026-10-12T11:00")]
        let items = RelayRules.schedule(events, s, now: now, sent: ["cal|s|2026-10-12T11:00": "2026-10-12T11:00"], chats: [111])
        try expectEqual(items.map(\.key), ["cal|e1|2026-10-12T08:10", "cal|e2|2026-10-12T09:00", "cal|e3|2026-10-13T00:10"])
        try expectEqual(items[0].text, "In 10 Min: Kundentermin Müller · 08:10–08:55", "schon im Vorlauf: jetzt, mit Restzeit")
        try expectEqual(items[0].fireAt, Int(now.timeIntervalSince1970))
        try expectEqual(items[1].text, "In 15 Min: Später · 09:00")
        try expectEqual(items[2].fireAt, Int(LocalTime.parse("2026-10-12T23:55")!.timeIntervalSince1970), "23:55 für 00:10")
        try expect(items.allSatisfy { $0.chatIds == [111] }, "nur freigegebene Chats")
        var off = s; off.connections.telegramReminders = false
        try expect(RelayRules.schedule(events, off, now: now, sent: [:], chats: [111]).isEmpty, "Erinnerungen aus: leerer Zeitplan")
        let json = String(decoding: try JSONEncoder().encode(items[0]), as: UTF8.self)
        try expect(json.contains("\"fire_at\"") && json.contains("\"chat_ids\""), json)
      },

      CheckCase("Relay gesund: Lumi schiebt den Zeitplan (signiert, ohne Bot-Token) und sendet nicht selbst; übernimmt gesendete Schlüssel") {
        let r = try await rig()
        let meeting = T.ev("e1", "Kundentermin Müller", "2026-10-12T09:00", end: "2026-10-12T09:45")
        await r.svc.telegramReminderTick([meeting], r.svc.settings)
        try expectEqual(paths(r.relay), ["PUT /v1/schedule"])
        let put = r.relay.requests[0]
        try expectEqual(put.body?.arrayValue?.first?["key"]?.stringValue, "cal|e1|2026-10-12T09:00")
        try expectEqual(put.body?.arrayValue?.first?["chat_ids"]?.arrayValue?.first?.intValue, 111)
        try expectEqual(put.body?.arrayValue?.first?["text"]?.stringValue, "In 15 Min: Kundentermin Müller · 09:00–09:45")
        // Unverändert: nur Heartbeat nach 60 s, kein neuer Zeitplan; nach 10 Min wieder der Zeitplan.
        r.base.clock.advance(seconds: 30)
        await r.svc.telegramReminderTick([meeting], r.svc.settings)
        r.base.clock.advance(seconds: 31)
        await r.svc.telegramReminderTick([meeting], r.svc.settings)
        try expectEqual(paths(r.relay), ["PUT /v1/schedule", "POST /v1/heartbeat"])
        r.script.push(#"{"ok":true,"count":1,"sent":["cal|e1|2026-10-12T09:00"]}"#)
        r.base.clock.advance(seconds: 600)
        await r.svc.telegramReminderTick([meeting], r.svc.settings)
        await r.svc.telegramReminderTick([meeting], r.svc.settings)
        try expectEqual(paths(r.relay).suffix(2), ["PUT /v1/schedule", "PUT /v1/schedule"])
        try expect(r.relay.requests.last?.body?.arrayValue?.isEmpty == true, "vom Relay gesendet: nicht mehr im Zeitplan")
        // Signatur über Methode, Pfad mit Query, Zeit und Body; nie das Bot-Token.
        let hb = r.relay.requests[1]
        let comps = try expectNotNil(URLComponents(url: hb.url, resolvingAgainstBaseURL: false), "URL")
        try expect(comps.percentEncodedQuery?.hasPrefix("n=") == true, "Zufallswert gegen Wiederholung")
        let time = try expectNotNil(hb.header("X-Lumi-Time").flatMap { Int($0) }, "Zeit")
        try expectEqual(time, Int(LocalTime.parse("2026-10-12T08:01:01")!.timeIntervalSince1970))
        let expected = RelayRules.signature(key: Data(0..<32), method: "POST", path: comps.percentEncodedPath + "?" + (comps.percentEncodedQuery ?? ""),
                                            time: time, body: Data())
        try expectEqual(hb.header("X-Lumi-Sig"), expected)
        let everything = r.relay.requests.map { "\($0.url.absoluteString) \($0.headers) \($0.body?.jsonString() ?? "")" }.joined()
        try expect(!everything.contains(token) && !everything.contains("bottoken"), "Bot-Token geht nie an das Relay")
        // Rückfall: Relay weg. Der vom Relay gesendete Termin kommt von Lumi nicht nochmal.
        r.script.down = true
        r.base.clock.advance(seconds: 61)
        await r.svc.telegramReminderTick([meeting], r.svc.settings)
        r.base.clock.advance(seconds: 121)
        await r.svc.telegramReminderTick([meeting], r.svc.settings)
        try expect(r.svc.relay.fallback, "nach 2 Minuten Rückfall")
        r.base.clock.advance(seconds: 32 * 60)
        await r.svc.telegramReminderTick([meeting], r.svc.settings)
        try expect(T.sends(r.base.tele).isEmpty, "nichts doppelt: \(T.sends(r.base.tele))")
        // Ein anderer Termin, den das Relay nicht gesendet hat, kommt im Rückfall von Lumi.
        await r.svc.telegramReminderTick([meeting, T.ev("e2", "Neu", "2026-10-12T08:50")], r.svc.settings)
        try expectEqual(T.sends(r.base.tele), ["In 4 Min: Neu · 08:50"])
      },

      CheckCase("Relay: Rückfall auf eigenes getUpdates nach 2 Minuten, Rückgabe sobald es wieder antwortet; Erinnerungen dann wieder selbst") {
        let r = try await rig(tele: [.json(status: 200, body: #"{"ok":true,"result":[]}"#)])
        r.script.down = true
        let first = await r.svc.telegramLoopStep()
        try expect(!first, "Relay weg")
        try expect(!r.svc.relay.fallback && paths(r.base.tele).isEmpty, "noch kein eigener Abruf")
        try expect(r.svc.relayHealthy, "unter 2 Minuten gilt das Relay noch")
        r.base.clock.advance(seconds: 121)
        _ = await r.svc.telegramLoopStep()
        try expect(r.svc.relay.fallback && !r.svc.relayHealthy, "Rückfall")
        _ = await r.svc.telegramLoopStep()
        try expectEqual(paths(r.base.tele).map { $0.split(separator: "/").last.map(String.init) ?? "" }, ["getUpdates"], "Lumi holt selbst ab")
        try expectEqual(paths(r.relay).last, "POST /v1/heartbeat", "und klopft beim Relay an")
        // Eigene Erinnerung im Rückfall.
        let soon = T.ev("e9", "Gleich", "2026-10-12T08:12")
        await r.svc.telegramReminderTick([soon], r.svc.settings)
        try expectEqual(T.sends(r.base.tele), ["In 10 Min: Gleich · 08:12"])
        // Relay wieder da: Übergabe.
        r.script.down = false
        _ = await r.svc.telegramLoopStep()
        try expect(!r.svc.relay.fallback && r.svc.relayHealthy, "zurückgegeben")
        let teleBefore = r.base.tele?.requests.count ?? 0
        _ = await r.svc.telegramLoopStep()
        try expectEqual(paths(r.relay).last, "GET /v1/inbox", "zieht wieder vom Relay")
        try expectEqual(r.base.tele?.requests.count ?? 0, teleBefore, "kein eigenes getUpdates mehr")
        // Ohne Relay-Schalter: wie bisher.
        var s = r.svc.settings.connections; s.relayEnabled = false
        _ = await r.svc.updateSettings(SettingsPatch(connections: s), apiKey: nil)
        r.svc.telegramTask?.cancel(); r.svc.telegramTask = nil
        _ = await r.svc.telegramLoopStep()
        try expectEqual(paths(r.base.tele).last.map { String($0.split(separator: "/").last ?? "") }, "getUpdates")
      },

      CheckCase("Relay-Eingang: Nachrichten laufen durch handleTelegramMessage (Freigabe, PIN, Lesen) und werden quittiert") {
        let r = try await rig(model: [StubServer.toolCall("remember_fact", #"{"text":"Anna mag Tee"}"#), StubServer.text("Gemerkt."),
                                      StubServer.toolCall("remember_fact", #"{"text":"Ben mag Kaffee"}"#), StubServer.text("Bitte bestätigen.")],
                              reminders: false, pin: true)
        try expect(r.svc.storeTelegramPin(T.pin).isOk, "PIN")
        r.script.push(#"""
          [{"update_id":5,"chat_id":111,"message_id":77,"text":"PIN \#(T.pin) merk dir: Anna mag Tee","forwarded":false,"date":1,"reply_to_key":null},
           {"update_id":6,"chat_id":999,"message_id":78,"text":"psst","forwarded":false,"date":1,"reply_to_key":null},
           {"update_id":7,"chat_id":111,"message_id":79,"text":"merk dir: Ben mag Kaffee","forwarded":false,"date":1,"reply_to_key":null}]
          """#)
        let pulled = await r.svc.relayPullOnce(wait: 0)
        try expect(pulled, "gezogen")
        try expectEqual(paths(r.relay), ["GET /v1/inbox", "POST /v1/inbox/ack", "POST /v1/inbox/ack", "POST /v1/inbox/ack"])
        try expectEqual(r.relay.requests.compactMap { $0.body?["up_to"]?.intValue }, [5, 6, 7])
        try expectEqual(try r.svc.store.memories.list().map(\.text), ["Anna mag Tee"], "mit PIN ohne Karte")
        try expectEqual(r.svc.pending.count, 1, "ohne PIN wartet die Karte am Mac")
        let tele = try expectNotNil(r.base.tele, "Stub")
        let del = tele.requests.filter { C.path($0) == "deleteMessage" }
        try expectEqual(del.first?.body?["message_id"]?.intValue, 77, "PIN-Nachricht direkt bei Telegram gelöscht")
        try expect(tele.requests.allSatisfy { $0.body?["chat_id"]?.intValue != 999 }, "nichts an den Fremden")
        try expectEqual(r.svc.telegramLastUnknown?.id, "999")
        let model = (r.base.model?.requests ?? []).compactMap { $0.body?.jsonString() }.joined()
        try expect(!model.contains(T.pin), "PIN nicht beim Modell")
      },

      CheckCase("Relay-Einrichtungsdatei: nur Token, Chats, Schlüssel und Zone, Rechte 0600, ersetzt alte Datei; alte Einstellungen lesen sich") {
        let r = try await rig()
        try expect(r.svc.storeTelegramPin("58291736").isOk, "andere Geheimnisse da")
        _ = r.svc.renewIncomingToken()
        let path = CheckTemp.root.appendingPathComponent("relay-\(UUID().uuidString).env")
        defer { try? FileManager.default.removeItem(at: path) }
        try "alt".write(to: path, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: path.path)
        try expect(r.svc.writeRelaySetupFile(to: path).isOk, "gesichert")
        let perms = try FileManager.default.attributesOfItem(atPath: path.path)[.posixPermissions] as? Int
        try expectEqual(perms, 0o600)
        let text = try String(contentsOf: path, encoding: .utf8)
        let keys = text.split(separator: "\n").filter { !$0.hasPrefix("#") }.map { String($0.split(separator: "=").first ?? "") }
        try expectEqual(keys, ["TELEGRAM_BOT_TOKEN", "ALLOWED_CHAT_IDS", "RELAY_KEY", "TZ"])
        try expect(text.contains("TELEGRAM_BOT_TOKEN=\(token)\n") && text.contains("ALLOWED_CHAT_IDS=111\n")
                   && text.contains("RELAY_KEY=\(keyB64)\n"), text)
        let pinHash = try expectNotNil(try r.svc.connectionSecret(TelegramPin.account).get(), "Hash")
        let incoming = try expectNotNil(r.svc.readIncomingToken(), "Token")
        try expect(!text.contains(pinHash) && !text.contains(incoming) && !text.contains("58291736"), "keine weiteren Geheimnisse")
        // Ohne Schlüssel wird einer erzeugt; ohne Token gibt es keine Datei.
        try r.svc.connectionSecret(RelayRules.keyAccount).delete()
        try expect(r.svc.writeRelaySetupFile(to: path).isOk && r.svc.relayKey?.count == 32, "Schlüssel erzeugt")
        _ = r.svc.storeTelegramToken("")
        try expect(!r.svc.writeRelaySetupFile(to: path).isOk, "ohne Token keine Datei")
        // Alte Einstellungen ohne Relay-Felder.
        let old = try JSONDecoder().decode(ConnectionSettings.self, from: Data(#"{"telegramEnabled":true,"telegramReminders":true}"#.utf8))
        try expect(!old.relayEnabled && old.relayURL.isEmpty && old.telegramReminders, "Standardwerte")
        // Verbindung testen ohne Server: verständlicher Fehler, nichts gespeichert.
        let test = await r.svc.runRelayTest(url: "http://relay.example.com")
        try expectEqual(test.errorMessage,
                        "http nur im Heimnetz oder über Tailscale, sonst https.")
      },
    ]
  }
}
