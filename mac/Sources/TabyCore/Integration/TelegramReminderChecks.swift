// Prüfungen für Termin-Erinnerungen per Telegram und die Sicherheits-PIN.
// Grenzen: Telegram-HTTP und Modell als Stub (wie ConnectionMessagingChecks), Uhr steuerbar, Datenbank für den Neustart in einer Datei.
import Foundation

private final class TgFlashBox: @unchecked Sendable { var items: [TabyNotification] = [] }

@MainActor
enum TelegramReminderChecks {
  typealias C = ConnectionMessagingChecks

  static let teamsLink = "https://teams.microsoft.com/l/meetup-join/19%3ameeting_abc"
  static let pin = "4711"

  static func ev(_ id: String, _ title: String, _ start: String, end: String? = nil, allDay: Bool = false, notes: String? = nil) -> CalendarEvent {
    CalendarEvent(id: id, sourceId: "cal", title: title, start: start, end: end, allDay: allDay, notes: notes)
  }

  static func sends(_ r: StubServer?) -> [String] {
    (r?.requests ?? []).filter { C.path($0) == "sendMessage" }.compactMap { $0.body?["text"]?.stringValue }
  }

  static func conn(_ access: TelegramAccess = .confirmOnMac, reminders: Bool = true, pin: Bool = false) -> ConnectionSettings {
    ConnectionSettings(telegramEnabled: true, telegramAllowedChats: ["111"], telegramAccess: access,
                       telegramReminders: reminders, telegramReminderLead: 15, telegramPinEnabled: pin)
  }

  /// Rig mit gesetzter PIN und Token.
  static func pinRig(model: [StubReply], tele: [StubReply], access: TelegramAccess = .confirmOnMac) async throws -> C.Rig {
    let r = try await C.rig(model: model, tele: tele, connections: conn(access, reminders: false, pin: true))
    _ = r.svc.storeTelegramToken("1:x")
    try expect(r.svc.storeTelegramPin(pin).isOk, "PIN gesetzt")
    return r
  }

