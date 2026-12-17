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

// MARK: - Payload-Diät (Paket P3)

extension PerfChecks {
  static func manyTasks(_ n: Int, prefix: String = "Aufgabe") -> [TabyTask] {
    (0..<n).map { i in
      TabyTask(id: "id-\(prefix)-\(i)-" + String(repeating: "x", count: 20), title: "\(prefix) \(i) mit etwas Text",
               notes: String(repeating: "Notiz ", count: 20), due: "2026-12-16T1\(i % 10):00", createdAt: "2026-12-01T08:00",
               tags: ["a", "b"])
    }
  }

  @MainActor static var payloadCases: [CheckCase] { [
    CheckCase("Perf: Systemprompt bleibt bei 500 Aufgaben klein, nennt den Rest als Zahl und führt keine Notizen mit") {
      let clock = ControllableClock("2026-12-16T09:00")
      let big = Overview(overdueTasks: manyTasks(200, prefix: "Alt"), todayTasks: manyTasks(150, prefix: "Heute"), upcomingTasks: manyTasks(150, prefix: "Bald"))
      let p = SystemPrompt.build(clock: clock, personality: .ruhig, customInstructions: "", overview: big, settings: .defaults)
      let bare = SystemPrompt.build(clock: clock, personality: .ruhig, customInstructions: "", overview: .empty, settings: .defaults)
      try expect(p.count <= 12_000, "Systemprompt bei 500 Aufgaben: \(p.count) Zeichen")
      try expect(p.count - bare.count <= 8_000, "Überblick-Anteil: \(p.count - bare.count) Zeichen")
      try expect(!p.contains("Notiz Notiz"), "Aufgaben-Notizen nicht im Prompt")
      let json = try expectNotNil(JSONValue.parse(SystemPrompt.overviewJSON(big)))
      try expectEqual(json["overdueTasks"]?.arrayValue?.count, SystemPrompt.maxOverdueInPrompt)
      try expectEqual(json["todayTasks"]?.arrayValue?.count, SystemPrompt.maxTodayInPrompt)
      try expectEqual(json["upcomingTasks"]?.arrayValue?.count, SystemPrompt.maxUpcomingInPrompt)
      let hidden = try expectNotNil(json["nichtAufgefuehrt"])
      try expectEqual(hidden["ueberfaelligeAufgaben"]?.numberValue, Double(200 - SystemPrompt.maxOverdueInPrompt))
      try expectEqual(hidden["heutigeAufgaben"]?.numberValue, Double(150 - SystemPrompt.maxTodayInPrompt))
      try expectEqual(hidden["kommendeAufgaben"]?.numberValue, Double(150 - SystemPrompt.maxUpcomingInPrompt))
      try expect(hidden["hinweis"]?.stringValue?.contains("list_tasks") == true, "Hinweis nennt das Werkzeug zum Nachladen")
      // Die ersten Aufgaben bleiben (Reihenfolge der Quelle), mit Id, Titel und Fälligkeit.
      let first = try expectNotNil(json["todayTasks"]?.arrayValue?.first)
      try expectEqual(first["title"]?.stringValue, "Heute 0 mit etwas Text")
      try expect(first["id"]?.stringValue?.hasPrefix("id-Heute-0-") == true && first["due"]?.stringValue != nil)
    },
    CheckCase("Perf: kleiner Überblick bleibt vollständig und ohne Kürzungshinweis") {
      let o = Overview(overdueTasks: manyTasks(2, prefix: "A"), todayTasks: manyTasks(3, prefix: "H"), upcomingTasks: manyTasks(4, prefix: "K"))
      let json = try expectNotNil(JSONValue.parse(SystemPrompt.overviewJSON(o)))
      try expectEqual(json["overdueTasks"]?.arrayValue?.count, 2)
      try expectEqual(json["todayTasks"]?.arrayValue?.count, 3)
      try expectEqual(json["upcomingTasks"]?.arrayValue?.count, 4)
      try expect(json["nichtAufgefuehrt"] == nil, "nichts gekürzt, kein Hinweis")
    },
    CheckCase("Perf: der Überblick wird je Zug nur nach verändernden Werkzeugen neu geholt") {
      // Lesen, Lesen, Antwort: ein Abruf. Mit add_task dazwischen: ein weiterer Abruf in der folgenden Runde.
      func run(_ names: [String]) async throws -> Int {
        let calls = AgentLoopChecks.Box(0)
        var steps: [ScriptedLlmClient.Step] = names.enumerated().map { .message(AgentLoopChecks.toolCallMessage($1, "{}", id: "c\($0)")) }
        steps.append(.message(AgentLoopChecks.text("Fertig")))
        let tools = names.map { ToolDef(name: $0, description: "x", parameters: [:]) }
        var d = AgentLoopChecks.deps(ScriptedLlmClient(steps), overview: { calls.value += 1; return .empty })
        d.tools = tools
        _ = try await AgentLoop.run(d, history: [], userText: "Was steht an?")
        return calls.value
      }
      let readOnly = try await run(["list_tasks", "get_overview"])
      let mutating = try await run(["list_tasks", "add_task"])
      let unknown = try await run(["unbekannt_x"])
      let none = try await run([])
      try expectEqual(readOnly, 1, "nur lesende Werkzeuge: ein Überblick für alle drei Runden")
      try expectEqual(mutating, 2, "add_task ändert den Stand: neue Abfrage für die letzte Runde")
      try expectEqual(unknown, 2, "unbekannte Werkzeuge gelten als verändernd")
      try expectEqual(none, 1)
    },
  ] }
}

