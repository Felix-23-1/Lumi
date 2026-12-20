// Prüfungen: Bestätigung als Schritt der Schleife. Grenzen: Modell per HTTP-Attrappe (StubServer),
// Uhr steuerbar, Karte wird wie in der Insel per confirmAction/rejectAction entschieden.
import Foundation

@MainActor
enum ConfirmationStepChecks {
  static func waitFor(_ what: String, _ cond: () -> Bool) async throws {
    for _ in 0..<400 where !cond() { try await Task.sleep(nanoseconds: 10_000_000) }
    try expect(cond(), "Zeitüberschreitung: \(what)")
  }

  /// Modell: ruft erst delete_task für die Aufgabe in `id` (erst beim Antworten gelesen), danach ein Text.
  static func deleteThenText(_ id: AgentLoopChecks.Box<String>, _ text: String = "Erledigt, die Aufgabe ist weg.") -> [StubReply] {
    [.dynamic { StubServer.toolCall("delete_task", JSONValue.object(["id": .string(id.value)]).jsonString()) },
     StubServer.text(text)]
  }

  /// Alle Werkzeug-Antworten, die das Modell in Anfrage `n` (ab 0) gesehen hat.
  static func toolAnswers(_ model: StubServer, request n: Int) -> String {
    guard model.requests.indices.contains(n), let msgs = model.requests[n].body?["messages"]?.arrayValue else { return "" }
    return msgs.filter { $0["role"]?.stringValue == "tool" }.compactMap { $0["content"]?.stringValue }.joined(separator: "\n")
  }

  static func startTurn(_ svc: CoreServices, _ text: String) -> Task<[ChatMessage], Error> {
    Task { @MainActor in try await svc.chatSendStreaming(text, onPartial: { _ in }) }
  }

  /// Rig mit einer Aufgabe und einem Modell, das sie löschen will.
  static func deleteRig(_ text: String = "Erledigt, die Aufgabe ist weg.") async throws
    -> (r: ConnectionMessagingChecks.Rig, taskId: String, model: StubServer) {
    let id = AgentLoopChecks.Box("")
    let r = try await ConnectionMessagingChecks.rig(model: deleteThenText(id, text))
    id.value = try r.svc.store.tasks.add(title: "Altes Angebot").id
    return (r, id.value, try expectNotNil(r.model, "Modell-Stub"))
  }

