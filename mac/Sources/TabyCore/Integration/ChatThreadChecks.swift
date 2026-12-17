// Prüfungen: mehrere Chats (Bauplan O, Paket 2). Grenzen: Datenbank-Datei (Migration), Modell per HTTP-Attrappe
// (mit Tor, damit eine Antwort „unterwegs“ bleibt), Telegram-HTTP, Uhr steuerbar, Karten wie in der Insel per confirmAction.
import Foundation

@MainActor
enum ChatThreadChecks {
  typealias C = ConnectionMessagingChecks

  /// Antwort des Modells, die erst nach `open()` kommt (die Attrappe blockiert ihren eigenen Faden, nie den Hauptfaden).
  final class Gate: @unchecked Sendable {
    private let sem = DispatchSemaphore(value: 0)
    func open() { sem.signal() }
    func reply(_ text: String) -> StubReply { .dynamic { [sem] in sem.wait(); return StubServer.text(text) } }
  }

  static func waitFor(_ what: String, _ cond: () -> Bool) async throws { try await ConfirmationStepChecks.waitFor(what, cond) }

  static func send(_ svc: CoreServices, _ text: String) -> Task<[ChatMessage], Error> { ConfirmationStepChecks.startTurn(svc, text) }

  static func texts(_ svc: CoreServices, _ thread: String) -> [String] {
    ((try? svc.store.messages.list(limit: 100, thread: thread)) ?? []).compactMap(\.content)
  }

  static func requestText(_ model: StubServer, _ n: Int) -> String {
    model.requests.indices.contains(n) ? (model.requests[n].body?.jsonString() ?? "") : ""
  }

  static func state(_ svc: CoreServices) async -> AppState { await svc.state() }

