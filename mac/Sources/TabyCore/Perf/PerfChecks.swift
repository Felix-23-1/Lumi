// Harte Prüfungen zu den Performance-Paketen (docs/design-team/P-performance-bauplan.md): nur deterministische Größen,
// Zähler und Gleichwertigkeit mit der alten Rechenweise, keine Zeiten (die stehen in PerfBench).
import Foundation

enum PerfChecks {
  /// Die alte Rechenweise von `ContextBudget.isOk`: ganzer Baum, dann `ok` lesen.
  static func oldIsOk(_ result: String?) -> Bool {
    guard let result, let json = JSONValue.parse(ForeignContent.unwrap(result)) else { return false }
    return json["ok"] == .bool(true)
  }

  static func tasksCtx(_ count: Int) throws -> ToolContext {
    let store = try Store.inMemory(clock: ControllableClock("2026-12-16T09:00"))
    try store.db.transaction {
      for i in 0..<count {
        _ = try store.tasks.add(title: "Aufgabe \(i) mit etwas Text", notes: i % 2 == 0 ? String(repeating: "Notiz ", count: 20) : nil,
                                due: i % 3 == 0 ? "2026-12-\(String(format: "%02d", 1 + i % 28))" : nil, tags: ["a", "b"])
      }
    }
    return ToolContext(store: store, calendar: ProviderCalendarAccess(providers: [StoreLocalCalendarProvider(events: store.events)],
                                                                      defaultWriteId: nil), mode: .standard, actor: .assistant)
  }

