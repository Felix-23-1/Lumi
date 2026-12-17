// Zeitmessung (nicht Teil von verify.sh): `swift run -c release PerfBench [ordner]` oder `TabyChecks --perf`.
// Misst Lumi-eigene Kosten an den Grenzen (SQLite echt, Modell als Stub, Schlüssel nur im Speicher). Harte Prüfungen liegen
// in den Check-Suiten (deterministische Größen und Zähler), hier stehen nur die Zeiten zum Vergleich vorher/nachher.
import Darwin
import Foundation

/// Modell-Attrappe ohne Aufzeichnung: merkt nur die Ankunftszeit (vor dem Lesen des Körpers) und antwortet aus einer Schlange.
final class MarkProto: URLProtocol, @unchecked Sendable {
  nonisolated(unsafe) static var marks: [ContinuousClock.Instant] = []
  nonisolated(unsafe) static var replies: [(String, Bool)] = []  // (Körper, SSE)
  nonisolated(unsafe) static var fallback: (String, Bool) = (#"{"id":"x","choices":[{"index":0,"message":{"role":"assistant","content":"Ok."}}]}"#, false)
  static let lock = NSLock()
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func startLoading() {
    Self.lock.lock()
    Self.marks.append(ContinuousClock().now)
    let reply = Self.replies.isEmpty ? Self.fallback : Self.replies.removeFirst()
    Self.lock.unlock()
    let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1",
                               headerFields: ["Content-Type": reply.1 ? "text/event-stream" : "application/json"])!
    client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: Data(reply.0.utf8))
    client?.urlProtocolDidFinishLoading(self)
  }
  override func stopLoading() {}
  static func text(_ t: String) -> (String, Bool) {
    (JSONValue.object(["id": "x", "choices": .array([.object(["index": 0, "message": .object(["role": "assistant", "content": .string(t)])])])]).jsonString(), false)
  }
  static func tool(_ name: String, id: String) -> (String, Bool) {
    (JSONValue.object(["id": "x", "choices": .array([.object(["index": 0, "message": .object([
      "role": "assistant", "content": .null,
      "tool_calls": .array([.object(["id": .string(id), "type": "function", "function": .object(["name": .string(name), "arguments": "{}"])])]),
    ])])])]).jsonString(), false)
  }
  static func sse(words: Int) -> (String, Bool) {
    var s = ""
    for i in 0..<words { s += "data: " + JSONValue.object(["choices": .array([.object(["delta": .object(["content": .string("wort\(i) ")])])])]).jsonString() + "\n\n" }
    s += "data: [DONE]\n\n"
    return (s, true)
  }
}

extension Sequence {
  func asyncMap<T>(_ f: (Element) async -> T) async -> [T] { var out: [T] = []; for e in self { out.append(await f(e)) }; return out }
}