  static var cases: [CheckCase] {
    [
      CheckCase("Telegram-Erinnerung: genau einmal zur Vorlaufzeit, mit Link, nach Neustart nicht nochmal, alte Schlüssel verfallen") {
        let db = CheckTemp.root.appendingPathComponent("tgrem-\(UUID().uuidString).sqlite").path
        defer { try? FileManager.default.removeItem(atPath: db) }
        let meeting = ev("e1", "Kundentermin Müller", "2026-10-12T08:10", end: "2026-10-12T08:55", notes: "Einwahl: \(teamsLink).")
        let later = ev("e2", "Später", "2026-10-12T09:00")
        let r = try await C.rig(tele: [C.sendOk], connections: conn(), databasePath: db)
        _ = r.svc.storeTelegramToken("1:x")
        // 08:00: der Termin um 08:10 liegt im Vorlauf, der um 09:00 nicht.
        await r.svc.telegramReminderTick([meeting, later], r.svc.settings)
        try expectEqual(sends(r.tele), ["In 10 Min: Kundentermin Müller · 08:10–08:55 · Teams-Link: \(teamsLink)"], "Format")
        try expectEqual(r.tele?.requests.first?.body?["chat_id"]?.intValue, 111)
        r.clock.advance(seconds: 30)
        await r.svc.telegramReminderTick([meeting, later], r.svc.settings)
        try expectEqual(sends(r.tele).count, 1, "nicht nochmal im nächsten Takt")
        // Zweiter Termin kommt im Vorlauf dran, der erste bleibt still.
        r.clock.advance(seconds: 45 * 60)
        await r.svc.telegramReminderTick([meeting, later], r.svc.settings)
        try expectEqual(sends(r.tele).count, 2, "zweiter Termin")
        try expect(sends(r.tele)[1].hasPrefix("In "), sends(r.tele)[1])
        // Neustart: neue Instanz auf derselben Datenbank (Uhr wieder auf 08:00) schickt den ersten Termin nicht nochmal.
        let again = try await C.rig(tele: [C.sendOk], connections: conn(), databasePath: db)
        _ = again.svc.storeTelegramToken("1:x")
        await again.svc.telegramReminderTick([meeting], again.svc.settings)
        try expect(sends(again.tele).isEmpty, "nach Neustart nichts doppelt")
        // Ohne Schalter nichts.
        let off = try await C.rig(tele: [C.sendOk], connections: conn(reminders: false))
        _ = off.svc.storeTelegramToken("1:x")
        await off.svc.telegramReminderTick([meeting], off.svc.settings)
        try expect(sends(off.tele).isEmpty, "Schalter aus")
        // Alte Schlüssel (> 1 Tag nach Beginn) werden beim nächsten Takt entfernt.
        _ = try r.svc.store.db.run("INSERT OR REPLACE INTO app_settings (key, value) VALUES (?, ?)",
                                   [.text(TelegramReminderRules.sentKey), .text(#"{"cal|old|2026-10-01T09:00":"2026-10-01T09:00","cal|e1|2026-10-12T08:10":"2026-10-12T08:10"}"#)])
        await r.svc.telegramReminderTick([], r.svc.settings)
        let rows = try r.svc.store.db.query("SELECT value FROM app_settings WHERE key = ?", [.text(TelegramReminderRules.sentKey)])
        let kept = rows.first?.text("value") ?? ""
        try expect(!kept.contains("old") && kept.contains("e1"), "gepflegt: \(kept)")
      },

      CheckCase("Telegram-Erinnerung: ganztägig, vorbei, zu früh und freie Tage werden übersprungen") {
        let r = try await C.rig(tele: [C.sendOk], connections: conn())
        _ = r.svc.storeTelegramToken("1:x")
        let skipped = [ev("a", "Ganztägig", "2026-10-12", allDay: true), ev("b", "Vorbei", "2026-10-12T07:57"),
                       ev("c", "Morgen früh", "2026-10-12T08:20"), ev("d", "Gestern", "2026-10-11T08:05")]
        await r.svc.telegramReminderTick(skipped, r.svc.settings)
        try expect(sends(r.tele).isEmpty, "nichts davon: \(sends(r.tele))")
        // Gerade begonnen (unter 2 Minuten) wird noch gemeldet.
        await r.svc.telegramReminderTick([ev("e", "Gerade los", "2026-10-12T07:59")], r.svc.settings)
        try expectEqual(sends(r.tele), ["Jetzt: Gerade los · 07:59"], "Beginn vor 1 Min")
        // Urlaub: wie die Termin-Karte der Insel still, wenn „ruhiger Arbeitskalender“ gilt.
        let quiet = try await C.rig(tele: [C.sendOk], connections: conn())
        _ = quiet.svc.storeTelegramToken("1:x")
        _ = await quiet.svc.updateSettings(SettingsPatch(freeDays: FreeDays(vacations: ["2026-10-12..2026-10-12"], quietWorkCalendar: true)), apiKey: nil)
        await quiet.svc.telegramReminderTick([ev("f", "Im Urlaub", "2026-10-12T08:10")], quiet.svc.settings)
        try expect(sends(quiet.tele).isEmpty, "freier Tag")
      },

      CheckCase("Telegram-Erinnerung: abgelehnte Einladungen werden nicht erinnert") {
        let r = try await C.rig(tele: [C.sendOk], connections: conn())
        _ = r.svc.storeTelegramToken("1:x")
        let declined = CalendarEvent(id: "d", sourceId: "cal", title: "Abgelehnt", start: "2026-10-12T08:10", declined: true)
        let unknown = CalendarEvent(id: "u", sourceId: "cal", title: "Offen", start: "2026-10-12T08:10", declined: nil)
        await r.svc.telegramReminderTick([declined, unknown], r.svc.settings)
        try expectEqual(sends(r.tele), ["In 10 Min: Offen · 08:10"], "nur der nicht abgelehnte")
      },

      CheckCase("Telegram-Erinnerung: Termin kurz nach Mitternacht kommt um 23:55 (Takt schaut über den Tag hinaus)") {
        let r = try await C.rig(tele: [C.sendOk], connections: conn())
        _ = r.svc.storeTelegramToken("1:x")
        r.clock.advance(seconds: 15 * 3600 + 50 * 60)  // 23:50
        let added = await r.svc.addEvent(AddEventRequest(event: NewEvent(title: "Mitternacht", start: "2026-10-13T00:10",
                                                                         end: "2026-10-13T00:40")))
        if case .ok = added {} else { try expect(false, "Termin nicht angelegt: \(added)") }
        let window = await r.svc.reminderWindowEvents()
        try expect(window.contains { $0.title == "Mitternacht" }, "Fenster reicht über Mitternacht: \(window.map(\.start))")
        await r.svc.telegramReminderTick(window, r.svc.settings)
        try expect(sends(r.tele).isEmpty, "23:50 noch zu früh")
        r.clock.advance(seconds: 5 * 60)
        await r.svc.telegramReminderTick(await r.svc.reminderWindowEvents(), r.svc.settings)
        try expectEqual(sends(r.tele), ["In 15 Min: Mitternacht · 00:10–00:40"])
      },

      CheckCase("Telegram-Erinnerung: gescheitertes Senden nach 30 s, 2 Min, 5 Min nochmal, höchstens 3 Versuche, nur vor Beginn") {
        let db = CheckTemp.root.appendingPathComponent("tgretry-\(UUID().uuidString).sqlite").path
        defer { try? FileManager.default.removeItem(atPath: db) }
        let meeting = ev("e1", "Kundentermin", "2026-10-12T08:10")
        let r = try await C.rig(tele: [.transportError(.notConnectedToInternet), C.sendOk], connections: conn(), databasePath: db)
        _ = r.svc.storeTelegramToken("1:x")
        @MainActor func tries(_ s: StubServer?) -> Int { (s?.requests ?? []).filter { C.path($0) == "sendMessage" }.count }
        await r.svc.telegramReminderTick([meeting], r.svc.settings)
        try expectEqual(tries(r.tele), 1, "erster Versuch scheitert")
        await r.svc.telegramReminderTick([meeting], r.svc.settings)
        try expectEqual(tries(r.tele), 1, "wartet 30 s")
        // Neustart: der Versuch ist gemerkt, also kein sofortiges Doppel.
        let again = try await C.rig(tele: [C.sendOk], connections: conn(), databasePath: db)
        _ = again.svc.storeTelegramToken("1:x")
        await again.svc.telegramReminderTick([meeting], again.svc.settings)
        try expectEqual(tries(again.tele), 0, "nach Neustart wartet der Versuch")
        r.clock.advance(seconds: 30)
        await r.svc.telegramReminderTick([meeting], r.svc.settings)
        try expectEqual(tries(r.tele), 2, "zweiter Versuch")
        try expectEqual(sends(r.tele).last, "In 10 Min: Kundentermin · 08:10")
        r.clock.advance(seconds: 300)
        await r.svc.telegramReminderTick([meeting], r.svc.settings)
        try expectEqual(tries(r.tele), 2, "nach Erfolg nicht nochmal")
        // Immer gescheitert: genau 3 Versuche.
        let dead = try await C.rig(tele: [.transportError(.notConnectedToInternet)], connections: conn())
        _ = dead.svc.storeTelegramToken("1:x")
        for step in [0, 30, 120, 300, 300] as [TimeInterval] {
          dead.clock.advance(seconds: step)
          await dead.svc.telegramReminderTick([meeting], dead.svc.settings)
        }
        try expectEqual(tries(dead.tele), 3, "höchstens 3")
        // Hat der Termin begonnen, wird nicht mehr nachgeschickt.
        let late = try await C.rig(tele: [.transportError(.notConnectedToInternet)], connections: conn())
        _ = late.svc.storeTelegramToken("1:x")
        let soon = ev("e2", "Gleich", "2026-10-12T08:01")
        for step in [0, 30, 120] as [TimeInterval] {
          late.clock.advance(seconds: step)
          await late.svc.telegramReminderTick([soon], late.svc.settings)
        }
        try expectEqual(tries(late.tele), 2, "nach Beginn kein Versuch mehr")
      },

      CheckCase("Telegram-Erinnerung: „nochmal in 10 Min“ wird im Code verschoben, ohne Modell, und kommt genau einmal wieder") {
        try expectEqual(TelegramReminderRules.snoozeMinutes("nochmal in 10 Min"), 10)
        try expectEqual(TelegramReminderRules.snoozeMinutes("In 10 min erinnern"), 10)
        try expectEqual(TelegramReminderRules.snoozeMinutes("Erinnere mich bitte in 5 Minuten nochmal!"), 5)
        for no in ["erinner mich in 10 Min an Peter", "in 10 Min", "nochmal", "nochmal in 0 Min", "nochmal in 10 und 20 Min", "wie spät ist es in 10 Min"] {
          try expect(TelegramReminderRules.snoozeMinutes(no) == nil, "kein Snooze: \(no)")
        }
        let r = try await C.rig(tele: [C.sendOk, C.teleUpdates([(1, 111, "nochmal in 10 Min")]), C.sendOk], connections: conn())
        _ = r.svc.storeTelegramToken("1:x")
        let meeting = ev("e1", "Kundentermin Müller", "2026-10-12T08:10", end: "2026-10-12T08:55")
        await r.svc.telegramReminderTick([meeting], r.svc.settings)
        await r.svc.telegramPollOnce()
        try expectEqual(sends(r.tele).last, "Okay, ich erinnere dich in 10 Min nochmal.", "Antwort im Code")
        try expect(r.model == nil && (try r.svc.store.messages.list(limit: 5)).isEmpty, "kein Chat-Verlauf, kein Modell")
        r.clock.advance(seconds: 9 * 60)
        await r.svc.telegramReminderTick([meeting], r.svc.settings)
        try expectEqual(sends(r.tele).count, 2, "noch nicht fällig")
        r.clock.advance(seconds: 61)
        await r.svc.telegramReminderTick([meeting], r.svc.settings)
        try expectEqual(sends(r.tele).last, "Nochmal zur Erinnerung: Kundentermin Müller · 08:10–08:55", "wieder da")
        r.clock.advance(seconds: 60)
        await r.svc.telegramReminderTick([meeting], r.svc.settings)
        try expectEqual(sends(r.tele).count, 3, "nur einmal")
        // Ohne vorherige Erinnerung ist es eine normale Nachricht (hier ohne Modell: Hinweis statt Verschiebung).
        let none = try await C.rig(tele: [C.teleUpdates([(1, 111, "nochmal in 10 Min")]), C.sendOk], connections: conn())
        _ = none.svc.storeTelegramToken("1:x")
        await none.svc.telegramPollOnce()
        try expect(!sends(none.tele).contains("Okay, ich erinnere dich in 10 Min nochmal."), "nichts zu verschieben")
      },

      CheckCase("Telegram-PIN: Hash ist gesalzen und nie Klartext, Format prüft 4 bis 8 Ziffern, alte Einstellungen lesen sich") {
        let a = TelegramPin.make(pin), b = TelegramPin.make(pin)
        try expect(a != b, "gleiche PIN, anderes Salz")
        try expect(a.hasPrefix("v1$") && a.split(separator: "$").count == 3 && a != pin, "Format")
        try expect(TelegramPin.verify(pin, stored: a) && TelegramPin.verify(pin, stored: b), "richtig")
        try expect(!TelegramPin.verify("4712", stored: a) && !TelegramPin.verify(pin, stored: "4711"), "falsch")
        for ok in ["1234", "12345678"] { try expect(TelegramPin.isValid(ok), ok) }
        for bad in ["123", "123456789", "12a4", "", "١٢٣٤"] { try expect(!TelegramPin.isValid(bad), bad) }
        let r = try await C.rig(connections: conn(pin: false))
        try expect(!r.svc.storeTelegramPin("12").isOk, "zu kurz")
        try expect(r.svc.storeTelegramPin("58291736").isOk, "gesetzt")
        let stored = try expectNotNil(try r.svc.connectionSecret(TelegramPin.account).get(), "im Schlüsselbund")
        try expect(stored != "58291736" && stored.hasPrefix("v1$"), "nur der Hash")
        let json = String(decoding: try JSONEncoder().encode(r.svc.settings), as: UTF8.self)
        try expect(!json.contains("58291736"), "nicht in den Einstellungen")
        try expect(r.svc.deleteTelegramPin() && !r.svc.connectionSecret(TelegramPin.account).hasKey(), "entfernt")
        let old = try JSONDecoder().decode(ConnectionSettings.self, from: Data(#"{"telegramEnabled":true,"telegramAllowedChats":["1"]}"#.utf8))
        try expect(!old.telegramReminders && old.telegramReminderLead == 15 && !old.telegramPinEnabled, "Standardwerte")
        let wild = try JSONDecoder().decode(ConnectionSettings.self, from: Data(#"{"telegramReminderLead":999}"#.utf8))
        try expectEqual(wild.telegramReminderLead, 120, "Vorlauf begrenzt")
        try expect(TelegramPin.extract("PIN 1234 schick Anna: komme später") == .init(pin: "1234", rest: "schick Anna: komme später", keyword: true), "PIN-Form")
        try expect(TelegramPin.extract("1234 schick Anna") == .init(pin: "1234", rest: "schick Anna", keyword: false), "nackte Zahl")
        try expect(TelegramPin.extract("schick 1234 an Anna") == nil && TelegramPin.extract("123456789 x") == nil, "nur ganz vorn")
      },

      CheckCase("Telegram-Schlange: höchstens 5 wartende, weitere werden höflich abgewiesen (ohne Modell-Aufruf), danach läuft alles weiter") {
        // Das Modell antwortet nie (`.hang`); eine Sperre mit Semaphor würde die gemeinsame URLSession samt Telegram blockieren.
        let r = try await C.rig(model: [.hang], tele: [C.sendOk], connections: conn(reminders: false))
        _ = r.svc.storeTelegramToken("1:x")
        let svc = r.svc
        let model = try expectNotNil(r.model, "Stub")
        let first = ChatThreadChecks.send(svc, "läuft gerade")
        try await ChatThreadChecks.waitFor("läuft") { svc.chatRuntime.runningThread != nil }
        var turns: [Task<Void, Never>] = []
        for i in 1...TelegramRules.maxQueued {
          // Die fünfte Nachricht kommt über Telegram selbst und darf noch warten.
          if i < TelegramRules.maxQueued { await svc.chatNewThread(); turns.append(Task { _ = try? await ChatThreadChecks.send(svc, "wartet \(i)").value }) }
          else { turns.append(Task { await svc.handleTelegramMessage(chat: "111", name: "Anna", text: "Telegram vier", messageId: 1) }) }
          try await ChatThreadChecks.waitFor("wartet \(i)") { svc.chatRuntime.waiters.count == i }
        }
        let before = model.requests.count
        await svc.handleTelegramMessage(chat: "111", name: "Anna", text: "Telegram sechs", messageId: 2)
        try expectEqual(sends(r.tele), [TelegramRules.busyReply], "höfliche Absage")
        try expectEqual(svc.chatRuntime.waiters.count, 5, "Schlange unverändert")
        try expectEqual(model.requests.count, before, "kein Modell-Aufruf für die abgewiesene Nachricht")
        let audit = await svc.listAudit(limit: 50)
        try expect(audit.contains { $0.tool == "telegram_busy" && !$0.summary.contains("sechs") }, "protokolliert, ohne Text")
        try expect(!(try svc.store.messages.list(limit: 100, thread: ChatThreadRepository.mainId).compactMap(\.content).joined().contains("sechs")), "nicht gespeichert")
        _ = await svc.emergencyStop()   // beendet den hängenden Turn und leert die Schlange
        for t in turns { await t.value }
        _ = await first.result
        try await ChatThreadChecks.waitFor("Schlange leer") { svc.chatRuntime.waiters.isEmpty }
      },

      CheckCase("Telegram-PIN: gilt genau einen Turn, wird entfernt, nie protokolliert, löscht die Nachricht, Lesen ohne Karte") {
        let r = try await pinRig(
          model: [StubServer.toolCall("remember_fact", #"{"text":"Anna mag Tee"}"#), StubServer.text("Gemerkt."),
                  StubServer.toolCall("remember_fact", #"{"text":"Ben mag Kaffee"}"#), StubServer.text("Brauche Bestätigung."),
                  StubServer.toolCall("list_tasks", "{}"), StubServer.text("Du hast eine Aufgabe.")],
          tele: [C.teleUpdates([(1, 111, "\(pin) merk dir: Anna mag Tee"), (2, 111, "merk dir: Ben mag Kaffee")]), C.sendOk])
        let model = try expectNotNil(r.model, "Stub"), tele = try expectNotNil(r.tele, "Stub")
        await r.svc.telegramPollOnce()
        try expect(r.svc.pending.count == 1, "Turn 2 ohne PIN wartet: \(r.svc.pending.count)")
        try expectEqual(try r.svc.store.memories.list().map(\.text), ["Anna mag Tee"], "nur Turn 1 lief ohne Karte")
        try expect(r.svc.pending.first?.confirmation.summary.contains("Ben") == true, "Karte für Turn 2")
        let del = tele.requests.filter { C.path($0) == "deleteMessage" }
        try expectEqual(del.count, 1, "genau die PIN-Nachricht gelöscht")
        try expectEqual(del.first?.body?["chat_id"]?.intValue, 111); try expectEqual(del.first?.body?["message_id"]?.intValue, 101)
        let everything = [model.requests, tele.requests].flatMap { $0 }.compactMap { $0.body?.jsonString() }.joined()
        let history = try r.svc.store.messages.list(limit: 50).compactMap(\.content).joined()
        let audit = await r.svc.listAudit(limit: 50)
        let auditText = audit.map { "\($0.tool) \($0.summary)" }.joined()
        try expect(!everything.contains(pin) && !history.contains(pin) && !auditText.contains(pin), "PIN nirgends")
        try expect(history.contains("merk dir: Anna mag Tee"), "Rest der Nachricht bleibt")
        try expect(audit.contains { $0.tool == "telegram_pin_action" && $0.summary.contains("Anna") }, "Freigabe protokolliert: \(auditText)")
        // Lesen im Modus „Nach Bestätigung am Mac“: mit PIN direkt.
        _ = try r.svc.store.tasks.add(title: "Geheimtitel")
        await r.svc.handleTelegramMessage(chat: "111", name: "Anna", text: "PIN \(pin) was steht an", messageId: 5)
        try expectEqual(r.svc.pending.count, 1, "keine Lese-Karte mit PIN (nur die alte Karte)")
        try expect(model.requests.last?.body?.jsonString().contains("Geheimtitel") == true, "gelesen ohne Karte")
      },

      CheckCase("Telegram-PIN: nur freigegebene Werkzeuge; Löschen und Kurzbefehle brauchen immer den Mac, bei „Nur notieren“ gilt die PIN nie") {
        try expectEqual(TelegramPin.pinUnlockable, ["send_message", "send_mail", "save_vault_note", "remember_fact", "create_apple_note", "ask_hermes"], "Liste")
        for never in ["delete_task", "delete_note", "delete_event", "move_event", "cancel_job", "forget_fact", "find_secret", "run_shortcut",
                      "call_webhook", "send_telegram", "archive_mail", "trash_mail"] {
          try expect(!TelegramPin.pinUnlockable.contains(never), never)
        }
        final class IdBox: @unchecked Sendable { var id = "" }
        let box = IdBox()
        let del = try await pinRig(model: [.dynamic { StubServer.toolCall("delete_task", #"{"id":"\#(box.id)"}"#) }, StubServer.text("Bitte bestätigen.")],
                                   tele: [C.sendOk])
        box.id = try del.svc.store.tasks.add(title: "Zahnarzt").id
        await del.svc.handleTelegramMessage(chat: "111", name: "Anna", text: "PIN \(pin) lösch den Zahnarzt", messageId: 9)
        try expectEqual(del.svc.pending.count, 1, "Karte trotz PIN")
        try expectEqual(try del.svc.store.tasks.list().count, 1, "nicht gelöscht")
        // Nur notieren: Die PIN wird entfernt, schaltet aber nichts frei (Lesen bleibt gesperrt, nichts läuft ohne Karte).
        let cap = try await pinRig(model: [StubServer.toolCall("list_tasks", "{}"), StubServer.text("ok")], tele: [C.sendOk], access: .captureOnly)
        _ = try cap.svc.store.tasks.add(title: "Geheimtitel")
        await cap.svc.handleTelegramMessage(chat: "111", name: "Anna", text: "PIN \(pin) was steht an", messageId: 3)
        let second = cap.model?.requests[1].body?.jsonString() ?? ""
        try expect(second.contains("Unbekanntes Werkzeug") && !second.contains("Geheimtitel"), "PIN hebt „Nur notieren“ nicht auf")
        try expect(!(cap.model?.requests.compactMap { $0.body?.jsonString() }.joined() ?? "").contains(pin), "PIN nicht beim Modell")
        // Weitergeleitetes schaltet nie frei.
        let fwd = try await pinRig(model: [StubServer.toolCall("remember_fact", #"{"text":"X"}"#), StubServer.text("ok")], tele: [C.sendOk])
        await fwd.svc.handleTelegramMessage(chat: "111", name: "Anna", text: "PIN \(pin) merk dir X", forwarded: true, messageId: 4)
        try expect(try fwd.svc.store.memories.list().isEmpty && fwd.svc.pending.count == 1, "Weitergeleitet: Karte statt Ausführung")
      },

      CheckCase("Telegram-PIN: dreimal falsch sperrt 15 Minuten mit Hinweis in der Insel, Telegram verrät nichts, danach wieder frei") {
        let texts = ["PIN 1111 merk dir A", "PIN 2222 merk dir B", "PIN 3333 merk dir C", "PIN \(pin) merk dir D"]
        let r = try await pinRig(
          model: [StubServer.text("Notiert."), StubServer.text("Notiert."), StubServer.text("Notiert."),
                  StubServer.toolCall("remember_fact", #"{"text":"D"}"#), StubServer.text("Bestätigen."),
                  StubServer.toolCall("remember_fact", #"{"text":"E"}"#), StubServer.text("Gemerkt.")],
          tele: [C.sendOk])
        let flashes = TgFlashBox()
        r.svc.subscribe { if case .flash(let n) = $0 { flashes.items.append(n) } }
        for (i, t) in texts.enumerated() {
          await r.svc.handleTelegramMessage(chat: "111", name: "Anna", text: t, messageId: i + 1)
          if i < 2 { try expect(flashes.items.isEmpty, "noch kein Hinweis nach \(i + 1)") }
        }
        try expectEqual(flashes.items.filter { $0.title == "Telegram-PIN gesperrt" }.count, 1, "Hinweis in der Insel")
        try expect(try r.svc.store.memories.list().isEmpty && r.svc.pending.count == 1, "gesperrt: auch die richtige PIN schaltet nichts frei")
        let spoken = sends(r.tele).joined(separator: "\n").lowercased()
        try expect(!spoken.contains("pin") && !spoken.contains("falsch") && !spoken.contains("gesperrt"), "Telegram erfährt nichts: \(spoken)")
        r.clock.advance(seconds: 16 * 60)
        await r.svc.handleTelegramMessage(chat: "111", name: "Anna", text: "PIN \(pin) merk dir E", messageId: 5)
        try expectEqual(try r.svc.store.memories.list().map(\.text), ["E"], "nach 15 Minuten wieder frei")
        let audit = await r.svc.listAudit(limit: 50).map { "\($0.tool) \($0.summary)" }.joined()
        try expect(audit.contains("telegram_pin_locked") && !audit.contains(pin), "Sperre protokolliert, ohne PIN")
      },

      CheckCase("Telegram-PIN: „1500 Euro Miete“ bleibt Text und wird nicht gelöscht; Löschen scheitert: ein Hinweis") {
        let r = try await pinRig(model: [StubServer.text("ok")],
                                 tele: [C.teleUpdates([(1, 111, "PIN 9999 hallo"), (2, 111, "PIN 8888 hallo")]),
                                        .json(status: 200, body: #"{"ok":false,"error_code":400}"#), C.sendOk,
                                        .json(status: 200, body: #"{"ok":false,"error_code":400}"#), C.sendOk])
        let flashes = TgFlashBox()
        r.svc.subscribe { if case .flash(let n) = $0 { flashes.items.append(n) } }
        await r.svc.telegramPollOnce()
        try expectEqual(flashes.items.filter { $0.title == "Telegram-Nachricht nicht gelöscht" }.count, 1, "einmal gewarnt")
        let kept = try await pinRig(model: [StubServer.text("ok")], tele: [C.sendOk])
        await kept.svc.handleTelegramMessage(chat: "111", name: "Anna", text: "1500 Euro Miete notieren", messageId: 7)
        try expect(try kept.svc.store.messages.list(limit: 5).contains { $0.content == "1500 Euro Miete notieren" }, "Text unverändert")
        try expect(kept.tele?.requests.contains { C.path($0) == "deleteMessage" } == false, "nicht gelöscht")
      },
    ]
  }
}
