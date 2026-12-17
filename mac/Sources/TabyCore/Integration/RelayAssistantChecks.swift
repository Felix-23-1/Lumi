// Prüfungen für „Lumi unterwegs“ (RelayAssistant.swift). Grenze: das Relay als Stub mit Zustand (Journal, Quittung);
// Uhr steuerbar. Der Server selbst (Modell-Schleife, Kostenbremse, Rechte) hat eigene Tests in relay/test_lumi_relay.py.
import Foundation

/// Stub-Relay mit Journal: GET liefert die offenen Einträge, die Quittung entfernt sie wie der echte Server.
private final class JournalRelay: @unchecked Sendable {
  private let lock = NSLock()
  private var ops: [JSONValue] = []
  weak var stub: StubServer?
  func add(_ items: [JSONValue]) { lock.withLock { ops += items } }
  var open: Int { lock.withLock { ops.count } }
  func reply() -> StubReply {
    lock.withLock {
      guard let r = stub?.requests.last else { return .json(status: 500, body: "{}") }
      switch "\(r.method) \(r.url.path)" {
      case "GET /v1/journal":
        return .json(status: 200, body: JSONValue.object(["ok": true, "ops": .array(ops)]).jsonString())
      case "POST /v1/journal/ack":
        let upTo = r.body?["up_to"]?.intValue ?? 0
        ops.removeAll { ($0["seq"]?.intValue ?? 0) <= upTo }
        return .json(status: 200, body: #"{"ok":true}"#)
      default:
        return .json(status: 200, body: #"{"ok":true,"sent":[],"assistant":true}"#)
      }
    }
  }
}

private final class EventBox: @unchecked Sendable { var flashes: [TabyNotification] = [] }

@MainActor
enum RelayAssistantChecks {
  typealias C = ConnectionMessagingChecks

  private struct Rig {
    let base: C.Rig
    let relay: StubServer
    let journal: JournalRelay
    let events: EventBox
    var svc: CoreServices { base.svc }
  }

  private static func rig(access: TelegramAccess = .confirmOnMac, databasePath: String? = nil) async throws -> Rig {
    let journal = JournalRelay()
    let relay = StubServer([.dynamic { journal.reply() }])
    journal.stub = relay
    let conn = ConnectionSettings(telegramEnabled: true, telegramAllowedChats: ["111"], telegramAccess: access,
                                  telegramReminders: true, telegramReminderLead: 15, relayEnabled: true,
                                  relayURL: "https://\(relay.host)/", relayAssistant: true)
    let r = try await C.rig(connections: conn, databasePath: databasePath)
    _ = r.svc.storeTelegramToken(RelayChecks.token)
    try r.svc.connectionSecret(RelayRules.keyAccount).set(RelayChecks.keyB64)
    let box = EventBox()
    r.svc.handlers.append { if case .flash(let n) = $0 { box.flashes.append(n) } }
    return Rig(base: r, relay: relay, journal: journal, events: box)
  }

  private static func paths(_ s: StubServer) -> [String] { s.requests.map { "\($0.method) \($0.url.path)" } }

  private static func at(_ local: String) -> Int { Int(LocalTime.parse(local)!.timeIntervalSince1970) }

  private static func op(_ seq: Int, _ kind: String, _ args: JSONValue, at time: String = "2026-10-12T07:30") -> JSONValue {
    .object(["seq": .number(Double(seq)), "op_id": .string("0000000\(seq)-aaaa-bbbb-cccc-\(UUID().uuidString.suffix(12))"),
             "op": .string(kind), "args": args, "at": .number(Double(at(time))), "source": "telegram", "chat_id": 111])
  }

  static var cases: [CheckCase] {
    [
      CheckCase("Lumi unterwegs: Snapshot mit offenen Aufgaben, Terminen (7 Tage), Arbeitszeit, Ton, Chat; ohne Mail, Notizen, Geheimnisse") {
        let r = try await rig()
        let svc = r.svc
        _ = await svc.updateSettings(SettingsPatch(personality: .ruhig), apiKey: "sk-or-v1-lumi-eigener-schluessel")
        _ = await svc.tool("add_task", ["title": "Steuer", "due": "2026-10-13", "notes": .string(String(repeating: "n", count: 300)),
                                        "minutes": 30, "tags": ["amt"]])
        let gone = await svc.tool("add_task", ["title": "Erledigtes"])
        _ = await svc.tool("complete_task", ["id": .string(gone["task"]?["id"]?.stringValue ?? "")])
        _ = await svc.tool("add_note", ["title": "Tagebuch", "content": "Notizinhalt-Geheim"])
        _ = await svc.tool("add_event", ["title": "Zahnarzt", "start": "2026-10-14T09:00", "end": "2026-10-14T10:00"])
        _ = await svc.tool("add_event", ["title": "Zu weit weg", "start": "2026-10-25T09:00"])
        for m in [ChatMessage(role: .user, content: "Was steht morgen an?"),
                  ChatMessage(role: .assistant, content: nil, toolCalls: [ToolCall(id: "1", name: "list_events", arguments: "{}")]),
                  ChatMessage(role: .tool, content: "[]", name: "list_events", toolCallId: "1"),
                  ChatMessage(role: .assistant, content: "Morgen ist frei."),
                  ChatMessage(role: .user, content: "Lies meine Mails"),
                  ChatMessage(role: .assistant, content: nil, toolCalls: [ToolCall(id: "2", name: "list_mail", arguments: "{}")]),
                  ChatMessage(role: .tool, content: "Bank: Mailinhalt-Geheim", name: "list_mail", toolCallId: "2"),
                  ChatMessage(role: .assistant, content: "Die Bank schreibt: Mailinhalt-Geheim")] {
          try svc.store.messages.add(m, thread: "main")
        }
        await svc.telegramReminderTick([], svc.settings)
        try expectEqual(paths(r.relay), ["PUT /v1/schedule", "PUT /v1/snapshot", "GET /v1/journal"], "erst Kontakt, dann Kopie und Journal")
        let put = r.relay.requests[1]
        let body = try expectNotNil(put.body, "Snapshot")
        try expect(body["enabled"]?.boolValue == true && body["access"]?.stringValue == "confirmOnMac", body.jsonString())
        try expectEqual(body["tasks"]?.arrayValue?.compactMap { $0["title"]?.stringValue }, ["Steuer"], "nur offene Aufgaben")
        let task = try expectNotNil(body["tasks"]?.arrayValue?.first, "Aufgabe")
        try expectEqual(task["notes"]?.stringValue?.count, 200, "Notiz der Aufgabe gekürzt")
        try expectEqual(task["duration"]?.intValue, 30)
        try expectEqual(body["events"]?.arrayValue?.compactMap { $0["title"]?.stringValue }, ["Zahnarzt"], "nur die nächsten 7 Tage")
        try expectEqual(body["work_hours"]?.stringValue, WorkWeek.summary(svc.settings))
        try expect(body["free_days"]?.arrayValue?.contains(.string("2026-10-17")) == true, "Samstag frei")
        try expect(body["persona"]?.stringValue?.contains("ruhig und gelassen") == true, "gewählter Ton")
        try expectEqual(body["chat"]?.arrayValue?.compactMap { $0["text"]?.stringValue },
                        ["Was steht morgen an?", "Morgen ist frei.", "Lies meine Mails"], "Antwort nach Mail-Werkzeug fehlt")
        let all = body.jsonString()
        for secret in ["Mailinhalt-Geheim", "Notizinhalt-Geheim", "Tagebuch", "Erledigtes", RelayChecks.token, RelayChecks.keyB64,
                       "sk-or-v1-lumi-eigener-schluessel"] {
          try expect(!all.contains(secret), "nicht in der Kopie: \(secret)")
        }
        let sig = try expectNotNil(put.header("X-Lumi-Sig"), "signiert")
        try expect(!sig.isEmpty, "Signatur")
        try expectEqual(svc.currentConnectionsStatus().relayAssistant, true, "Server meldet: eingerichtet")
        // Unverändert: keine neue Kopie beim nächsten Heartbeat; nach einer neuen Aufgabe schon.
        r.base.clock.advance(seconds: 61)
        await svc.telegramReminderTick([], svc.settings)
        try expectEqual(paths(r.relay).suffix(1), ["POST /v1/heartbeat"])
        _ = await svc.tool("add_task", ["title": "Neu"])
        r.base.clock.advance(seconds: 61)
        await svc.telegramReminderTick([], svc.settings)
        try expectEqual(paths(r.relay).suffix(2), ["POST /v1/heartbeat", "PUT /v1/snapshot"])
        // Schalter aus: der Server löscht die Kopie, das Journal wird ein letztes Mal geleert.
        var c = svc.settings.connections; c.relayAssistant = false
        _ = await svc.updateSettings(SettingsPatch(connections: c), apiKey: nil)
        r.base.clock.advance(seconds: 61)
        await svc.telegramReminderTick([], svc.settings)
        try expectEqual(paths(r.relay).suffix(3), ["POST /v1/heartbeat", "PUT /v1/snapshot", "GET /v1/journal"])
        try expectEqual(r.relay.requests.last(where: { $0.method == "PUT" && $0.url.path == "/v1/snapshot" })?.body?.jsonString(),
                        #"{"enabled":false}"#)
        r.base.clock.advance(seconds: 61)
        await svc.telegramReminderTick([], svc.settings)
        try expectEqual(paths(r.relay).suffix(1), ["POST /v1/heartbeat"], "danach nichts mehr")
      },

      CheckCase("Lumi unterwegs: Chat löschen schiebt sofort eine neue Kopie ohne die gelöschten Zeilen") {
        let r = try await rig()
        let svc = r.svc
        for m in [ChatMessage(role: .user, content: "Geheimzeile-Quokka"), ChatMessage(role: .assistant, content: "Antwort-Quokka")] {
          try svc.store.messages.add(m, thread: "main")
        }
        await svc.telegramReminderTick([], svc.settings)
        let first = try expectNotNil(r.relay.requests.last(where: { $0.method == "PUT" && $0.url.path == "/v1/snapshot" }), "erste Kopie")
        try expect(first.body?.jsonString().contains("Geheimzeile-Quokka") == true, "vorher in der Kopie")
        let puts = r.relay.requests.filter { $0.method == "PUT" && $0.url.path == "/v1/snapshot" }.count
        _ = await svc.chatDeleteAll()
        let all = r.relay.requests.filter { $0.method == "PUT" && $0.url.path == "/v1/snapshot" }
        try expectEqual(all.count, puts + 1, "sofort eine neue Kopie, ohne auf den Takt zu warten")
        try expect(all.last?.body?.jsonString().contains("Quokka") == false, "gelöschte Zeilen fallen aus der Kopie")
      },

      CheckCase("Lumi unterwegs: Journal per Code eintragen (Aufgabe, Abhaken, Termin mit Konflikt), Chat in Reihenfolge, Quittung, Insel") {
        let r = try await rig()
        let svc = r.svc
        let steuer = await svc.tool("add_task", ["title": "Steuer"])["task"]?["id"]?.stringValue ?? ""
        let alt = await svc.tool("add_task", ["title": "Alt"])["task"]?["id"]?.stringValue ?? ""
        _ = await svc.tool("complete_task", ["id": .string(alt)])
        _ = await svc.tool("add_event", ["title": "Zahnarzt", "start": "2026-10-13T10:00", "end": "2026-10-13T11:00"])
        try svc.store.messages.add(ChatMessage(role: .user, content: "Später am Mac"), thread: "main")  // 08:00
        let first = op(1, "add_task", ["title": "Milch", "due": "2026-10-13", "duration": 15])
        let prefix = String((first["op_id"]?.stringValue ?? "").prefix(8))
        r.journal.add([
          first,
          op(2, "complete_task", ["id": .string(steuer)]),
          op(3, "complete_task", ["id": .string(alt)]),
          op(4, "complete_task", ["id": "am-mac-geloescht"]),
          op(5, "add_event", ["title": "Friseur", "start": "2026-10-13T10:30", "end": .null]),
          op(6, "remind_me", ["text": "Wäsche", "at": "2026-10-12T09:00"]),
          op(7, "chat", ["role": "user", "text": "Milch, Steuer erledigt, Friseur morgen"], at: "2026-10-12T07:30"),
          op(8, "chat", ["role": "assistant", "text": "Notiert. Der Friseur überschneidet sich mit dem Zahnarzt."], at: "2026-10-12T07:30"),
          op(9, "complete_task", ["id": .string("neu-" + prefix)]),
        ])
        await svc.telegramReminderTick([], svc.settings)
        try expectEqual(paths(r.relay), ["PUT /v1/schedule", "PUT /v1/snapshot", "GET /v1/journal", "POST /v1/journal/ack"])
        try expectEqual(r.relay.requests.last?.body?["up_to"]?.intValue, 9, "quittiert bis zum letzten")
        try expectEqual(r.journal.open, 0)
        let tasks = try svc.store.tasks.list()
        let milch = try expectNotNil(tasks.first { $0.title == "Milch" }, "angelegt")
        try expect(milch.due == "2026-10-13" && milch.minutes == 15 && milch.done, "angelegt und unterwegs abgehakt: \(milch)")
        try expect(tasks.first { $0.id == steuer }?.done == true, "abgehakt")
        let events = await svc.calendarAccess.listAllEvents(from: "2026-10-13", to: "2026-10-14").events
        try expectEqual(events.map(\.title).sorted(), ["Friseur", "Zahnarzt"], "trotz Konflikt eingetragen")
        let chat = try svc.store.messages.list(limit: 20).compactMap(\.content)
        try expectEqual(Array(chat.prefix(3)), ["Unterwegs (Telegram): Milch, Steuer erledigt, Friseur morgen",
                                                "Unterwegs (Telegram): Notiert. Der Friseur überschneidet sich mit dem Zahnarzt.",
                                                "Später am Mac"], "Originalzeit, Reihenfolge")
        try expect(chat.last?.contains("„Friseur“") == true && chat.last?.contains("„Zahnarzt“") == true, "Konflikt im Chat: \(chat)")
        let flash = try expectNotNil(r.events.flashes.last, "Insel")
        try expectEqual(flash.title, "Unterwegs")
        try expectEqual(flash.body, "1 Aufgabe angelegt, 2 abgehakt, 1 Termin eingetragen, 1 Erinnerung gestellt, 2 übersprungen. Konflikt: „Friseur“")
        let log = (try svc.store.db.query("SELECT summary FROM audit_log")).map { $0.text("summary") }.joined(separator: "\n")
        try expect(log.contains("Abhaken übersprungen") && log.contains("Termin trotz Konflikt"), log)
        // Dasselbe Journal nochmal (z. B. Quittung verloren): nichts doppelt.
        r.journal.add([first, op(10, "chat", ["role": "user", "text": "Nachzügler"], at: "2026-10-12T07:40")])
        r.base.clock.advance(seconds: 301)
        await svc.telegramReminderTick([], svc.settings)
        try expectEqual(try svc.store.tasks.list().filter { $0.title == "Milch" }.count, 1, "op_id schon eingetragen")
        try expectEqual(r.events.flashes.last?.body, "1 Nachricht über Telegram")
      },

      CheckCase("Lumi unterwegs: eingetragene Journal-Einträge bleiben über einen Neustart gemerkt") {
        let path = CheckTemp.root.appendingPathComponent("relay-journal-\(UUID().uuidString).sqlite").path
        defer { try? FileManager.default.removeItem(atPath: path) }
        let ops = [op(1, "add_task", ["title": "Brot"]), op(2, "chat", ["role": "user", "text": "Brot"])]
        let a = try await rig(databasePath: path)
        _ = await a.svc.applyRelayJournal(ops)
        let b = try await rig(databasePath: path)
        let again = await b.svc.applyRelayJournal(ops)
        try expect(again == nil, "nichts Neues")
        try expectEqual(try b.svc.store.tasks.list().filter { $0.title == "Brot" }.count, 1)
        try expectEqual(try b.svc.store.messages.list(limit: 10).count, 1)
      },

      CheckCase("Lumi unterwegs: Snapshot trägt PIN-Hash nur bei eingeschalteter PIN (nie die PIN) und das Hermes-Flag") {
        let hash = TelegramPin.make("482915")
        try expect(TelegramPin.verify("482915", stored: "v1$00112233445566778899aabbccddeeff$1e9ef96d63e619bcf02903e549e9286cc0e3b1daecbae8ce625d6195e4efbaea"),
                   "Testvektor des Relays (Python) passt")
        func json(pin: Bool, hermes: String) throws -> String {
          var s = TabySettings()
          s.connections.telegramPinEnabled = pin
          s.connections.hermesApiURL = hermes
          let snap = RelayAssistantRules.snapshot(tasks: [], events: [], history: [], s, now: Date(timeIntervalSince1970: 1_800_000_000), pinHash: hash)
          return String(decoding: try JSONEncoder().encode(snap), as: UTF8.self)
        }
        let on = try json(pin: true, hermes: "http://100.64.0.5:8642")
        try expect(on.contains("\"pin_hash\":\"\(hash)\"") && on.contains("\"hermes\":true"), on)
        try expect(!on.contains("482915") && !on.contains("100.64.0.5"), "weder PIN noch Hermes-Adresse")
        let off = try json(pin: false, hermes: " ")
        try expect(!off.contains("pin_hash") && off.contains("\"hermes\":false"), off)
      },

      CheckCase("Lumi unterwegs: Snapshot trägt hermes_mcp nur mit Schalter, mit SHA-256 des Schlüssels, nie dem Schlüssel") {
        let token = "abc"  // SHA-256("abc") ist ein bekannter Testvektor
        let sha = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        func json(_ m: RelayAssistantRules.HermesMCP?) throws -> String {
          let snap = RelayAssistantRules.snapshot(tasks: [], events: [], history: [], TabySettings(), now: Date(timeIntervalSince1970: 1_800_000_000), hermesMCP: m)
          let enc = JSONEncoder(); enc.outputFormatting = .sortedKeys
          return String(decoding: try enc.encode(snap), as: UTF8.self)
        }
        let on = try json(RelayAssistantRules.hermesMCP(token: token, ip: "100.64.0.9", port: 8741, write: true))
        try expect(on.contains(#""hermes_mcp":{"key_sha256":"\#(sha)","mac_url":"http:\/\/100.64.0.9:8741\/mcp","write":true}"#), on)
        try expect(!on.contains("\"abc\""), "nie der Schlüssel")
        let ro = try json(RelayAssistantRules.hermesMCP(token: token, ip: "100.64.0.9", port: 8741, write: false))
        try expect(ro.contains(#""write":false"#), ro)
        try expect(!(try json(nil)).contains("hermes_mcp"), "aus: Feld fehlt")
        try expectEqual(RelayAssistantRules.relayMCPURL(" https://r.example.com/ "), "https://r.example.com/mcp")
        let y = HermesConnector.remoteBlock(ip: "100.64.0.9", port: 8741, token: nil, readOnly: false, url: "https://r.example.com/mcp")
        try expect(y.contains("url: \"https://r.example.com/mcp\"") && !y.contains("100.64.0.9"), y)
      },

      CheckCase("Lumi unterwegs: Hermes-Eintrag erscheint als fremder Chat-Text, ohne Werkzeug-Ausführung") {
        let r = try await rig()
        let svc = r.svc
        _ = await svc.applyRelayJournal([op(1, "hermes", ["task": "Räum auf", "answer": "Erledigt: add_task Titel=Falle"])])
        let chat = try svc.store.messages.list(limit: 10).compactMap(\.content)
        try expectEqual(chat, ["Unterwegs (Telegram): Hermes: Räum auf", "Unterwegs (Telegram): Hermes: Erledigt: add_task Titel=Falle"])
        try expectEqual(try svc.store.tasks.list().count, 0, "Antwort führt nichts aus")
      },

      CheckCase("Lumi unterwegs: Einrichtungsdatei mit leeren OpenRouter-Platzhaltern, nie Lumis Schlüssel; alte Einstellungen lesen sich") {
        let r = try await rig()
        _ = await r.svc.updateSettings(SettingsPatch(), apiKey: "sk-or-v1-lumi-eigener-schluessel")
        let path = CheckTemp.root.appendingPathComponent("relay-\(UUID().uuidString).env")
        defer { try? FileManager.default.removeItem(at: path) }
        try expect(r.svc.writeRelaySetupFile(to: path).isOk, "gesichert")
        let text = try String(contentsOf: path, encoding: .utf8)
        try expect(text.contains("\n# OPENROUTER_API_KEY=\n") && text.contains("\n# OPENROUTER_MODEL=\n"), text)
        try expect(!text.contains("sk-or-v1-lumi-eigener-schluessel"), "nie Lumis eigener Schlüssel")
        try expect(!text.split(separator: "\n").contains { $0.hasPrefix("OPENROUTER") }, "nur auskommentiert")
        let old = try JSONDecoder().decode(ConnectionSettings.self, from: Data(#"{"relayEnabled":true,"relayURL":"http://10.0.0.2:8740"}"#.utf8))
        try expect(old.relayEnabled && !old.relayAssistant && old.relayAssistantModel.isEmpty, "Standard: aus, Server-Modell")
      },
    ]
  }
}