  static var cases: [CheckCase] {
    [
      CheckCase("Schleife: Karte wartet, nach „Erlauben“ geht das echte Ergebnis ans Modell und die Antwort kommt") {
        let (r, taskId, model) = try await deleteRig()
        let turn = startTurn(r.svc, "Lösch das alte Angebot")
        try await waitFor("Schleife wartet auf die Karte") { r.svc.confirmations.waiters.count == 1 }
        try expectEqual(model.requests.count, 1, "Modell wurde nur einmal gefragt, die Schleife wartet")
        try expect(try r.svc.store.tasks.get(taskId) != nil, "vor dem Erlauben ist nichts gelöscht")
        let card = try expectNotNil(r.svc.pending.first?.confirmation, "Karte")
        try expectEqual(card.expiresAt, "2026-10-12T08:10", "gilt 10 Minuten")
        try expect(!card.canRemember, "Löschen kennt kein „für dieses Gespräch“")
        let done = await r.svc.confirmAction(card.id)
        try expect(done.isOk, done.errorMessage ?? "")
        let msgs = try await turn.value
        try expect(try r.svc.store.tasks.get(taskId) == nil, "Aufgabe gelöscht")
        try expectEqual(model.requests.count, 2, "zweite Modell-Anfrage nach der Entscheidung")
        let seen = toolAnswers(model, request: 1)
        try expect(seen.contains("\"confirmed\":true") && !seen.contains("NEEDS_CONFIRMATION"), "echtes Ergebnis beim Modell: \(seen)")
        try expectEqual(msgs.last?.content, "Erledigt, die Aufgabe ist weg.", "Antwort des Modells am Ende")
        let stored = try r.svc.store.messages.list(limit: 50)
        try expect(!stored.contains { ($0.content ?? "").hasPrefix("Erledigt:") }, "keine zusätzliche „Erledigt“-Zeile mitten im Zug")
        // Verlauf bleibt gültig: Aufruf, direkt danach sein Ergebnis.
        let i = try expectNotNil(stored.firstIndex { $0.toolCalls?.first?.function.name == "delete_task" }, "Aufruf gespeichert")
        try expectEqual(stored[i + 1].role, .tool, "Ergebnis steht direkt hinter dem Aufruf")
        try expect(r.svc.pending.isEmpty && r.svc.confirmations.waiters.isEmpty, "nichts bleibt offen")
      },

      CheckCase("Löschen-Schleife: wiederholt das Modell nach „Erlauben“ dasselbe Löschen, gibt es keine zweite Karte, sondern „gibt es nicht mehr“") {
        let id = AgentLoopChecks.Box("")
        let call = StubReply.dynamic { StubServer.toolCall("delete_task", JSONValue.object(["id": .string(id.value)]).jsonString()) }
        let r = try await ConnectionMessagingChecks.rig(model: [call, call, StubServer.text("Die Aufgabe ist weg.")])
        id.value = try r.svc.store.tasks.add(title: "Altes Angebot").id
        let model = try expectNotNil(r.model, "Modell-Stub")
        let turn = startTurn(r.svc, "Lösch das alte Angebot")
        try await waitFor("Karte") { r.svc.confirmations.waiters.count == 1 }
        let done = await r.svc.confirmAction(try expectNotNil(r.svc.pending.first, "Karte").confirmation.id)
        try expect(done.isOk, done.errorMessage ?? "")
        try await waitFor("Zug zu Ende (sonst wartet eine zweite Karte)") { !r.svc.chatInFlight }
        try expect(r.svc.pending.isEmpty && r.svc.confirmations.waiters.isEmpty, "keine zweite Karte für eine gelöschte Aufgabe")
        let msgs = try await turn.value
        try expect(toolAnswers(model, request: 2).contains("NOT_FOUND"), "Modell erfährt: gibt es nicht mehr: \(toolAnswers(model, request: 2))")
        try expectEqual(msgs.last?.content, "Die Aufgabe ist weg.")
      },

      CheckCase("Schleife: Ablehnen meldet dem Modell „abgelehnt“, nichts wird gelöscht, die Antwort kommt") {
        let (r, taskId, model) = try await deleteRig("Dann lasse ich sie stehen.")
        let turn = startTurn(r.svc, "Lösch das alte Angebot")
        try await waitFor("Karte") { r.svc.confirmations.waiters.count == 1 }
        await r.svc.rejectAction(try expectNotNil(r.svc.pending.first, "Karte").confirmation.id)
        let msgs = try await turn.value
        try expect(try r.svc.store.tasks.get(taskId) != nil, "Aufgabe bleibt")
        try expect(toolAnswers(model, request: 1).contains("REJECTED"), "Modell erfährt die Ablehnung")
        try expectEqual(msgs.last?.content, "Dann lasse ich sie stehen.")
        try expect(!(try r.svc.store.messages.list(limit: 50)).contains { ($0.content ?? "").hasPrefix("Abgelehnt:") },
                   "keine Zeile mitten im Zug")
      },

      CheckCase("Schleife: Abbruch während des Wartens räumt auf, nichts läuft, der Verlauf bleibt gültig") {
        let (r, taskId, model) = try await deleteRig()
        let turn = startTurn(r.svc, "Lösch das alte Angebot")
        try await waitFor("Karte") { r.svc.confirmations.waiters.count == 1 }
        turn.cancel()
        let outcome = await turn.result
        if case .success = outcome { throw CheckFailure(message: "Abbruch hätte den Zug beenden müssen", location: "") }
        try expect(r.svc.pending.isEmpty, "Karte ist weg")
        try expect(r.svc.confirmations.waiters.isEmpty && !r.svc.chatInFlight, "Zustand aufgeräumt")
        try expect(try r.svc.store.tasks.get(taskId) != nil, "nichts gelöscht")
        try expectEqual(model.requests.count, 1, "keine weitere Modell-Anfrage")
        let stored = try r.svc.store.messages.list(limit: 50)
        let i = try expectNotNil(stored.firstIndex { $0.toolCalls?.first?.function.name == "delete_task" }, "Aufruf gespeichert")
        try expectEqual(stored[i + 1].role, .tool, "Aufruf hat sein Ergebnis")
        try expect((stored[i + 1].content ?? "").contains("CANCELLED"), "als abgebrochen vermerkt")
      },

      CheckCase("Karte läuft mit der Uhr ab: Schleife bekommt „nicht mehr gültig“, nichts wird ausgeführt") {
        let (r, taskId, model) = try await deleteRig("Das ist abgelaufen, frag bitte nochmal.")
        let turn = startTurn(r.svc, "Lösch das alte Angebot")
        try await waitFor("Karte") { r.svc.confirmations.waiters.count == 1 }
        r.clock.advance(seconds: 9 * 60)
        r.svc.expireConfirmations()
        try expectEqual(r.svc.pending.count, 1, "nach 9 Minuten gilt sie noch")
        r.clock.advance(seconds: 2 * 60)
        r.svc.expireConfirmations()
        try expect(r.svc.pending.isEmpty, "nach 11 Minuten abgelaufen")
        let msgs = try await turn.value
        try expect(try r.svc.store.tasks.get(taskId) != nil, "nichts gelöscht")
        try expect(toolAnswers(model, request: 1).contains("EXPIRED"), "Modell erfährt: abgelaufen")
        try expectEqual(msgs.last?.content, "Das ist abgelaufen, frag bitte nochmal.")
      },

      CheckCase("Abgelaufene Karte: „Erlauben“ führt nichts aus (Telegram-Weg ohne wartende Schleife)") {
        let r = try await ConnectionMessagingChecks.rig()
        let task = try r.svc.store.tasks.add(title: "Altes Angebot")
        _ = await r.svc.requestConfirmation(name: "delete_task", argumentsJSON: JSONValue.object(["id": .string(task.id)]).jsonString())
        let card = try expectNotNil(r.svc.pending.first?.confirmation, "Karte")
        r.clock.advance(seconds: 11 * 60)
        let done = await r.svc.confirmAction(card.id)
        try expect(!done.isOk, "abgelehnt")
        try expect((done.errorMessage ?? "").contains("Nicht mehr gültig"), done.errorMessage ?? "")
        try expect(try r.svc.store.tasks.get(task.id) != nil, "nichts gelöscht")
        try expect(r.svc.pending.isEmpty, "Karte entfernt")
        let state = await r.svc.state()
        try expect(state.pendingConfirmations.isEmpty, "Zustand zeigt sie nicht mehr")
      },

      CheckCase("Karte erst nach gültigen Argumenten: fehlende Pflichtangabe ergibt INVALID_ARGS und keine Karte") {
        let r = try await ConnectionMessagingChecks.rig(model: [StubServer.toolCall("delete_task", "{}"), StubServer.text("Mir fehlt die Aufgabe.")])
        let turn = startTurn(r.svc, "Lösch eine Aufgabe")
        let msgs = try await turn.value
        try expect(r.svc.pending.isEmpty, "keine Karte")
        try expect(toolAnswers(try expectNotNil(r.model, "Stub"), request: 1).contains("INVALID_ARGS"), "Modell bekommt die genaue Meldung")
        try expectEqual(msgs.last?.content, "Mir fehlt die Aufgabe.")
      },

      CheckCase("Telegram-Weg bleibt: keine Wartezeit, Karte entsteht, Modell hört „wartet auf Bestätigung“, später Erlauben führt aus") {
        let (r, taskId, model) = try await deleteRig("Bestätige bitte am Mac.")
        let msgs = try await r.svc.chatTurn("Lösch das alte Angebot", systemNote: TelegramRules.note, fromTelegram: true,
                                            telegramUnlocked: false, awaitCards: true)
        try expect(r.svc.confirmations.waiters.isEmpty, "niemand wartet")
        let card = try expectNotNil(r.svc.pending.first?.confirmation, "Karte wartet am Mac")
        try expect(toolAnswers(model, request: 1).contains("NEEDS_CONFIRMATION"), "Modell hört: wartet auf Bestätigung")
        try expectEqual(msgs.last?.content, "Bestätige bitte am Mac.")
        try expect(try r.svc.store.tasks.get(taskId) != nil, "noch nicht gelöscht")
        let done = await r.svc.confirmAction(card.id)
        try expect(done.isOk, done.errorMessage ?? "")
        try expect(try r.svc.store.tasks.get(taskId) == nil, "nach Erlauben gelöscht")
        try expect((try r.svc.store.messages.list(limit: 50)).contains { ($0.content ?? "").hasPrefix("Erledigt:") }, "alte „Erledigt“-Zeile bleibt")
      },

      CheckCase("Für dieses Gespräch erlauben: nur harmlose Schreib-Werkzeuge, nur im Gespräch, nie Löschen/Senden") {
        let never = ["delete_task", "delete_note", "delete_event", "move_event", "cancel_job", "send_mail", "send_message",
                     "archive_mail", "trash_mail", "ask_hermes", "call_webhook", "memory_save", "memory_forget", "remember_fact",
                     "forget_fact", "save_vault_note", "find_secret", "run_shortcut", "mcp_server_tool", "mod_tool"]
        for t in never { try expect(!CoreServices.canRemember(t), "\(t) fragt immer") }
        for t in ["add_task", "add_note", "add_habit"] { try expect(CoreServices.canRemember(t), "\(t) darf erinnert werden") }
        let r = try await ConnectionMessagingChecks.rig()
        let svc = r.svc
        // 1. Anfrage: Karte, mit „für dieses Gespräch“ bestätigt.
        _ = await svc.requestConfirmation(name: "add_task", argumentsJSON: #"{"title":"Belege scannen"}"#, interactive: true)
        let first = try expectNotNil(svc.pending.first?.confirmation, "Karte")
        try expect(first.canRemember, "Karte bietet es an")
        let ok1 = await svc.confirmAction(first.id, rememberForChat: true)
        try expect(ok1.isOk, ok1.errorMessage ?? "")
        // 2. Anfrage im selben Gespräch: keine Karte, läuft ohne Klick.
        let second = await svc.requestConfirmation(name: "add_task", argumentsJSON: #"{"title":"Steuerberater anrufen"}"#, interactive: true)
        let id2 = try expectNotNil(second["confirmation_id"]?.stringValue, "Id")
        try expect(svc.confirmations.auto.contains(id2), "ohne Frage erlaubt")
        let out = await svc.awaitConfirmation(id2)
        try expect(out.contains("\"confirmed\":true"), out)
        try expect(try svc.store.tasks.list().contains { $0.title == "Steuerberater anrufen" }, "angelegt")
        // Telegram (nicht interaktiv): fragt weiter.
        _ = await svc.requestConfirmation(name: "add_task", argumentsJSON: #"{"title":"Per Telegram"}"#, interactive: false)
        try expect(svc.confirmations.auto.isEmpty && svc.pending.count == 1, "Telegram bekommt immer eine Karte")
        svc.pending.removeAll()
        // Löschen: auch mit gesetztem Wunsch kein „für dieses Gespräch“.
        let task = try svc.store.tasks.add(title: "X")
        _ = await svc.requestConfirmation(name: "delete_task", argumentsJSON: JSONValue.object(["id": .string(task.id)]).jsonString(), interactive: true)
        let del = try expectNotNil(svc.pending.first?.confirmation, "Karte Löschen")
        _ = await svc.confirmAction(del.id, rememberForChat: true)
        try expect(svc.confirmations.remembered["main"]?.contains("delete_task") != true, "Löschen wird nie gemerkt")
        // Gespräch leeren: wieder fragen.
        await svc.chatClear()
        try expect(svc.confirmations.remembered.isEmpty, "gilt nur bis zum Leeren des Verlaufs")
        _ = await svc.requestConfirmation(name: "add_task", argumentsJSON: #"{"title":"Nochmal"}"#, interactive: true)
        try expect(svc.confirmations.auto.isEmpty, "im neuen Gespräch wieder eine Karte")
      },

      CheckCase("AgentLoop: wartende Karte wird abgewartet, Ergebnis ersetzt „wartet auf Bestätigung“; ohne Wartefunktion bleibt es wie bisher") {
        let needs = JSONValue.object(["ok": false, "code": "NEEDS_CONFIRMATION", "confirmation_id": "k1", "summary": "Aufgabe löschen"]).jsonString()
        let llm1 = ScriptedLlmClient([.message(AgentLoopChecks.toolCallMessage("add_task", "{}")),
                                      .message(ChatMessage(role: .assistant, content: "Fertig."))])
        var d1 = AgentLoopChecks.deps(llm1, executeTool: { _, _ in needs })
        d1.awaitConfirmation = { id in #"{"ok":true,"confirmed":true,"id":"\#(id)"}"# }
        let out1 = try await AgentLoop.run(d1, history: [], userText: "los")
        let seen1 = llm1.requests[1].messages.compactMap { $0.role == .tool ? $0.content : nil }.joined()
        try expect(seen1.contains("\"confirmed\":true") && seen1.contains("k1") && !seen1.contains("NEEDS_CONFIRMATION"), seen1)
        try expectEqual(out1.last?.content, "Fertig.")
        let llm2 = ScriptedLlmClient([.message(AgentLoopChecks.toolCallMessage("add_task", "{}")),
                                      .message(ChatMessage(role: .assistant, content: "Bitte bestätigen."))])
        _ = try await AgentLoop.run(AgentLoopChecks.deps(llm2, executeTool: { _, _ in needs }), history: [], userText: "los")
        let seen2 = llm2.requests[1].messages.compactMap { $0.role == .tool ? $0.content : nil }.joined()
        try expect(seen2.contains("NEEDS_CONFIRMATION"), "ohne Wartefunktion unverändert")
      },
    ]
  }
}