// MARK: - Datenbank-Hygiene (Paket P5)

extension PerfChecks {
  static func plan(_ db: Database, _ sql: String, _ params: [SQLValue] = []) throws -> String {
    try db.query("EXPLAIN QUERY PLAN " + sql, params).map { $0.text("detail") }.joined(separator: " | ")
  }

  @MainActor static var reminderCases: [CheckCase] { [
    CheckCase("Perf: heiße Erinnerungs-Abfragen nutzen einen Index (kein SCAN reminders)") {
      let store = try Store.inMemory(clock: ControllableClock("2026-12-16T09:00"))
      try expect(try store.db.appliedMigrations().contains(40), "Migration 40 angewendet")
      let queries: [(String, String, [SQLValue])] = [
        ("find", "SELECT * FROM reminders WHERE source = ? AND source_ref = ?", [.text("task"), .text("x")]),
        ("listPending", "SELECT * FROM reminders WHERE fired_at IS NULL AND acknowledged_at IS NULL ORDER BY due_at, rowid", []),
        ("listOpen", "SELECT * FROM reminders WHERE fired_at IS NULL ORDER BY due_at, rowid", []),
        ("listMissed", "SELECT * FROM reminders WHERE fired_at IS NULL AND acknowledged_at IS NULL AND due_at < ? ORDER BY due_at, rowid", [.text("2026-12-16T09:00")]),
      ]
      for (name, sql, params) in queries {
        let p = try plan(store.db, sql, params)
        try expect(!p.contains("SCAN reminders"), "\(name): \(p)")
        try expect(p.contains("USING INDEX"), "\(name) ohne Index: \(p)")
      }
    },
    CheckCase("Perf: listPending liefert genau die offenen Erinnerungen (wie listAll gefiltert), auch bei langer Historie") {
      let store = try Store.inMemory(clock: ControllableClock("2026-12-16T09:00"))
      for i in 0..<300 {
        let r = try store.reminders.add(source: .task, sourceRef: "t\(i)", dueAt: "2026-12-\(String(format: "%02d", 1 + i % 28))T10:00")
        if i % 3 == 0 { try store.reminders.markFired(r.id, at: "2026-12-16T09:00") }
        if i % 5 == 0 { try store.reminders.acknowledge([r.id], at: "2026-12-16T09:01") }
      }
      let all = try store.reminders.listAll().filter { $0.firedAt == nil && $0.acknowledgedAt == nil }
      let pending = try store.reminders.listPending()
      try expect(!pending.isEmpty && pending.count < 300, "gemischter Bestand")
      try expectEqual(pending, all, "gleiche Zeilen in gleicher Reihenfolge")
      // Der Standard für Speicher ohne eigene Abfrage (In-Memory) liefert dasselbe.
      let memory = InMemoryPlannerReminderStore()
      for r in try store.reminders.listAll() { try memory.upsert(r) }
      try expectEqual(try memory.listPending(), all)
    },
  ] }
}

// MARK: - Vault-Index (Paket P2)

extension PerfChecks {
  /// Zeit ohne Uhr: jeder Aufruf geht `step` Millisekunden weiter.
  final class StepClock: @unchecked Sendable {
    private let lock = NSLock()
    private var t = 0.0
    let step: Double
    init(step: Double) { self.step = step }
    func now() -> Double { lock.lock(); defer { lock.unlock() }; t += step; return t }
  }