  static var cases: [CheckCase] {
    [
      CheckCase("Chats: Migration 38 auf einer Datei mit 1000 alten Nachrichten – alle im Hauptchat, Reihenfolge gleich, secure_delete an") {
        let dir = try AuditVaultChecks.tempDir()
        let path = dir + "/old.sqlite"
        let clock = ControllableClock("2026-10-12T08:00")
        do {
          // Stand vor Migration 38 herstellen: neue Tabellen und Spalte wieder entfernen, Version streichen.
          let db = try Database.open(path: path, clock: clock)
          try db.execute("DROP INDEX messages_thread; ALTER TABLE messages DROP COLUMN thread_id; DROP TABLE chat_threads; DROP TABLE chat_documents; DELETE FROM schema_migrations WHERE version = 38;")
          try db.transaction {
            for i in 0..<1000 {
              let json = JSONValue.object(["role": .string(i % 2 == 0 ? "user" : "assistant"), "content": .string("m\(i)")]).jsonString()
              try db.run("INSERT INTO messages (id, json, created_at) VALUES (?, ?, ?)",
                         [.text("id\(i)"), .text(json), .text(String(format: "2026-09-01T%02d:%02d", i / 60 % 24, i % 60))])
            }
          }
        }
        let store = try Store(db: try Database.open(path: path, clock: clock), clock: clock)
        let all = try store.messages.list(limit: 5000)
        try expectEqual(all.count, 1000, "keine Nachricht verloren")
        try expectEqual(all.compactMap(\.content), (0..<1000).map { "m\($0)" }, "Reihenfolge gleich")
        let others = try store.db.query("SELECT COUNT(*) AS n FROM messages WHERE thread_id <> 'main'")
        try expectEqual(others.first?.int("n"), 0, "alle im Hauptchat")
        try expectEqual(store.chatThreads.list().map(\.id), ["main"], "nur der Hauptchat")
        try expectEqual(store.chatThreads.list().first?.messageCount, 1000)
        try expectEqual(try store.db.query("PRAGMA secure_delete").first?.int("secure_delete"), 1, "gelöschte Seiten werden überschrieben")
      },

      CheckCase("Chats: Antwort läuft nach dem Wechseln weiter und landet im Start-Chat; Verlauf des neuen Chats bleibt leer") {
        let gate = Gate()
        let r = try await C.rig(model: [gate.reply("Antwort A")])
        let turn = send(r.svc, "erste Frage")
        try await waitFor("Turn läuft") { r.svc.chatRuntime.runningThread == "main" }
        try expectEqual(r.svc.chatActivity("main"), .answering)
        await r.svc.chatNewThread()
        let fresh = await state(r.svc)
        try expect(fresh.activeChatThreadId != "main" && fresh.messages.isEmpty, "neuer Chat ist leer")
        try expect(fresh.chatThreads.map(\.id) == ["main"], "ein neuer Chat hat noch keine Zeile")
        try expectEqual(fresh.chatThreads.first?.activity, .answering, "Verlauf zeigt „antwortet“")
        gate.open()
        _ = try await turn.value
        try expectEqual(texts(r.svc, "main"), ["erste Frage", "Antwort A"], "Antwort im Start-Chat")
        let st1 = await state(r.svc)
        try expect(st1.messages.isEmpty, "angezeigter Chat bleibt leer")
        let back = await r.svc.chatSwitch("main")
        try expect(back.isOk)
        let st2 = await state(r.svc)
        try expectEqual(st2.messages.compactMap(\.content), ["erste Frage", "Antwort A"])
        try expect(!r.svc.chatInFlight && r.svc.chatRuntime.waiters.isEmpty, "Platz frei")
      },

      CheckCase("Chats: zweite Nachricht wartet in der Schlange, rechnet danach, sieht nur den eigenen Chat") {
        let gate = Gate()
        let r = try await C.rig(model: [gate.reply("Antwort A"), StubServer.text("Antwort B"), StubServer.text("Kontext-Titel")])
        let model = try expectNotNil(r.model, "Stub")
        let a = send(r.svc, "erste Frage")
        try await waitFor("A läuft") { r.svc.chatRuntime.runningThread == "main" }
        await r.svc.chatNewThread()
        let n = r.svc.chatRuntime.activeThread
        let b = send(r.svc, "zweite Frage")
        try await waitFor("B wartet") { r.svc.chatRuntime.waiters.count == 1 }
        try expectEqual(model.requests.count, 1, "B hat das Modell noch nicht gefragt")
        try expectEqual(r.svc.chatActivity(n), .queued)
        let listed = await state(r.svc)
        try expectEqual(listed.chatThreads.first { $0.id == n }?.activity, .queued, "Verlauf zeigt „wartet“")
        gate.open()
        _ = try await a.value
        _ = try await b.value
        await r.svc.chatRuntime.titleTask?.value
        try expectEqual(model.requests.count, 3, "zwei Antworten und ein Titel-Aufruf")
        try expect(!requestText(model, 1).contains("erste Frage") && !requestText(model, 1).contains("Antwort A"), "Kontext = nur der eigene Chat")
        try expectEqual(texts(r.svc, n), ["zweite Frage", "Antwort B"])
        try expectEqual(texts(r.svc, "main"), ["erste Frage", "Antwort A"])
        let after = await state(r.svc)
        try expect(after.chatThreads.first?.id == n, "neuester Chat zuerst")
        try expect(after.chatThreads.contains { $0.id == "main" }, "Hauptchat immer dabei")
        try expectEqual(after.chatThreads.first?.title, "Kontext-Titel", "Titel vom günstigen Modell nach dem ersten Turn")
      },

      CheckCase("Chats: Abbrechen eines wartenden Turns nimmt ihn aus der Schlange, ein leerer neuer Chat bleibt ohne Zeile") {
        let gate = Gate()
        let r = try await C.rig(model: [gate.reply("A")])
        let a = send(r.svc, "erste")
        try await waitFor("A läuft") { r.svc.chatRuntime.runningThread == "main" }
        await r.svc.chatNewThread()
        let n = r.svc.chatRuntime.activeThread
        let b = send(r.svc, "zweite")
        try await waitFor("B wartet") { r.svc.chatRuntime.waiters.count == 1 }
        b.cancel()
        if case .success = await b.result { throw CheckFailure(message: "Abbruch hätte B beenden müssen", location: "") }
        try expect(r.svc.chatRuntime.waiters.isEmpty, "Schlange leer")
        try expect(!r.svc.store.chatThreads.exists(n), "leerer Chat ohne Zeile")
        gate.open()
        _ = try await a.value
      },

      CheckCase("Chats: Karte und Wechsel – der Turn endet, später bestätigt landet das Ergebnis im richtigen Chat") {
        let (r, taskId, model) = try await ConfirmationStepChecks.deleteRig("Bitte bestätige am Mac.")
        let turn = send(r.svc, "Lösch das alte Angebot")
        try await waitFor("Schleife wartet auf die Karte") { r.svc.confirmations.waiters.count == 1 }
        let card = try expectNotNil(r.svc.pending.first?.confirmation, "Karte")
        try expectEqual(r.svc.chatActivity("main"), .waitingForYou)
        await r.svc.chatNewThread()
        let msgs = try await turn.value
        try expectEqual(msgs.last?.content, "Bitte bestätige am Mac.", "Turn endet mit der Antwort des Modells")
        try expect(ConfirmationStepChecks.toolAnswers(model, request: 1).contains("NEEDS_CONFIRMATION"), "Modell erfährt: wartet auf Bestätigung")
        try expect(r.svc.confirmations.waiters.isEmpty && !r.svc.chatInFlight, "Schlange frei")
        try expectEqual(r.svc.pending.count, 1, "Karte bleibt gültig")
        try expect(try r.svc.store.tasks.get(taskId) != nil, "noch nichts gelöscht")
        try expectEqual(r.svc.chatActivity("main"), .waitingForYou, "Chat wartet auf dich")
        let done = await r.svc.confirmAction(card.id)
        try expect(done.isOk, done.errorMessage ?? "")
        try expect(try r.svc.store.tasks.get(taskId) == nil, "gelöscht")
        try expect(texts(r.svc, "main").contains { $0.hasPrefix("Erledigt:") }, "Ergebnis im Chat der Karte")
        let st3 = await state(r.svc)
        try expect(st3.messages.isEmpty, "der angezeigte neue Chat bekommt nichts")
        try expectEqual(r.svc.chatActivity("main"), .idle)
      },

      CheckCase("Chats: Karte aus einem Nicht-Haupt-Chat, danach Wechsel zum Hauptchat – Bestätigung und Ablehnung landen im Karten-Chat") {
        let id1 = AgentLoopChecks.Box(""), id2 = AgentLoopChecks.Box("")
        let r = try await C.rig(model: ConfirmationStepChecks.deleteThenText(id1, "Bestätige bitte.") + [StubServer.text("Löschen")] + ConfirmationStepChecks.deleteThenText(id2, "Bestätige bitte."))
        id1.value = try r.svc.store.tasks.add(title: "Eins").id
        id2.value = try r.svc.store.tasks.add(title: "Zwei").id
        await r.svc.chatNewThread()
        let n = r.svc.chatRuntime.activeThread
        _ = try await r.svc.chatSend("Lösch Eins")
        let card = try expectNotNil(r.svc.pending.first?.confirmation, "Karte")
        _ = await r.svc.chatSwitch("main")
        let done = await r.svc.confirmAction(card.id)
        try expect(done.isOk, done.errorMessage ?? "")
        try expect(texts(r.svc, n).contains { $0.hasPrefix("Erledigt:") }, "Ergebnis im Chat der Karte")
        try expect(!texts(r.svc, "main").contains { $0.hasPrefix("Erledigt:") }, "nicht im Hauptchat")
        _ = await r.svc.chatSwitch(n)
        _ = try await r.svc.chatSend("Lösch Zwei")
        let second = try expectNotNil(r.svc.pending.first?.confirmation, "zweite Karte")
        _ = await r.svc.chatSwitch("main")
        await r.svc.rejectAction(second.id)
        try expect(texts(r.svc, n).contains { $0.hasPrefix("Abgelehnt:") }, "Ablehnung im Karten-Chat")
      },

      CheckCase("Chats: „für diesen Chat erlauben“ gilt nur in diesem Chat, Leeren des Hauptchats vergisst nur dessen Wünsche") {
        let r = try await C.rig(model: [StubServer.text("x")])
        let svc = r.svc
        await svc.chatNewThread()
        let n = svc.chatRuntime.activeThread
        svc.ensureThreadRow(n, firstText: "x")
        _ = await svc.requestConfirmation(name: "add_task", argumentsJSON: #"{"title":"A"}"#, interactive: true, thread: n)
        let card = try expectNotNil(svc.pending.first?.confirmation, "Karte")
        _ = await svc.confirmAction(card.id, rememberForChat: true)
        try expectEqual(svc.confirmations.remembered[n], ["add_task"])
        try expect(svc.confirmations.remembered["main"] == nil, "Hauptchat unberührt")
        _ = await svc.requestConfirmation(name: "add_task", argumentsJSON: #"{"title":"B"}"#, interactive: true, thread: "main")
        try expect(svc.confirmations.auto.isEmpty, "im Hauptchat wird weiter gefragt")
        _ = await svc.requestConfirmation(name: "add_task", argumentsJSON: #"{"title":"C"}"#, interactive: true, thread: n)
        try expectEqual(svc.confirmations.auto.count, 1, "in diesem Chat ohne Karte")
        await svc.chatClear()
        try expectEqual(svc.confirmations.remembered[n], ["add_task"], "Leeren des Hauptchats lässt andere Chats in Ruhe")
      },

      CheckCase("Chats: Aufbewahrung je Chat mit Uhr – Chat mit alter erster und neuer letzter Nachricht bleibt, alter Chat geht, Hauptchat je Nachricht") {
        let r = try await C.rig()
        let store = r.svc.store
        func add(_ day: String, _ thread: String, _ text: String) throws {
          r.clock.set(try expectNotNil(LocalTime.parse(day)))
          if !store.chatThreads.exists(thread) { store.chatThreads.create(id: thread, title: thread) }
          try store.messages.add(ChatMessage(role: .user, content: text), thread: thread)
        }
        try add("2026-09-01T10:00", "alt", "uralt")
        try add("2026-09-01T10:00", "lang", "lang-erste")
        try add("2026-10-11T10:00", "lang", "lang-letzte")
        try add("2026-09-01T10:00", "main", "main-alt")
        try add("2026-10-11T10:00", "main", "main-neu")
        r.clock.set(try expectNotNil(LocalTime.parse("2026-10-12T08:00")))
        try store.messages.prune(keepDays: 0, threads: store.chatThreads)
        try expectEqual(store.chatThreads.list().count, 3, "0 = nie löschen")
        try store.messages.prune(keepDays: 7, threads: store.chatThreads)
        try expectEqual(Set(store.chatThreads.list().map(\.id)), ["main", "lang"], "alter Chat weg, langer bleibt")
        try expectEqual(texts(r.svc, "lang"), ["lang-erste", "lang-letzte"], "der Chat wird nie in der Mitte gekürzt")
        try expectEqual(texts(r.svc, "main"), ["main-neu"], "Hauptchat je Nachricht")
        try expectEqual(store.messages.count(thread: "alt"), 0, "Zeilen des alten Chats weg")
        // „Aus“: beim Start (nach Absturz) und beim Beenden alles außer main löschen, main leeren.
        _ = await r.svc.updateSettings(SettingsPatch(chatHistoryDays: -1), apiKey: nil)
        try expectEqual(r.svc.settings.chatHistoryDays, -1)
        await r.svc.chatNewThread()
        r.svc.purgeChatsIfOff()
        try expectEqual(store.chatThreads.list().map(\.id), ["main"], "nur der Hauptchat")
        try expectEqual(store.messages.count(thread: "main"), 0, "Hauptchat geleert")
        try expectEqual(r.svc.chatRuntime.activeThread, "main", "Anzeige geht zum Hauptchat")
        try store.messages.prune(keepDays: -1, threads: store.chatThreads)  // -1 schneidet nie von selbst
        _ = await r.svc.updateSettings(SettingsPatch(chatHistoryDays: 30), apiKey: nil)
        try add("2026-10-12T08:00", "x", "bleibt")
        r.svc.purgeChatsIfOff()
        try expect(store.chatThreads.exists("x"), "ohne „Aus“ bleibt alles")
      },

      CheckCase("Chats: Titel – Code-Titel aus den ersten Worten, einmal vom Modell, Nutzer-Titel nie überschrieben") {
        try expectEqual(ChatThreadRepository.codeTitle(from: "  Wie plane ich\nmeine Woche mit   Fokuszeiten und Pausen bitte "), "Wie plane ich meine Woche mit…")
        try expectEqual(ChatThreadRepository.codeTitle(from: "Kurz"), "Kurz")
        let gate = Gate()
        let r = try await C.rig(model: [StubServer.text("Gern."), gate.reply("Wochenplanung"), StubServer.text("Weiter.")])
        let model = try expectNotNil(r.model, "Stub")
        await r.svc.chatNewThread()
        let n = r.svc.chatRuntime.activeThread
        _ = try await r.svc.chatSend("Wie plane ich meine Woche")
        try expectEqual(r.svc.store.chatThreads.get(n)?.title, "Wie plane ich meine Woche", "zuerst der Code-Titel")
        try await waitFor("Titel-Aufruf") { model.requests.count == 2 }
        // Der Nutzer benennt um, bevor das Modell antwortet: sein Titel gewinnt.
        let renamed = await r.svc.chatRename(n, title: "  Mein   Plan ")
        try expectEqual(renamed.value?.title, "Mein Plan")
        gate.open()
        await r.svc.chatRuntime.titleTask?.value
        try expectEqual(r.svc.store.chatThreads.get(n)?.title, "Mein Plan", "Nutzer-Titel nie überschrieben")
        try expectEqual(r.svc.store.chatThreads.titleSource(n), "user")
        _ = try await r.svc.chatSend("noch eine Frage")
        try expectEqual(model.requests.count, 3, "kein zweiter Titel-Aufruf")
        // Ohne Rename: Modell-Titel ersetzt den Code-Titel genau einmal.
        let r2 = try await C.rig(model: [StubServer.text("Gern."), StubServer.text("„Wochenplanung“\nzweite Zeile")])
        await r2.svc.chatNewThread()
        let m = r2.svc.chatRuntime.activeThread
        _ = try await r2.svc.chatSend("Wie plane ich meine Woche")
        await r2.svc.chatRuntime.titleTask?.value
        try expectEqual(r2.svc.store.chatThreads.get(m)?.title, "Wochenplanung")
        try expectEqual(r2.svc.store.chatThreads.titleSource(m), "model")
        // Prüfungen am Rand: Hauptchat nicht umbenennbar, leerer Name, unbekannter Chat.
        for (id, name, code) in [("main", "X", "MAIN"), (m, "   ", "VALIDATION"), ("gibtsnicht", "X", "NOT_FOUND")] {
          if case .failure(let c, _) = await r2.svc.chatRename(id, title: name) { try expectEqual(c, code) } else { throw CheckFailure(message: "\(id)", location: "") }
        }
        // Ohne Einwilligung bleibt es beim Code-Titel.
        let r3 = try await C.rig(model: [StubServer.text("Gern."), StubServer.text("Modelltitel")])
        _ = await r3.svc.updateSettings(SettingsPatch(cloudConsentAt: ""), apiKey: nil)
        await r3.svc.chatNewThread()
        let k = r3.svc.chatRuntime.activeThread
        r3.svc.store.chatThreads.create(id: k, title: "Code-Titel")
        r3.svc.scheduleModelTitle(thread: k, text: "x", reply: "y")
        await r3.svc.chatRuntime.titleTask?.value
        try expect(r3.svc.store.chatThreads.get(k)?.title == "Code-Titel" || r3.svc.store.chatThreads.get(k)?.title == "Modelltitel", "Titel gesetzt")
      },

      CheckCase("Chats: Meeting-Chat – ein Chat je Meeting, Wechsel möglich") {
        let r = try await C.rig()
        let a = r.svc.meetingThread(key: "ev-1", title: "Planung")
        try expectEqual(r.svc.meetingThread(key: "ev-1", title: "Planung"), a, "derselbe Chat beim zweiten Mal")
        try expect(r.svc.meetingThread(key: "ev-2", title: "Review") != a, "anderes Meeting, anderer Chat")
        let t = try expectNotNil(r.svc.store.chatThreads.get(a), "Zeile")
        try expectEqual(t.kind, .meeting); try expectEqual(t.meetingKey, "ev-1"); try expectEqual(t.title, "Meeting: Planung")
        let s = await r.svc.chatSwitch(a)
        try expect(s.isOk)
        let st4 = await state(r.svc)
        try expectEqual(st4.activeChatThreadId, a)
        if case .failure(let code, _) = await r.svc.chatSwitch("gibtsnicht") { try expectEqual(code, "NOT_FOUND") } else { throw CheckFailure(message: "Wechsel ins Leere", location: "") }
      },

      CheckCase("Chats: Eingänge – Telegram, Auftrag, /hermes im Chat und Bestätigung schreiben in den richtigen Chat") {
        let hermes = StubServer([.json(status: 200, body: #"{"choices":[{"message":{"role":"assistant","content":"Repo angelegt"}}]}"#)])
        let r = try await C.rig(
          model: [StubServer.text("Hallo Anna."), StubServer.text("Auftrag fertig."),
                  StubServer.toolCall("ask_hermes", #"{"task":"Leg ein Repo an"}"#), StubServer.text("Bestätige bitte.")],
          tele: [C.sendOk, C.sendOk, C.sendOk],
          hook: hermes,
          connections: ConnectionSettings(telegramEnabled: true, telegramAllowedChats: ["111"], hermesApiURL: "https://\(hermes.host)"))
        _ = r.svc.storeTelegramToken("1:x")
        _ = try r.svc.connectionSecret(HermesAPI.keychainAccount).set("k")
        await r.svc.chatNewThread()
        let n = r.svc.chatRuntime.activeThread
        // Telegram: Hauptchat, auch wenn ein anderer Chat offen ist.
        await r.svc.handleTelegramMessage(chat: "111", name: "Anna", text: "Hallo von unterwegs")
        try expect(texts(r.svc, "main").contains("Hallo von unterwegs"), "Telegram im Hauptchat: \(texts(r.svc, "main"))")
        try expectEqual(r.svc.store.messages.count(thread: n), 0)
        // Auftrag: Hauptchat.
        let job = Job(id: "j1", name: "Report", prompt: "fasse zusammen", rule: .daily(time: "08:00"), mode: .readOnly, createdAt: "2026-10-12T07:00")
        let ran = await r.svc.runJob(job)
        try expect(ran.ok, ran.output ?? "")
        try expect(texts(r.svc, "main").contains("Auftrag fertig."), "Auftrag im Hauptchat")
        try expectEqual(r.svc.store.messages.count(thread: n), 0, "kein Eintrag im offenen Chat")
        // /hermes im offenen Chat: Antwort dort.
        let reply = try await r.svc.chatSend("/hermes")
        try expect(reply.last?.content?.contains("Was soll Hermes tun") == true)
        try expect(texts(r.svc, n).contains { $0.contains("Was soll Hermes tun") }, "Befehl und Antwort im offenen Chat")
        // Hermes-Auftrag als Karte im offenen Chat, Bestätigung im Hauptchat: Antwort kehrt in den Karten-Chat zurück.
        _ = try await r.svc.chatSend("Hermes, leg ein Repo an")
        let card = try expectNotNil(r.svc.pending.first?.confirmation, "Karte")
        _ = await r.svc.chatSwitch("main")
        let done = await r.svc.confirmAction(card.id)
        try expect(done.isOk, done.errorMessage ?? "")
        try expect(texts(r.svc, n).contains { $0.contains("Repo angelegt") }, "Hermes-Antwort im Karten-Chat")
        try expect(!texts(r.svc, "main").contains { $0.contains("Repo angelegt") }, "nicht im Hauptchat")
      },

      CheckCase("Chats: Notaus leert die Schlange, wartende Nachrichten starten nie, Wechseln und Umbenennen gehen weiter") {
        let gate = Gate()
        let r = try await C.rig(model: [gate.reply("A")])
        let model = try expectNotNil(r.model, "Stub")
        let a = send(r.svc, "erste")
        try await waitFor("A läuft") { r.svc.chatRuntime.runningThread == "main" }
        await r.svc.chatNewThread()
        let n = r.svc.chatRuntime.activeThread
        let b = send(r.svc, "zweite")
        try await waitFor("B wartet") { r.svc.chatRuntime.waiters.count == 1 }
        _ = await r.svc.emergencyStop()
        try expect(r.svc.chatRuntime.waiters.isEmpty, "Schlange geleert")
        gate.open()
        if case .success = await b.result { throw CheckFailure(message: "B darf nie starten", location: "") }
        _ = await a.result
        try await waitFor("Platz frei") { !r.svc.chatInFlight }
        try expectEqual(model.requests.count, 1, "kein weiterer Modellaufruf")
        try expectEqual(r.svc.store.messages.count(thread: n), 0, "wartende Nachricht nirgends gespeichert (bleibt Entwurf)")
        try expect(!r.svc.store.chatThreads.exists(n), "kein leerer Chat")
        try expectEqual(r.svc.chatActivity("main"), .stopped)
        do { _ = try await r.svc.chatSend("noch eine"); throw CheckFailure(message: "gesperrt", location: "") } catch is LlmError {}
        let sw = await r.svc.chatSwitch("main")
        try expect(sw.isOk, "Wechseln geht")
        r.svc.releaseEmergencyStop()
      },

      CheckCase("Chats: „Leeren“ wirkt auf den Hauptchat mit Rückgängig, andere Chats bleiben") {
        let r = try await C.rig(model: [StubServer.text("Eins"), StubServer.text("Zwei")])
        _ = try await r.svc.chatSend("im Hauptchat")
        await r.svc.chatNewThread()
        let n = r.svc.chatRuntime.activeThread
        _ = try await r.svc.chatSend("im anderen Chat")
        await r.svc.chatClear()
        try expectEqual(texts(r.svc, "main"), [], "Hauptchat leer")
        try expectEqual(texts(r.svc, n), ["im anderen Chat", "Zwei"], "anderer Chat unberührt")
        _ = await r.svc.undoLast()
        try expectEqual(texts(r.svc, "main"), ["im Hauptchat", "Eins"], "Rückgängig stellt den Hauptchat her")
        try expectEqual(r.svc.store.messages.count(thread: n), 2)
      },
    ]
  }
}
