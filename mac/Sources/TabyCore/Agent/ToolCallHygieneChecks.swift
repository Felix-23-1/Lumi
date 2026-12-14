// Prüfungen für Paket A „Saubere Tool-Calls“ (docs/design-team/I-harness-ideen.md, Abschnitt 4).
// Grenzen bleiben echt: Modell = geskripteter Client bzw. gestubbtes HTTP, Uhr injiziert, Pausen injiziert.
import Foundation

enum ToolCallHygieneChecks {
  typealias H = AgentLoopChecks

  /// Aufrufe, auf die in `messages` keine Werkzeug-Antwort folgt (so prüft ein OpenAI-kompatibler Server).
  static func unanswered(_ messages: [ChatMessage]) -> [String] {
    var open: [String] = []
    var seen: [String] = []
    for m in messages {
      if m.role == .tool, let id = m.toolCallId { seen.append(id) }
      for c in m.toolCalls ?? [] { open.append(c.id) }
    }
    return open.filter { !seen.contains($0) }
  }

  static func ctx(actor: ActionActor = .assistant) throws -> ToolContext {
    let store = try Store.inMemory(clock: ControllableClock("2024-03-04T08:00"))
    let calendar = ProviderCalendarAccess(providers: [StoreLocalCalendarProvider(events: store.events)], defaultWriteId: nil)
    return ToolContext(store: store, calendar: calendar, mode: .standard, actor: actor)
  }

  static func httpClient(_ replies: [StubReply]) -> (HttpLlmClient, StubServer) {
    let s = StubServer(replies)
    return (HttpLlmClient(config: LlmClientConfig(baseUrl: s.baseUrl, model: "m", apiKey: "k"), session: s.session), s)
  }