  @MainActor static var cases: [CheckCase] { [
    CheckCase("Perf: isOk liest das oberste `ok` ohne Parse, gleich wie der Baum (Gegenprobe über viele Formen)") {
      let big = "{\"items\":[" + String(repeating: "{\"ok\":false,\"s\":\"a\\\"}{\"},", count: 50) + "{}]"
      let corpus: [String?] = [
        nil, "", "   ", "[]", "42", "\"ok\"", "{}", "{\"ok\":true}", "{\"ok\":false}", "{\"ok\" : true }", " \n{\"ok\":true}\n ",
        "{\"count\":3,\"ok\":true}", "{\"code\":\"X\",\"error\":\"e\",\"ok\":false}", "{\"ok\":\"true\"}", "{\"ok\":1}", "{\"ok\":null}",
        "{\"ok\":truee}", "{\"ok\":true1}", "{\"okay\":true}", "{\"x\":{\"ok\":true}}", "{\"x\":{\"ok\":true},\"ok\":false}",
        "{\"x\":[{\"ok\":true}],\"ok\":true}", "{\"s\":\"{\\\"ok\\\":true}\",\"ok\":false}", "{\"s\":\"\\\\\",\"ok\":true}",
        "{\"a\":\"ok\",\"ok\":true}", "{\"ok\":true", "{\"ok\":true,\"x\":[1,2", "{\"ok\":true,\"x\":\"abc", "{\"ok\":true}}", "{\"ok\":true}x",
        "{\"ok\":true} ", "{\"ok\":true,\"tasks\":[{\"id\":\"1\"}]}\n[gekürzt: 20000 von 25000 Zeichen gezeigt.]", "{]", "{\"ok\":true]",
        ForeignContent.wrap("{\"ok\":true,\"tasks\":[{\"id\":\"1\"}]}"), ForeignContent.wrap("{\"kategorien\":\"x\",\"ok\":true,\"overview\":{\"a\":[]}}"),
        ForeignContent.wrap("kein json"), ForeignContent.wrap(big), "{\"ok\":true,\"ok\":false}", "{\"ok\":false,\"ok\":true}",
        ToolJSON.ok(["a": .string("ß ü \u{1F600}"), "n": .number(1.5)]).jsonString(),
        ToolJSON.failure(code: "X", error: "Fehler: \"zitiert\" {Klammer}").jsonString(),
      ]
      for c in corpus { try expectEqual(ContextBudget.isOk(c), oldIsOk(c), "isOk weicht ab bei: \(String((c ?? "nil").prefix(80)))") }
    },
    CheckCase("Perf: Verlaufskürzung nennt den Ausgang jedes Werkzeugs wie mit dem Baum") {
      var history: [ChatMessage] = []
      for i in 0..<60 {
        history.append(ChatMessage(role: .user, content: "Frage \(i)"))
        history.append(ChatMessage(role: .assistant, content: nil, toolCalls: [ToolCall(id: "c\(i)", name: "list_tasks", arguments: "{}")]))
        let ok = i % 3 != 0
        let body = ok ? "{\"ok\":true,\"tasks\":[" + String(repeating: "{\"id\":\"x\",\"title\":\"t\"},", count: 80) + "{}]}"
          : ToolJSON.failure(code: "X", error: "kaputt").jsonString()
        history.append(ChatMessage(role: .tool, content: ForeignContent.wrap(body), name: "list_tasks", toolCallId: "c\(i)"))
        history.append(ChatMessage(role: .assistant, content: "Antwort \(i)"))
      }
      let compacted = ContextBudget.compact(history, budget: 8_000)
      try expect(compacted.count < history.count && (compacted.first?.content ?? "").hasPrefix(ContextBudget.title), "Verlauf wurde gekürzt")
      // Gegenprobe ohne Zeilenlimit: Zahl der „ok“ und „fehlgeschlagen“ je Werkzeug wie mit der alten Rechenweise.
      let summary = ContextBudget.summary(of: history, cap: 1_000_000)
      var expectedOk = 0, expectedBad = 0
      for m in history where m.role == .tool { if oldIsOk(m.content) { expectedOk += 1 } else { expectedBad += 1 } }
      try expect(expectedOk > 0 && expectedBad > 0, "beide Ausgänge im Verlauf")
      try expectEqual(summary.components(separatedBy: "list_tasks (ok)").count - 1, expectedOk)
      try expectEqual(summary.components(separatedBy: "list_tasks (fehlgeschlagen)").count - 1, expectedBad)
    },
    CheckCase("Perf: Einstellungen werden bis zur nächsten Änderung nur einmal gelesen; jede Änderung (auch von Hand) wirkt sofort") {
      let store = try Store.inMemory(clock: ControllableClock("2026-12-16T09:00"))
      let before = store.settings.loads
      for _ in 0..<20 { _ = try store.settings.get() }
      try expectEqual(store.settings.loads - before, 1, "20 Zugriffe, eine Abfrage")
      _ = try store.settings.update(SettingsPatch(llmModel: "m1"), hasApiKey: false)
      try expectEqual(try store.settings.get().llmModel, "m1")
      try expectEqual(try store.settings.get().llmModel, "m1")
      try expectEqual(store.settings.loads - before, 2, "nach update genau eine neue Abfrage")
      _ = try store.db.run("INSERT INTO app_settings (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value",
                           [.text("llmModel"), .text("\"von-hand\"")])
      try expectEqual(try store.settings.get().llmModel, "von-hand", "Schreibzugriff am Repository vorbei")
      // Zurückgerollte Änderung darf keinen Zwischenstand stehen lassen.
      _ = try? store.db.transaction {
        _ = try store.db.run("UPDATE app_settings SET value = ? WHERE key = ?", [.text("\"roll\""), .text("llmModel")])
        try expectEqual(try store.settings.get().llmModel, "roll")
        throw CheckFailure(message: "abbrechen", location: "")
      }
      try expectEqual(try store.settings.get().llmModel, "von-hand", "nach Rollback wieder der gespeicherte Wert")
      try store.db.run("DELETE FROM app_settings")
      try expectEqual(try store.settings.get().llmModel, TabySettings.defaults.llmModel, "Löschen wirkt")
    },
    CheckCase("Perf: list_tasks begrenzt an der Quelle (Seite, total, more, offset) und bleibt bei 500 Aufgaben unter der Kappung") {
      let ctx = try tasksCtx(500)
      let first = await executeTool(name: "list_tasks", args: [:], ctx: ctx)
      try expectEqual(first["ok"], .bool(true))
      try expectEqual(first["tasks"]?.arrayValue?.count, listTasksDefaultLimit)
      try expectEqual(first["total"]?.numberValue, 500)
      try expectEqual(first["more"]?.numberValue, Double(500 - listTasksDefaultLimit))
      try expect(first.jsonString().count <= AgentLoop.toolResultLimit, "Ergebnis \(first.jsonString().count) Zeichen vor der Kappung")
      let second = await executeTool(name: "list_tasks", args: ["offset": 60, "limit": 10], ctx: ctx)
      try expectEqual(second["tasks"]?.arrayValue?.count, 10)
      try expectEqual(second["more"]?.numberValue, 430)
      let a = Set(first["tasks"]?.arrayValue?.compactMap { $0["id"]?.stringValue } ?? []), b = Set(second["tasks"]?.arrayValue?.compactMap { $0["id"]?.stringValue } ?? [])
      try expect(a.isDisjoint(with: b) && b.count == 10, "Seiten überschneiden sich nicht")
      let last = await executeTool(name: "list_tasks", args: ["offset": 495, "limit": 200], ctx: ctx)
      try expectEqual(last["tasks"]?.arrayValue?.count, 5)
      try expectEqual(last["more"]?.numberValue, 0)
      for bad: JSONValue in [["limit": 0], ["limit": 201], ["offset": -1], ["limit": "x"], ["limit": 1.5]] {
        let r = await executeTool(name: "list_tasks", args: bad, ctx: ctx)
        try expectEqual(r["code"]?.stringValue, "INVALID_ARGS", "\(bad)")
      }
    },
  ] }
}