public enum PerfBench {
  static func ms(_ d: Duration) -> Double { Double(d.components.seconds) * 1000 + Double(d.components.attoseconds) / 1e15 }
  static func time(_ body: () throws -> Void) rethrows -> Double {
    let c = ContinuousClock(); let t = c.now; try body(); return ms(c.now - t)
  }
  static func timeA(_ body: () async throws -> Void) async rethrows -> Double {
    let c = ContinuousClock(); let t = c.now; try await body(); return ms(c.now - t)
  }
  static func median(_ xs: [Double]) -> Double { guard !xs.isEmpty else { return -1 }; let s = xs.sorted(); return s[s.count / 2] }
  static func p(_ label: String, _ v: Double, _ unit: String = "ms") { print(String(format: "%-62@ %11.3f %@", label as NSString, v, unit)) }
  static func env(_ k: String, _ d: Int) -> Int { Int(ProcessInfo.processInfo.environment[k] ?? "") ?? d }
  static func rssMB() -> Double {
    var info = mach_task_basic_info()
    var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size) / 4
    let kr = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count) } }
    return kr == KERN_SUCCESS ? Double(info.resident_size) / 1_048_576 : -1
  }

  static func seed(_ store: Store, tasks: Int, notes: Int, messages: Int) throws {
    try store.db.transaction {
      for i in 0..<tasks {
        // Ein Drittel mit Datum, jede siebte mit Uhrzeit heute (erzeugt Erinnerungen im Planer).
        let due: String? = i % 7 == 0 ? "2026-12-16T\(String(format: "%02d", 10 + i % 12)):00"
          : (i % 3 == 0 ? "2026-12-\(String(format: "%02d", 1 + i % 28))" : nil)
        _ = try store.tasks.add(title: "Aufgabe \(i) mit etwas Text", notes: i % 2 == 0 ? String(repeating: "Notiz ", count: 20) : nil, due: due, tags: ["a", "b"])
      }
      for i in 0..<notes { _ = try store.notes.add(title: "Notiz \(i)", content: String(repeating: "Inhalt der Notiz. ", count: 40)) }
      for i in 0..<20 { _ = try store.habits.add(name: "Gewohnheit \(i)") }
      for i in 0..<messages {
        let m: ChatMessage
        switch i % 4 {
        case 0: m = ChatMessage(role: .user, content: "Frage \(i): " + String(repeating: "wort ", count: 30))
        case 1: m = ChatMessage(role: .assistant, content: nil, toolCalls: [ToolCall(id: "c\(i)", name: "list_tasks", arguments: "{}")])
        case 2: m = ChatMessage(role: .tool, content: ForeignContent.wrap("{\"ok\":true,\"tasks\":[" + String(repeating: "{\"id\":\"x\",\"title\":\"t\"},", count: 120) + "{}]}"), name: "list_tasks", toolCallId: "c\(i - 1)")
        default: m = ChatMessage(role: .assistant, content: String(repeating: "Antwort ", count: 60))
        }
        _ = try store.messages.add(m, thread: ChatThreadRepository.mainId)
      }
    }
  }

  @MainActor
  public static func run(dir: String) async throws {
    let fm = FileManager.default
    try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let clock = ControllableClock("2026-12-16T09:00")
    let nTasks = env("PERF_TASKS", 500), nNotes = env("PERF_NOTES", 300), nMsgs = env("PERF_MSGS", 4000)
    print("Profil: \(nTasks) Aufgaben, \(nNotes) Notizen, \(nMsgs) Nachrichten, +\(env("PERF_REMINDERS", 0)) Erinnerungen; RSS Start \(String(format: "%.1f", rssMB())) MB")
    print("== 1 Store.open (alle Migrationen, frische Datei) / erneutes Öffnen")
    var fresh: [Double] = [], reopen: [Double] = []
    for i in 0..<7 {
      let path = dir + "/open-\(i).sqlite"
      for suffix in ["", "-wal", "-shm"] { try? fm.removeItem(atPath: path + suffix) }
      fresh.append(try time { _ = try Store.open(path: path, clock: clock) })
      reopen.append(try time { _ = try Store.open(path: path, clock: clock) })
    }
    p("Store.open frisch (Median von 7)", median(fresh)); p("Store.open vorhanden (Median von 7)", median(reopen))

    print("== 2 Repositories auf befüllter Datei")
    let dbPath = dir + "/seeded.sqlite"
    for suffix in ["", "-wal", "-shm"] { try? fm.removeItem(atPath: dbPath + suffix) }
    let store = try Store.open(path: dbPath, clock: clock)
    p("seed (eine Transaktion)", try time { try seed(store, tasks: nTasks, notes: nNotes, messages: nMsgs) })
    let extraRem = env("PERF_REMINDERS", 0)
    if extraRem > 0 {
      _ = try store.db.run("WITH RECURSIVE c(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM c WHERE i<\(extraRem)) INSERT INTO reminders(id,source,source_ref,due_at,fired_at,acknowledged_at) SELECT 'old'||i,'task','old'||i,'2026-01-01T09:00','2026-01-01T09:00','2026-01-01T09:05' FROM c")
    }
    var xs: [Double] = []
    for k in 0..<60 { _ = try store.db.run("INSERT OR REPLACE INTO app_settings (key, value) VALUES (?, ?)", [.text("k\(k)"), .text("\"wert \(k)\"")]) }
    for _ in 0..<200 { xs.append(try time { _ = try store.settings.get() }) }
    p("settings.get() (Median, 60 Schlüssel)", median(xs))
    xs = []; for _ in 0..<20 { xs.append(try time { _ = try store.tasks.list() }) }; p("tasks.list()", median(xs))
    xs = []; for _ in 0..<20 { xs.append(try time { _ = try store.notes.list() }) }; p("notes.list()", median(xs))
    xs = []; for _ in 0..<20 { xs.append(try time { _ = try store.messages.list(limit: 80) }) }; p("messages.list(limit: 80)", median(xs))
    xs = []; for _ in 0..<20 { xs.append(try time { _ = try store.messages.list(limit: 400) }) }; p("messages.list(limit: 400) (contextLoadLimit)", median(xs))
    xs = []; for _ in 0..<20 { xs.append(try time { _ = try store.db.query("SELECT id, json, created_at FROM messages LIMIT 400") }) }
    p("  davon db.query 400 Zeilen (ohne JSON-Dekodierung)", median(xs))
    xs = []; for _ in 0..<10 { xs.append(try time { _ = StateStoreValues.read(store, settings: .defaults, today: "2026-12-16", weekMonday: "2026-12-14", thread: ChatThreadRepository.mainId) }) }
    p("StateStoreValues.read (state() DB-Teil, Hintergrund)", median(xs))
    let msgs = try store.messages.list(limit: 400)
    xs = []; for _ in 0..<20 { xs.append(time { _ = ContextBudget.compact(msgs, budget: ContextBudget.defaultChars) }) }
    p("ContextBudget.compact(400 Nachrichten)", median(xs))
    let tm = ChatMessage(role: .tool, content: String(repeating: "x", count: 8000), name: "list_tasks", toolCallId: "z")
    xs = []; for _ in 0..<50 { xs.append(try time { _ = try store.messages.add(tm, thread: ChatThreadRepository.mainId) }) }
    p("messages.add (8-KB-Werkzeugantwort, WAL-Commit)", median(xs))

    print("== 3 Werkzeug-Schemas")
    let defs = ToolRegistry.definitions
    p("ToolRegistry.definitions Anzahl", Double(defs.count), "")
    p("Werkzeug-JSON Bytes (nur ToolRegistry)", Double(JSONValue.array(defs.map(HttpLlmClient.encodeTool)).jsonString().utf8.count), "B")

    print("== 4 CoreServices (ohne Takt) auf befüllter Datei")
    MarkProto.marks = []; MarkProto.replies = []
    let cfg = URLSessionConfiguration.ephemeral
    cfg.protocolClasses = [MarkProto.self]
    let session = URLSession(configuration: cfg)
    var opts = CoreServices.Options(databasePath: dbPath, socketPath: nil, clock: clock,
                                    keyStore: InMemoryApiKeyStore(), systemNotifier: SinkNotifier(),
                                    session: session, plannerInterval: nil)
    opts.appleIntelligence = false
    var svc: CoreServices!
    p("CoreServices.init (Store.open + Dienste, Hauptthread)", try time { svc = try CoreServices(options: opts) })
    xs = []; for _ in 0..<200 { xs.append(time { _ = svc.settings }) }
    p("svc.settings (DB-Abfrage + JSON je Zugriff)", median(xs))
    xs = []; for _ in 0..<10 { xs.append(await timeA { _ = await svc.overview() }) }
    p("overview() (lokaler Kalender)", median(xs))
    xs = []; for _ in 0..<10 { xs.append(await timeA { _ = await svc.state() }) }
    p("state() komplett (AppModel.refresh-Kern)", median(xs))
    do {  // Aufteilung von state(): welche Teile laufen auf dem Hauptakteur
      let today = LocalTime.formatDate(clock.now())
      p("  state: todaysBirthdays", median(await (0..<10).asyncMap { _ in await timeA { _ = await svc.todaysBirthdays() } }))
      p("  state: currentVaultNoteCount", median((0..<10).map { _ in time { _ = svc.currentVaultNoteCount() } }))
      p("  state: planner.onAppStart", median(await (0..<10).asyncMap { _ in await timeA { _ = await svc.planner.onAppStart() } }))
      p("  state: planner.dayEndOnAppStart", median(await (0..<10).asyncMap { _ in await timeA { _ = await svc.planner.dayEndOnAppStart() } }))
      p("  state: settings (2 Zugriffe)", median((0..<10).map { _ in time { _ = svc.settings; _ = svc.settings } }))
      p("  state: NotionTaskOwnership.categories", median((0..<10).map { _ in time { _ = NotionTaskOwnership.categories(store: svc.store) } }))
      p("  state: StateStoreValues.read", median((0..<10).map { _ in time { _ = StateStoreValues.read(svc.store, settings: svc.settings, today: today, weekMonday: WeeklyReviewBuilder.monday(of: today), thread: ChatThreadRepository.mainId) } }))
      p("  state: inboxItems", median(await (0..<10).asyncMap { _ in await timeA { _ = await svc.inboxItems() } }))
      p("  state: mods.all", median((0..<10).map { _ in time { _ = try? svc.mods.all() } }))
    }
    let st = await svc.state()
    xs = []; for _ in 0..<50 { let a = st; xs.append(time { _ = (a == st) }) }
    p("AppState == AppState (Vergleich in refresh, gleich)", median(xs))
    xs = []; for _ in 0..<10 { xs.append(await timeA { _ = await svc.planner.tick() }) }
    let rc = (try? store.db.query("SELECT COUNT(*) AS n FROM reminders").first?.int("n")) ?? 0
    p("planner.tick() (Median 10)", median(xs)); p("  Zeilen in reminders", Double(rc ?? 0), "")
    xs = []; for _ in 0..<10 { xs.append(await timeA { await svc.packageFourTick() }) }
    p("packageFourTick()", median(xs))
    p("pruneChatHistoryIfDue (erster Lauf des Tages)", time { svc.pruneChatHistoryIfDue() })
    p("runTriggers(.hourly)", time { svc.runTriggers(.hourly) })
    let ov = await svc.overview()
    let sp = SystemPrompt.build(clock: clock, personality: .ruhig, customInstructions: "", overview: ov, settings: .defaults)
    let bare = SystemPrompt.build(clock: clock, personality: .ruhig, customInstructions: "", overview: .empty, settings: .defaults)
    let openTasks = ov.overdueTasks.count + ov.todayTasks.count + ov.upcomingTasks.count
    p("Systemprompt Zeichen gesamt", Double(sp.count), "Z")
    p("  fester Teil (ohne Überblick)", Double(bare.count), "Z")
    p("  Überblick-Anteil", Double(sp.count - bare.count), "Z")
    p("  Aufgaben im Überblick", Double(openTasks), "")
    if openTasks > 0 { p("  Zeichen je Aufgabe im Überblick (grob)", Double(sp.count - bare.count) / Double(openTasks), "Z") }
    xs = []; for _ in 0..<50 { xs.append(time { _ = SystemPrompt.build(clock: clock, personality: .ruhig, customInstructions: "", overview: ov, settings: .defaults) }) }
    p("SystemPrompt.build", median(xs))

    print("== 5 Chat (Modell-Attrappe ohne Aufzeichnung, Netz = 0)")
    let chatSvc = try CoreServices(options: opts)
    _ = await chatSvc.updateSettings(SettingsPatch(llmBaseUrl: "https://stub.invalid/api/v1", llmModel: "m",
                                                   cloudConsentAt: PrivacyChecks.consent(for: "https://stub.invalid/api/v1")), apiKey: "k")
    let c = ContinuousClock()
    // Kalt: erster Turn mit zwei Werkzeugrunden.
    MarkProto.marks = []
    MarkProto.replies = [MarkProto.tool("list_tasks", id: "a1"), MarkProto.tool("get_overview", id: "a2"), MarkProto.text("Fertig.")]
    var t0 = c.now
    _ = try await chatSvc.chatSend("Was steht heute an?")
    var at = MarkProto.marks
    if at.count >= 3 {
      p("kalt: Senden → 1. Anfrage am Netz", ms(at[0] - t0))
      p("kalt: Werkzeugrunde list_tasks (Antwort → nächste Anfrage)", ms(at[1] - at[0]))
      p("kalt: Werkzeugrunde get_overview", ms(at[2] - at[1]))
    }
    // Warm: Werkzeugrunden wiederholt.
    var r1: [Double] = [], r2: [Double] = [], first: [Double] = []
    for _ in 0..<10 {
      MarkProto.marks = []
      MarkProto.replies = [MarkProto.tool("list_tasks", id: "a1"), MarkProto.tool("get_overview", id: "a2"), MarkProto.text("Fertig.")]
      t0 = c.now
      _ = try await chatSvc.chatSend("Was steht heute an?")
      at = MarkProto.marks
      if at.count >= 3 { first.append(ms(at[0] - t0)); r1.append(ms(at[1] - at[0])); r2.append(ms(at[2] - at[1])) }
    }
    p("warm: Senden → 1. Anfrage (Median 10)", median(first))
    p("warm: Werkzeugrunde list_tasks (Median 10)", median(r1))
    p("warm: Werkzeugrunde get_overview (Median 10)", median(r2))
    // Einzelteile eines Turns (gleiche Daten), um die Summe zuzuordnen.
    xs = []; for _ in 0..<20 { xs.append(time { _ = chatSvc.settings }) }; let tSettings = median(xs)
    xs = []; for _ in 0..<10 { xs.append(try time { _ = try store.messages.list(limit: CoreServices.contextLoadLimit) }) }; let tHist = median(xs)
    let stored = try store.messages.list(limit: CoreServices.contextLoadLimit)
    xs = []; for _ in 0..<10 { xs.append(time { _ = FileSearch.cloudHistory(stored) }) }; let tCloud = median(xs)
    xs = []; for _ in 0..<10 { xs.append(await timeA { _ = await chatSvc.overview() }) }; let tOv = median(xs)
    xs = []; for _ in 0..<10 { xs.append(time { _ = chatSvc.modToolDefs(); _ = chatSvc.mailToolDefs(); _ = chatSvc.connectorToolDefs() }) }; let tDefs = median(xs)
    xs = []; for _ in 0..<10 { xs.append(time { _ = chatSvc.conversationNotesForPrompt(); _ = chatSvc.skillIndexForPrompt() }) }; let tNotes = median(xs)
    let compacted = ContextBudget.compact(stored, budget: ContextBudget.defaultChars)
    let sysMsg = ChatMessage(role: .system, content: sp)
    let allTools = defs + chatSvc.modToolDefs() + chatSvc.mailToolDefs() + chatSvc.connectorToolDefs()
    func body() -> String {
      JSONValue.object(["model": "m", "messages": .array(HttpLlmClient.encodeMessages([sysMsg] + compacted, images: [])),
                        "tools": .array(allTools.map(HttpLlmClient.encodeTool))]).jsonString()
    }
    xs = []; for _ in 0..<10 { xs.append(time { _ = body() }) }; let tBody = median(xs)
    let bodyStr = body()
    xs = []; for _ in 0..<10 { xs.append(time { _ = JSONValue.parse(bodyStr) }) }; let tParse = median(xs)
    let ctx = chatSvc.toolContext(actor: .assistant)
    xs = []; for _ in 0..<10 { xs.append(await timeA { _ = await ToolRegistry.execute(name: "list_tasks", argumentsJSON: "{}", ctx: ctx) }) }; let tList = median(xs)
    let listOut = await ToolRegistry.execute(name: "list_tasks", argumentsJSON: "{}", ctx: ctx).jsonString()
    xs = []; for _ in 0..<10 { xs.append(await timeA { _ = await ToolRegistry.execute(name: "get_overview", argumentsJSON: "{}", ctx: ctx) }) }; let tGetOv = median(xs)
    p("Teil: settings-Zugriff (je Zugriff)", tSettings)
    p("Teil: messages.list(400) + Dekodierung", tHist)
    p("Teil: FileSearch.cloudHistory", tCloud)
    p("Teil: overview() (je Modellrunde neu)", tOv)
    p("Teil: Mod/Mail/Connector-Werkzeugdefinitionen", tDefs)
    p("Teil: Gesprächsnotizen + Skill-Index", tNotes)
    p("Teil: Anfrage-Körper kodieren (JSONValue → String)", tBody)
    p("  Körper-Bytes", Double(bodyStr.utf8.count), "B")
    p("  davon Werkzeuge angeboten", Double(allTools.count), "")
    p("Teil: Körper parsen (nur Stub-Kosten, nicht in der App)", tParse)
    p("Teil: Werkzeug list_tasks ausführen", tList)
    p("  list_tasks Ergebnis-Bytes (vor Kappung)", Double(listOut.utf8.count), "B")
    p("Teil: Werkzeug get_overview ausführen", tGetOv)

    // Eingeschwungen: nur Text, viele Turns; RSS davor/danach.
    let turns = env("PERF_TURNS", 30)
    let rss0 = rssMB()
    var ov2: [Double] = []
    for i in 0..<turns {
      MarkProto.marks = []; MarkProto.replies = []
      let ts = c.now
      _ = try await chatSvc.chatSend("Frage \(i) " + String(repeating: "lang ", count: 40))
      if let m = MarkProto.marks.first { ov2.append(ms(m - ts)) }
    }
    p("eingeschwungen: Senden → Anfrage am Netz (Median \(turns))", median(ov2))
    p("  p10", ov2.sorted()[max(0, ov2.count / 10)]); p("  p90", ov2.sorted()[min(ov2.count - 1, ov2.count * 9 / 10)])
    p("RSS vor \(turns) Turns", rss0, "MB"); p("RSS nach \(turns) Turns", rssMB(), "MB")

    // Streaming: Senden → erstes onPartial auf dem Hauptthread.
    var tf: [Double] = [], parts: [Double] = []
    for _ in 0..<5 {
      MarkProto.marks = []; MarkProto.replies = [MarkProto.sse(words: 400)]
      final class Box: @unchecked Sendable { var first: ContinuousClock.Instant?; var n = 0 }
      let box = Box()
      let ts = c.now
      _ = try await chatSvc.chatSendStreaming("Erzähl was", onPartial: { _ in if box.first == nil { box.first = ContinuousClock().now }; box.n += 1 })
      if let f = box.first, let m = MarkProto.marks.first { tf.append(ms(f - m)); parts.append(Double(box.n)) }
    }
    p("Streaming: Anfrage am Netz → erstes onPartial (Median 5)", median(tf))
    p("  onPartial-Aufrufe für 400 Wörter (Stub liefert sofort)", median(parts), "")

    // Vault: 2000 Notizen, Index kalt/warm, Turn mit Auto-Kontext.
    let vaultN = env("PERF_VAULT", 2000)
    if vaultN > 0 {
      let root = dir + "/vault"
      try? fm.removeItem(atPath: root)
      for i in 0..<vaultN {
        let sub = root + "/Ordner\(i % 20)"
        try? fm.createDirectory(atPath: sub, withIntermediateDirectories: true)
        try ("# Notiz \(i)\n\n## Abschnitt\n" + String(repeating: "Projekt Alpha Besprechung Budget Zeitplan \(i). ", count: 60)).write(toFile: sub + "/n\(i).md", atomically: false, encoding: .utf8)
      }
      _ = await chatSvc.updateSettings(SettingsPatch(vaultMemory: true, markdownVaultPath: root), apiKey: nil)
      // Kalt: Index im Hintergrund, währenddessen liest der Hauptakteur Einstellungen (zeigt, ob er auf die Datenbank warten muss).
      final class Flag: @unchecked Sendable { var done = false; var longest = 0.0; var batches = 0 }
      let flag = Flag()
      let index = chatSvc.vaultIndex, folders = chatSvc.vaultIndexFolders, now = clock.now()
      // `updateSettings` stößt im Hintergrund schon einen Abgleich an: erst abwarten, dann den Index verwerfen und sauber kalt messen.
      try await Task.sleep(for: .milliseconds(200))
      while await Blocking.run({ index.sync(root: root, folders: folders, now: now, wait: false).busy }) { try await Task.sleep(for: .milliseconds(100)) }
      index.clear()
      let t0v = c.now
      let bg = Task { @MainActor in
        let rep = await Blocking.run { index.sync(root: root, folders: folders, now: now) }
        flag.longest = rep.longestTransactionMs; flag.batches = rep.transactions; flag.done = true
      }
      var probe: [Double] = []
      while !flag.done { probe.append(time { _ = chatSvc.settings }); try await Task.sleep(for: .milliseconds(5)) }
      await bg.value
      p("Vault: syncVaultIndex kalt (\(vaultN) Notizen)", ms(c.now - t0v))
      do {  // Aufteilung der Arbeit je Notiz ohne Datenbank (Zerlegen und Falten)
        let sample = (0..<200).map { i in "# Notiz \(i)\n\n## Abschnitt\n" + String(repeating: "Projekt Alpha Besprechung Budget Zeitplan \(i). ", count: 60) }
        p("  Zerlegen + Falten je Notiz (ohne Datenbank, Median 200)", median(sample.enumerated().map { (i, t) in time { _ = VaultIndex.split("n\(i).md", t) } }) )
      }
      p("  längste Transaktion des Index", flag.longest); p("  Transaktionen", Double(flag.batches), "")
      p("  settings-Zugriff während des Index: Median", median(probe)); p("  settings-Zugriff während des Index: Maximum", probe.max() ?? -1)
      p("Vault: syncVaultIndex unverändert", await timeA { await chatSvc.syncVaultIndex(force: true) })
      xs = []; for _ in 0..<10 { xs.append(await timeA { _ = await chatSvc.vaultAutoContext(for: "Budget Zeitplan Alpha", taint: TurnTaint()) }) }
      p("Vault: vaultAutoContext je Turn", median(xs))
      var vt: [Double] = []
      for i in 0..<10 {
        MarkProto.marks = []; MarkProto.replies = []
        let ts = c.now
        _ = try await chatSvc.chatSend("Was weiß ich über Budget \(i)?")
        if let m = MarkProto.marks.first { vt.append(ms(m - ts)) }
      }
      p("Vault aktiv: Senden → Anfrage am Netz (Median 10)", median(vt))
    }
    print("RSS Ende \(String(format: "%.1f", rssMB())) MB; seeded db: \(dbPath)")
  }
}