  static let cases: [CheckCase] = [
    // Fall 1
    CheckCase("Fall 1: Abbruch zwischen zwei Werkzeugen, im nächsten Turn bekommt jeder Aufruf eine Antwort") {
      let two = ChatMessage(role: .assistant, content: nil, toolCalls: [
        ToolCall(id: "a", name: "add_task", arguments: "{}"), ToolCall(id: "b", name: "add_task", arguments: "{}"),
      ])
      let seen = H.Box<[ChatMessage]>([])
      var d = H.collecting(H.deps(ScriptedLlmClient([.message(two)]), executeTool: { _, _ in
        withUnsafeCurrentTask { $0?.cancel() }
        return #"{"ok":true}"#
      }), into: seen)
      d.maxSteps = 2
      let first = Task { () -> LlmError? in
        do { _ = try await AgentLoop.run(d, history: [], userText: "zwei"); return nil } catch let e as LlmError { return e }
      }
      let firstError = try await first.value
      try expectEqual(firstError?.code, .cancelled)
      // Gespeichert ist: Nutzer, Assistent mit a und b, Antwort a – Antwort b fehlt.
      try expectEqual(seen.value.map(\.role), [.user, .assistant, .tool])
      let llm = ScriptedLlmClient([.message(H.text("Weiter geht's."))])
      _ = try await AgentLoop.run(H.deps(llm), history: seen.value, userText: "nochmal")
      let sent = llm.requests[0].messages
      try expectEqual(unanswered(sent), [], "Anfrage mit offenem Aufruf: \(sent.map(\.role))")
      let repaired = try expectNotNil(sent.first { $0.toolCallId == "b" })
      try expect(repaired.content?.contains("CANCELLED") == true, repaired.content ?? "")
      try expectEqual(repaired.name, "add_task")
    },
    // Fall 2
    CheckCase("Fall 2: nach dem letzten erlaubten Schritt endet der Turn mit einem Text, nicht mit einem Werkzeug-Ergebnis") {
      let llm = ScriptedLlmClient([.message(H.toolCallMessage("add_task", "{}"))])
      var d = H.deps(llm); d.maxSteps = 3
      let result = try await AgentLoop.run(d, history: [], userText: "endlos")
      let last = try expectNotNil(result.last)
      try expectEqual(last.role, .assistant)
      try expect(last.toolCalls == nil && last.content?.isEmpty == false, "letzte Nachricht: \(last)")
    },
    // Fall 2 (Rückfall)
    CheckCase("Fall 2: scheitert die Abschluss-Anfrage, steht ein fester deutscher Satz da; Abbruch wirft weiter") {
      let llm = ScriptedLlmClient([.message(H.toolCallMessage("add_task", "{}")), .message(H.toolCallMessage("add_task", "{}")),
                                   .error(LlmError(.unknown, "kaputt"))])
      var d = H.deps(llm); d.maxSteps = 2
      let result = try await AgentLoop.run(d, history: [], userText: "x")
      try expectEqual(result.last, ChatMessage(role: .assistant, content: AgentLoop.limitSentence))
      let sys = try expectNotNil(llm.requests.last?.messages.first?.content)
      try expect(sys.contains("Rufe keine Werkzeuge mehr auf"), "Hinweis im Systemprompt der Abschluss-Anfrage")
    },
    CheckCase("Fall 2: antwortet das Modell in der Abschluss-Anfrage doch mit Werkzeug, zählt nur der Text oder der feste Satz") {
      let llm = ScriptedLlmClient([.message(H.toolCallMessage("add_task", "{}"))])
      var d = H.deps(llm); d.maxSteps = 1
      let result = try await AgentLoop.run(d, history: [], userText: "x")
      try expect(result.last?.toolCalls == nil, "kein Werkzeugaufruf in der letzten Nachricht")
      try expectEqual(result.last?.content, AgentLoop.limitSentence)
    },
    // Fall 1 (Randfälle)
    CheckCase("Fall 1: repairHistory ergänzt fehlende Antworten, entfernt verwaiste und lässt Ganzes unberührt") {
      let whole = [ChatMessage(role: .user, content: "a"), H.toolCallMessage("add_task", "{}"),
                   ChatMessage(role: .tool, content: "{}", name: "add_task", toolCallId: "c1"), H.text("ok")]
      try expectEqual(AgentLoop.repairHistory(whole), whole)
      let broken = [H.toolCallMessage("add_task", "{}"), ChatMessage(role: .user, content: "weiter"),
                    ChatMessage(role: .tool, content: "{}", name: "x", toolCallId: "zzz")]
      let fixed = AgentLoop.repairHistory(broken)
      try expectEqual(fixed.map(\.role), [.assistant, .tool, .user])
      try expectEqual(fixed[1].toolCallId, "c1")
    },
    // Fall 3
    CheckCase("Fall 3: hängendes Werkzeug wird nach dem Zeitlimit abgebrochen (Uhr/Pause injiziert), TIMEOUT geht ans Modell") {
      let llm = ScriptedLlmClient([.message(H.toolCallMessage("add_task", "{}")), .message(H.text("Ging nicht."))])
      let slept = H.Box<[TimeInterval]>([])
      var d = H.deps(llm, executeTool: { _, _ in
        try await Task.sleep(nanoseconds: 3_600_000_000_000)
        return #"{"ok":true}"#
      })
      d.sleep = { slept.value.append($0) }  // Zeitlimit läuft sofort ab, ohne zu warten
      let result = try await AgentLoop.run(d, history: [], userText: "x")
      let content = try expectNotNil(result.first { $0.role == .tool }?.content)
      try expect(content.contains("TIMEOUT") && !ForeignContent.isWrapped(content), content)
      try expectEqual(slept.value, [AgentLoop.toolTimeout])
      try expectEqual(result.last, H.text("Ging nicht."))
    },
    CheckCase("Fall 3: ask_hermes darf länger; ein Werkzeug, das in der Zeit fertig wird, liefert sein Ergebnis") {
      let llm = ScriptedLlmClient([.message(H.toolCallMessage("add_task", "{}", id: "a")), .message(H.text("ok"))])
      let seen = H.Box<[TimeInterval]>([])
      var d = H.deps(llm)
      d.sleep = { seen.value.append($0); try await Task.sleep(nanoseconds: 3_600_000_000_000) }
      let result = try await AgentLoop.run(d, history: [], userText: "x")
      try expectEqual(result.first { $0.role == .tool }?.content, ForeignContent.wrap(#"{"ok":true}"#))
      try expectEqual(AgentLoop.longToolTimeouts["ask_hermes"], 660)
    },
    // Fall 11
    CheckCase("Fall 11: 429 wird zweimal mit Pause wiederholt, dann klappt es (Pausen injiziert)") {
      let (http, stub) = httpClient([.json(status: 429, body: "{}"), .json(status: 503, body: "{}"), StubServer.text("da")])
      let pauses = H.Box<[TimeInterval]>([])
      let c = RetryingLlmClient(primary: http, pauses: [2, 6], sleep: { pauses.value.append($0) })
      let m = try await c.chat(messages: [ChatMessage(role: .user, content: "x")], tools: nil)
      try expectEqual(m.content, "da")
      try expectEqual(stub.requests.count, 3)
      try expectEqual(pauses.value, [2, 6])
    },
    CheckCase("Fall 11: Schlüssel/Guthaben-Fehler werden nicht wiederholt; nach zwei Wiederholungen kommt der Fehler") {
      let (a, sa) = httpClient([.json(status: 401, body: "{}")])
      do {
        _ = try await RetryingLlmClient(primary: a, sleep: { _ in }).chat(messages: [], tools: nil)
        throw fail("sollte werfen")
      } catch let e as LlmError { try expectEqual(e.code, .auth) }
      try expectEqual(sa.requests.count, 1)
      let (b, sb) = httpClient([.json(status: 429, body: "{}")])
      do {
        _ = try await RetryingLlmClient(primary: b, sleep: { _ in }).chat(messages: [], tools: nil)
        throw fail("sollte werfen")
      } catch let e as LlmError { try expectEqual(e.code, .rateLimit) }
      try expectEqual(sb.requests.count, 3)
    },
    CheckCase("Fall 11: nach den Wiederholungen übernimmt das Ausweichmodell, scheitert es auch, zählt der erste Fehler") {
      let (primary, sp) = httpClient([.json(status: 500, body: "{}")])
      let (cheap, sc) = httpClient([StubServer.text("billig")])
      let used = H.Box(false)
      let c = RetryingLlmClient(primary: primary, fallback: cheap, sleep: { _ in })
      c.onFallback = { used.value = true }
      let m = try await c.chat(messages: [], tools: nil)
      try expectEqual(m.content, "billig")
      try expect(used.value, "onFallback")
      try expectEqual(sp.requests.count, 3)
      try expectEqual(sc.requests.count, 1)
      let (bad, _) = httpClient([.json(status: 401, body: "{}")])
      let d = RetryingLlmClient(primary: primary, fallback: bad, sleep: { _ in })
      do { _ = try await d.chat(messages: [], tools: nil); throw fail("sollte werfen") } catch let e as LlmError {
        try expectEqual(e.code, .unknown)
      }
    },
    CheckCase("Fall 11: Kern – 429 im Chat wird mit eingespielten Pausen wiederholt, dann kommt die Antwort") {
      let stub = StubServer([.json(status: 429, body: "{}"), .json(status: 429, body: "{}"), StubServer.text("Hallo zurück")])
      let pauses = H.Box<[TimeInterval]>([])
      var opts = CoreServices.Options(databasePath: nil, socketPath: nil, clock: ControllableClock("2026-10-12T08:00"),
                                      keyStore: InMemoryApiKeyStore(), systemNotifier: SinkNotifier(),
                                      session: stub.session, plannerInterval: nil)
      opts.appleIntelligence = false
      opts.llmSleep = { pauses.value.append($0) }
      let svc = try await MainActor.run { try CoreServices(options: opts) }
      _ = await svc.updateSettings(
        SettingsPatch(llmBaseUrl: stub.baseUrl, llmModel: "m", cloudConsentAt: PrivacyChecks.consent(for: stub.baseUrl)),
        apiKey: "sk-integration-test")
      let reply = try await svc.chatSend("Wie geht es dir?")
      try expectEqual(reply.last?.content, "Hallo zurück")
      try expectEqual(stub.requests.count, 3)
      try expectEqual(pauses.value, [2, 6])
    },
    // Fall 4
    CheckCase("Fall 4: eigene Fehlermeldungen von Lumi stehen nicht im Fremd-Block") {
      let llm = ScriptedLlmClient([.message(H.toolCallMessage("nix", "{}")), .message(H.text("ok"))])
      let result = try await AgentLoop.run(H.deps(llm), history: [], userText: "x")
      let content = try expectNotNil(result.first { $0.role == .tool }?.content)
      try expect(!ForeignContent.isWrapped(content), content)
      try expect(content.contains("UNKNOWN_TOOL"), content)
    },
    // Fall 5
    CheckCase("Fall 5: riesiges Werkzeug-Ergebnis wird zentral gekürzt, mit Hinweis") {
      let llm = ScriptedLlmClient([.message(H.toolCallMessage("add_task", "{}")), .message(H.text("ok"))])
      let big = String(repeating: "x", count: 100_000)
      let result = try await AgentLoop.run(
        H.deps(llm, executeTool: { _, _ in #"{"ok":true,"text":""# + big + #""}"# }), history: [], userText: "x")
      let content = try expectNotNil(result.first { $0.role == .tool }?.content)
      try expect(content.count < 30_000, "Länge \(content.count)")
      try expect(content.contains("gekürzt"), "Hinweis fehlt")
      try expect(ForeignContent.isWrapped(content), "Nutzlast bleibt im Fremd-Block")
    },
    // Fall 7 und 8
    CheckCase("Fall 7: unbekanntes Feld (due_date statt due) wird abgelehnt, die Meldung nennt Feld und erlaubte Felder") {
      let r = await ToolRegistry.execute(name: "add_task", argumentsJSON: #"{"title":"Zahnarzt","due_date":"2026-01-02"}"#,
                                         ctx: try ctx())
      try expectEqual(r["ok"], .bool(false), r.jsonString())
      try expectEqual(r["code"]?.stringValue, "INVALID_ARGS")
      let e = r["error"]?.stringValue ?? ""
      try expect(e.contains("due_date") && e.contains("due"), e)
    },
    CheckCase("Fall 7: falscher Typ und fehlendes Pflichtfeld nennen Feld und erwartete Form") {
      let wrongType = await ToolRegistry.execute(name: "add_task", argumentsJSON: #"{"title":5}"#, ctx: try ctx())
      try expectEqual(wrongType["code"]?.stringValue, "INVALID_ARGS")
      let e1 = wrongType["error"]?.stringValue ?? ""
      try expect(e1.contains("title") && e1.contains("Text") && e1.contains("Zahl"), e1)
      let missing = await ToolRegistry.execute(name: "add_task", argumentsJSON: "{}", ctx: try ctx())
      let e2 = missing["error"]?.stringValue ?? ""
      try expect(e2.contains("Pflichtfeld \"title\"") && e2.contains("Erwartet: {"), e2)
    },
    CheckCase("Fall 7: gültige Argumente laufen weiter, Aufrufe der Oberfläche (Nutzer) werden nicht am Schema gemessen") {
      let ok = await ToolRegistry.execute(name: "add_task", argumentsJSON: #"{"title":"Zahnarzt","due":"2026-01-02"}"#,
                                          ctx: try ctx())
      try expectEqual(ok["ok"], .bool(true), ok.jsonString())
      let ui = await ToolRegistry.execute(name: "add_task", args: ["title": "Z", "zusatz": 1], ctx: try ctx(actor: .user))
      try expectEqual(ui["ok"], .bool(true), ui.jsonString())
    },
    CheckCase("Fall 8: kaputtes JSON nennt, dass es abgeschnitten wirkt, und die erwartete Form") {
      let r = await ToolRegistry.execute(name: "add_task", argumentsJSON: #"{"title":"Zahn"#, ctx: try ctx())
      try expectEqual(r["code"]?.stringValue, "INVALID_ARGS")
      let e = r["error"]?.stringValue ?? ""
      try expect(e.contains("abgeschnitten") && e.contains("Erwartet: {"), e)
    },
    // Fall 9
    CheckCase("Fall 9: finish_reason length – halbe Werkzeug-Argumente werden verworfen, Text bekommt einen Hinweis") {
      let body = #"""
      {"choices":[{"finish_reason":"length","message":{"role":"assistant","content":"Ich lege an",
      "tool_calls":[{"id":"c1","type":"function","function":{"name":"add_task","arguments":"{\"title\":\"hal"}}]}}]}
      """#
      let (client, stub) = httpClient([.json(status: 200, body: body)])
      let m = try await client.chat(messages: [ChatMessage(role: .user, content: "x")], tools: H.tools)
      try expectEqual(stub.requests.count, 1)
      try expect(m.toolCalls == nil, "halber Aufruf blieb: \(String(describing: m.toolCalls))")
      try expect(m.content?.contains("abgeschnitten") == true, m.content ?? "")
    },
    CheckCase("Fall 9: abgeschnittener Strom – vollständige Aufrufe bleiben, nichts Brauchbares → Fehler") {
      let line = { (delta: String, finish: String) in
        "data: {\"choices\":[{\"delta\":\(delta),\"finish_reason\":\(finish)}]}\n"
      }
      var acc = ChatStreamAccumulator(configuredModel: "m")
      _ = try acc.feed(line(#"{"tool_calls":[{"index":0,"id":"c1","function":{"name":"add_task","arguments":"{\"title\":\"ha"}}]}"#, "null")
        .trimmingCharacters(in: .newlines))
      _ = try acc.feed(line(#"{}"#, #""length""#).trimmingCharacters(in: .newlines))
      _ = try acc.feed("data: [DONE]")
      do {
        _ = try acc.message()
        throw fail("sollte werfen: nur ein halber Aufruf, kein Text")
      } catch let e as LlmError {
        try expectEqual(e.code, .badResponse)
        try expect(e.message.contains("abgeschnitten"), e.message)
      }
    },
  ]
}