  @MainActor static var vaultCases: [CheckCase] { [
    CheckCase("Perf: Falten über ASCII-Schnellweg gleich dem allgemeinen Weg (Umlaute, ß, Akzente, Emoji, Mehrfachzeichen)") {
      let pool = Array("ABCxyz 0189 \t\n\r\n.,-#äÄöÖüÜßẞéÉèñÑçÇøØåÅğİıΣσςЖж日本語😀👨‍👩‍👧🇩🇪e\u{301}a\u{308}ǅ")
      var s = String(pool)
      var seed: UInt64 = 42
      for _ in 0..<4_000 { seed = seed &* 6364136223846793005 &+ 1442695040888963407; s.append(pool[Int(seed >> 33) % pool.count]) }
      for c in s { try expectEqual(VaultIndex.foldChar(c), VaultIndex.foldCharSlow(c), "foldChar(\(c.unicodeScalars.map { String($0.value, radix: 16) }))") }
      var slow = "", slowOrigin: [Int] = []
      var prevS = false
      var chars: [Character] = []
      for (i, c) in s.enumerated() {
        let f = VaultIndex.foldCharSlow(c)
        if f == "s", prevS, chars.last == "s" { prevS = false; continue }
        prevS = f == "s"; chars.append(f); slowOrigin.append(i)
      }
      slow = String(chars)
      let fast = VaultIndex.foldMapped(s)
      try expectEqual(String(fast.chars), slow, "gefalteter Text")
      try expectEqual(fast.origin, slowOrigin, "Ausgangsstellen für Ausschnitte")
    },
    CheckCase("Perf: zweite Verbindung teilt die Datei, hält aber nie die Sperre der Hauptverbindung") {
      let path = CheckTemp.root.appendingPathComponent("perf-side-\(UUID().uuidString).sqlite").path
      defer { for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: path + suffix) } }
      let main = try Database.open(path: path)
      let side = main.sideConnection()
      try expect(side !== main, "eigene Verbindung für Dateien")
      let memory = try Database.openInMemory()
      try expect(memory.sideConnection() === memory, "flüchtige Datenbank: dieselbe Verbindung")
      var finished = false
      try side.transaction {
        _ = try side.run("INSERT INTO vault_meta (key, value) VALUES ('k', 'v')")
        // Während die Nebenverbindung mitten in einer Schreib-Transaktion steckt, liest ein anderer Thread die Hauptverbindung.
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global().async { _ = try? main.query("SELECT COUNT(*) AS n FROM app_settings"); finished = true; done.signal() }
        try expect(done.wait(timeout: .now() + 3) == .success, "Hauptverbindung musste auf die Nebenverbindung warten")
      }
      try expect(finished)
      try expectEqual(try main.query("SELECT value FROM vault_meta WHERE key = 'k'").first?.string("value"), "v", "Schreibzugriff der Nebenverbindung ist in der Datei")
    },
    CheckCase("Perf: Index schreibt in kurzen Transaktionen (Zeitbudget je Transaktion), Ergebnis wie am Stück") {
      var files: [String: String] = [:]
      for n in 0..<40 { files["n\(n).md"] = "# Notiz \(n)\nDer Zahnarzttermin \(n) ist am Montag um zehn Uhr und das Budget steht." }
      let root = try AuditVaultChecks.tempVault(files)
      let i = try VaultSearchChecks.index()
      let clock = StepClock(step: 20)  // jeder Zeitabruf = 20 ms
      let r = i.sync(root: root, folders: [""], now: VaultSearchChecks.t0, nowMs: clock.now)
      try expect(r.complete && r.indexed == 40, "alle 40 Dateien: \(r)")
      try expect(r.transactions >= 40 / 3, "höchstens drei Dateien je Transaktion, war \(r.transactions) Transaktionen")
      try expectEqual(try VaultSearchChecks.count(i, "vault_files"), 40)
      try expectEqual(VaultSearchChecks.paths(i, "Zahnarzttermin", root).count, 10, "Suche liefert (Limit 10)")
      let again = i.sync(root: root, folders: [""], now: VaultSearchChecks.t0)
      try expect(again.indexed == 0 && again.unchanged == 40, "zweiter Lauf ohne Änderung: \(again)")
    },
    CheckCase("Perf: Vault-Index in Datei-Datenbank: Hauptverbindung bleibt frei und der Index bleibt abfragbar") {
      let path = CheckTemp.root.appendingPathComponent("perf-vault-\(UUID().uuidString).sqlite").path
      defer { for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: path + suffix) } }
      let main = try Database.open(path: path)
      var files: [String: String] = [:]
      for n in 0..<60 { files["d\(n).md"] = "# Dokument \(n)\nBesprechung zur Quartalsplanung Nummer \(n)." }
      let root = try AuditVaultChecks.tempVault(files)
      let index = VaultIndex(db: main.sideConnection())
      let r = index.sync(root: root, folders: [""], now: VaultSearchChecks.t0)
      try expectEqual(r.indexed, 60)
      try expectEqual(try main.query("SELECT COUNT(*) AS n FROM vault_files").first?.int("n"), 60, "Hauptverbindung sieht die Zeilen")
      try expect(!index.search(query: "Quartalsplanung", limit: 5, root: root, folders: [""]).isEmpty, "Suche über die Nebenverbindung")
    },
    CheckCase("Perf: Zeitbudget für das Auto-Nachschlagen: wer zuerst fertig ist, gewinnt; der zweite wird ignoriert") {
      let a = VaultAutoRace()
      let first: (String, Bool) = await withCheckedContinuation { c in a.start(c); a.finish(("suche", true)); a.finish(("", false)) }
      try expectEqual(first.0, "suche")
      let b = VaultAutoRace()
      let second: (String, Bool) = await withCheckedContinuation { c in
        b.start(c)
        DispatchQueue.global().async { b.finish(("", false)); b.finish(("zu spät", true)) }
      }
      try expectEqual(second.0, "", "Zeitbudget zuerst: ohne Treffer, ohne Färbung")
      try expect(!second.1)
    },
  ] }
}
