// „Lumi unterwegs“: Schläft der Mac, beantwortet lumi-relay Telegram selbst (OpenRouter, Schlüssel nur auf dem Server).
// Lumi schiebt dafür eine Kopie (Snapshot) von offenen Aufgaben, Terminen der nächsten 7 Tage, Arbeitszeiten, Ton und den
// letzten Chat-Zeilen – nie Mail, Nachrichten, Notizen, Dateien oder Geheimnisse. Was unterwegs passiert, steht im Journal
// des Relays; beim Aufwachen trägt Lumi es per CODE ein (normale Werkzeuge, Konflikt-Prüfung, Protokoll), einmal je op_id.
import Foundation
import CryptoKit

enum RelayAssistantRules {
  static let snapshotEvery: TimeInterval = 600
  static let journalEvery: TimeInterval = 300
  /// So lange ohne Kontakt gilt Lumi beim Relay als weg (wie HEARTBEAT_STALE im Server).
  static let gap: TimeInterval = 180
  static let maxTasks = 200
  static let noteChars = 200
  static let chatTurns = 10
  static let eventDays = 7
  static let appliedKey = "relay.journal.applied"
  static let appliedKeep = 500
  static let chatMark = "Unterwegs (Telegram): "
  /// Nur Zeilen aus Gesprächen mit diesen Werkzeugen gehen in die Kopie: eine Antwort nach Mail, Notizen, Dateien,
  /// Gedächtnis oder Web könnte deren Inhalt wiedergeben.
  static let chatSafeTools: Set<String> = ["get_overview", "list_tasks", "add_task", "remind_me", "update_task", "complete_task",
                                           "reopen_task", "list_events", "add_event", "find_free_time", "list_calendars"]

  struct Snapshot: Encodable {
    struct Task: Encodable { var id, title: String; var due: String?; var duration: Int?; var status: String; var tags: [String]; var notes: String? }
    struct Event: Encodable { var id, title, start: String; var end: String?; var allDay: Bool; var location: String? }
    struct Turn: Encodable, Equatable { var role, text: String }
    var enabled = true
    var generatedAt: String
    var access: String
    var pinEnabled: Bool
    /// Gesalzener PIN-Hash ("v1$salt$hash", nie die PIN), nur bei eingeschalteter PIN: damit prüft das Relay die PIN für Hermes.
    var pinHash: String?
    /// Hermes ist am Mac eingerichtet (Adresse gesetzt). Adresse und Schlüssel gehen nie zum Server.
    var hermes: Bool
    var model: String
    var personality: String
    var persona: String
    var workHours: String
    var freeDays: [String]
    var tasks: [Task]
    var events: [Event]
    var chat: [Turn]
    /// Nur mit „Auch fragen, wenn der Mac aus ist“: Hash des Schlüssels (nie der Schlüssel), Adresse des Mac-MCP, Schreibrecht.
    var hermesMCP: HermesMCP?
    enum CodingKeys: String, CodingKey {
      case enabled, access, model, personality, persona, tasks, events, chat, hermes
      case hermesMCP = "hermes_mcp"
      case generatedAt = "generated_at", pinEnabled = "pin_enabled", pinHash = "pin_hash", workHours = "work_hours", freeDays = "free_days"
    }
  }

  struct HermesMCP: Encodable, Equatable {
    var keySha256: String, macURL: String, write: Bool
    enum CodingKeys: String, CodingKey { case keySha256 = "key_sha256", macURL = "mac_url", write }
  }

  /// `<Relay>/mcp`; nil bei leerer Adresse.
  static func relayMCPURL(_ base: String) -> String? {
    var b = base.trimmedText
    while b.hasSuffix("/") { b.removeLast() }
    return b.isEmpty ? nil : b + "/mcp"
  }

  static func hermesMCP(token: String, ip: String, port: Int, write: Bool) -> HermesMCP {
    HermesMCP(keySha256: SHA256.hash(data: Data(token.utf8)).map { String(format: "%02x", $0) }.joined(),
              macURL: "http://\(ip):\(port)/mcp", write: write)
  }

  static func snapshot(tasks: [TabyTask], events: [CalendarEvent], history: [ChatMessage], _ s: TabySettings, now: Date,
                       pinHash: String? = nil, hermesMCP: HermesMCP? = nil) -> Snapshot {
    let open = tasks.filter { !$0.done }.sorted { ($0.due ?? "~", $0.createdAt) < ($1.due ?? "~", $1.createdAt) }.prefix(maxTasks)
    let today = LocalTime.formatDate(now)
    let free = (0...eventDays).map { StoreDates.shiftDateOnly(today, $0) }.filter { FreeDayRules.isFreeDay(settings: s, date: $0) }
    return Snapshot(
      generatedAt: LocalTime.format(now), access: s.connections.telegramAccess.rawValue, pinEnabled: s.connections.telegramPinEnabled,
      pinHash: s.connections.telegramPinEnabled ? pinHash : nil, hermes: !s.connections.hermesApiURL.trimmedText.isEmpty,
      model: s.connections.relayAssistantModel.trimmedText, personality: s.personality.rawValue,
      persona: "Du bist Lumi. " + SystemPrompt.personalityText(s.personality),
      workHours: WorkWeek.summary(s), freeDays: free,
      tasks: open.map { t in
        Snapshot.Task(id: t.id, title: t.title, due: t.due, duration: t.minutes, status: t.status.rawValue, tags: t.tags,
                      notes: t.notes.map { String($0.prefix(noteChars)) })
      },
      events: events.filter { $0.declined != true }.sorted { $0.start < $1.start }.map { e in
        Snapshot.Event(id: e.id, title: e.title, start: e.start, end: e.end, allDay: e.allDay, location: e.location)
      },
      chat: chat(history), hermesMCP: hermesMCP)
  }

  /// Die letzten Zeilen zwischen Nutzer und Lumi (Text), ohne Werkzeug-Inhalte und ohne Antworten nach heiklen Werkzeugen.
  static func chat(_ messages: [ChatMessage]) -> [Snapshot.Turn] {
    var turns: [[ChatMessage]] = []
    for m in FileSearch.cloudHistory(messages) {
      if m.role == .user || turns.isEmpty { turns.append([m]) } else { turns[turns.count - 1].append(m) }
    }
    var out: [Snapshot.Turn] = []
    for turn in turns {
      let tools = turn.flatMap { m in (m.toolCalls ?? []).map(\.function.name) + (m.role == .tool ? [m.name ?? ""] : []) }
      let safe = tools.allSatisfy(chatSafeTools.contains)
      for m in turn where (m.role == .user || (m.role == .assistant && safe)) {
        guard let text = m.content?.trimmedText, !text.isEmpty else { continue }
        out.append(Snapshot.Turn(role: m.role == .user ? "user" : "assistant", text: String(text.prefix(1000))))
      }
    }
    return Array(out.suffix(chatTurns))
  }
}

/// Schon eingetragene Journal-Einträge (op_id → angelegte Aufgabe/Termin), damit nichts doppelt läuft, auch nach Neustart.
struct RelayAppliedOp: Codable, Equatable { var id: String; var ref: String }

extension CoreServices {
  /// Im 30-s-Takt aus `relaySync` (nur Relay gesund): Snapshot schieben und das Journal holen.
  func relayAssistantSync(_ windowEvents: [CalendarEvent], _ s: TabySettings, hadGap: Bool) async {
    let now = clock.now()
    if s.connections.relayAssistant {
      let tasks = (try? store.tasks.list()) ?? []
      // shortcut: Änderungen erkennt der Takt an Aufgaben und den Terminen bis übermorgen; Tag 4–7 kommt mit dem 10-Minuten-Takt.
      let enc = JSONEncoder()
      enc.outputFormatting = .sortedKeys  // sonst wechselt die Reihenfolge der Schlüssel und jede Prüfung wäre „geändert“
      var h = Hasher()
      h.combine(String(decoding: (try? enc.encode(tasks)) ?? Data(), as: UTF8.self))
      for e in windowEvents { h.combine(e.id); h.combine(e.title); h.combine(e.start); h.combine(e.end) }
      h.combine(s.connections.telegramAccess.rawValue); h.combine(s.connections.relayAssistantModel)
      h.combine(s.connections.hermesApiURL.trimmedText.isEmpty); h.combine(s.connections.telegramPinEnabled); h.combine(telegramPinHashForRelay); h.combine(s.personality.rawValue)
      let mcp = relayHermesMCP(s)
      h.combine(mcp?.keySha256); h.combine(mcp?.macURL); h.combine(mcp?.write)
      let key = String(h.finalize())
      let stale = relay.lastSnapshot.map { now.timeIntervalSince($0) >= RelayAssistantRules.snapshotEvery } ?? true
      if key != relay.lastSnapshotKey || stale { await relayPushSnapshot(tasks: tasks, s, key: key) }
      if hadGap || (relay.lastJournal.map { now.timeIntervalSince($0) >= RelayAssistantRules.journalEvery } ?? true) {
        await relayJournalPull()
      }
    } else if let k = relay.lastSnapshotKey, k != "off" {
      // Gerade ausgeschaltet: die Kopie auf dem Server löschen lassen und das Journal ein letztes Mal leeren,
      // damit nichts von unterwegs verloren geht. Ohne den Schalter fragt Lumi den Server sonst nie danach.
      if let r = await relaySend(base: s.connections.relayURL, "PUT", "/v1/snapshot", body: Data(#"{"enabled":false}"#.utf8)), r.status == 200 {
        relay.lastSnapshotKey = "off"
        relay.assistantReady = r.json?["assistant"]?.boolValue
        await relayJournalPull()
      }
    }
  }

  /// Der gespeicherte PIN-Hash (nie die PIN) für das Relay; nil ohne PIN.
  var telegramPinHashForRelay: String? {
    let h = ((try? connectionSecret(TelegramPin.account).get()) ?? nil)?.trimmedText
    return (h?.isEmpty ?? true) ? nil : h
  }

  /// Angaben für `/mcp` am Relay: nur mit Schalter, Netz-MCP, Schlüssel und Tailscale-Adresse; sonst nil (Relay sperrt /mcp).
  func relayHermesMCP(_ s: TabySettings) -> RelayAssistantRules.HermesMCP? {
    let c = s.connections
    guard c.hermesViaRelay, c.relayAssistant, c.remoteMCPEnabled, !s.localOnly,
          let token = readRemoteMCPToken(), let ip = tailscaleIP else { return nil }
    return RelayAssistantRules.hermesMCP(token: token, ip: ip, port: c.remoteMCPPort, write: c.remoteMCPWrite)
  }

  func relayPushSnapshot(tasks: [TabyTask], _ s: TabySettings, key: String) async {
    let now = clock.now()
    let today = LocalTime.formatDate(now)
    let events = await calendarAccess.listAllEvents(from: today, to: StoreDates.shiftDateOnly(today, RelayAssistantRules.eventDays + 1)).events
      .filter { e in (LocalTime.parse(e.end ?? e.start).map { $0 >= now } ?? true)
        && (LocalTime.parse(e.start).map { $0 <= now.addingTimeInterval(Double(RelayAssistantRules.eventDays) * 86400) } ?? false) }
    let history = (try? store.messages.list(limit: 80)) ?? []
    let snap = RelayAssistantRules.snapshot(tasks: tasks, events: events, history: history, s, now: now, pinHash: telegramPinHashForRelay,
                                             hermesMCP: relayHermesMCP(s))
    let enc = JSONEncoder()
    enc.outputFormatting = .sortedKeys
    guard let body = try? enc.encode(snap) else { return }
    guard let r = await relaySend(base: s.connections.relayURL, "PUT", "/v1/snapshot", body: body), r.status == 200 else { return }
    relay.lastSnapshot = now
    relay.lastSnapshotKey = key
    relay.assistantReady = r.json?["assistant"]?.boolValue
  }

  /// Holt das Journal, trägt es ein und quittiert. Ein alter Server ohne Journal antwortet 404: dann still nichts.
  @discardableResult
  func relayJournalPull() async -> String? {
    let base = settings.connections.relayURL
    guard let r = await relaySend(base: base, "GET", "/v1/journal"), r.status == 200, let ops = r.json?["ops"]?.arrayValue else { return nil }
    relay.lastJournal = clock.now()
    guard let upTo = ops.compactMap({ $0["seq"]?.intValue }).max() else { return nil }
    let summary = await applyRelayJournal(ops)
    _ = await relaySend(base: base, "POST", "/v1/journal/ack", body: Data(#"{"up_to":\#(upTo)}"#.utf8))
    return summary
  }

  /// Trägt die Journal-Einträge der Reihe nach ein (Code, keine Modell-Entscheidung). Rückgabe: Text der Insel-Meldung.
  func applyRelayJournal(_ ops: [JSONValue]) async -> String? {
    var applied: [RelayAppliedOp] = loadSetting(RelayAssistantRules.appliedKey, [])
    var known = Dictionary(applied.map { ($0.id, $0.ref) }, uniquingKeysWith: { a, _ in a })
    var added = 0, done = 0, events = 0, reminders = 0, chats = 0, skipped = 0
    var conflicts: [String] = []
    for op in ops.sorted(by: { ($0["seq"]?.intValue ?? 0) < ($1["seq"]?.intValue ?? 0) }) {
      guard let id = op["op_id"]?.stringValue, !id.isEmpty, known[id] == nil, let kind = op["op"]?.stringValue else { continue }
      let args = op["args"] ?? .object([:])
      let str = { (k: String) -> String? in args[k]?.stringValue.map(\.trimmedText).flatMap { $0.isEmpty ? nil : $0 } }
      var ref = ""
      switch kind {
      case "add_task":
        var a: [String: JSONValue] = ["title": .string(str("title") ?? "")]
        if let due = str("due") { a["due"] = .string(due) }
        if let m = args["duration"]?.intValue { a["minutes"] = .number(Double(m)) }
        let out = await tool("add_task", a)
        if out["ok"]?.boolValue == true {
          ref = out["task"]?["id"]?.stringValue ?? ""; added += 1
          audit(actor: AuditActor.telegram, tool: "relay_add_task", confirmed: true, ok: true, summary: "Unterwegs: Aufgabe angelegt")
        } else {
          skipped += 1
          audit(actor: AuditActor.telegram, tool: "relay_add_task", confirmed: true, ok: false, summary: "Unterwegs: Aufgabe nicht angelegt (ungültig)")
        }
      case "complete_task":
        var tid = str("id") ?? ""
        // Unterwegs angelegt und gleich abgehakt: „neu-<Anfang der op_id>“ zeigt auf die eben angelegte Aufgabe.
        if tid.hasPrefix("neu-") { tid = known.first { $0.key.hasPrefix(String(tid.dropFirst(4))) }?.value ?? "" }
        if let task = try? store.tasks.get(tid), !task.done, await tool("complete_task", ["id": .string(tid)])["ok"]?.boolValue == true {
          done += 1
          audit(actor: AuditActor.telegram, tool: "relay_complete_task", confirmed: true, ok: true, summary: "Unterwegs: Aufgabe abgehakt")
        } else {
          skipped += 1
          audit(actor: AuditActor.telegram, tool: "relay_complete_task", confirmed: true, ok: false,
                summary: "Unterwegs: Abhaken übersprungen (schon erledigt oder am Mac gelöscht)")
        }
      case "add_event":
        var a: [String: JSONValue] = ["title": .string(str("title") ?? ""), "start": .string(str("start") ?? "")]
        if let end = str("end") { a["end"] = .string(end) }
        var out = await tool("add_event", a)
        var clash: [String] = []
        if out["code"]?.stringValue == "CONFLICT" {
          // Der Nutzer hat ihn ausdrücklich angelegt: trotzdem eintragen, aber den Konflikt (aus dem Code) melden.
          clash = (out["conflicts"]?.arrayValue ?? []).compactMap { $0["with"]?["title"]?.stringValue }
          a["allow_conflict"] = .bool(true)
          out = await tool("add_event", a)
        }
        if out["ok"]?.boolValue == true {
          ref = out["event"]?["id"]?.stringValue ?? ""; events += 1
          if !clash.isEmpty {
            let title = str("title") ?? "Termin"
            conflicts.append(title)
            addChatMessage(.assistant, RelayAssistantRules.chatMark + "„\(title)“ (\(str("start") ?? "")) überschneidet sich mit "
                           + clash.map { "„\($0)“" }.joined(separator: ", ") + ". Ich habe ihn trotzdem eingetragen, bitte prüfen.",
                           at: clock.now())
          }
          audit(actor: AuditActor.telegram, tool: "relay_add_event", confirmed: true, ok: true,
                summary: clash.isEmpty ? "Unterwegs: Termin eingetragen" : "Unterwegs: Termin trotz Konflikt eingetragen")
        } else {
          skipped += 1
          audit(actor: AuditActor.telegram, tool: "relay_add_event", confirmed: true, ok: false, summary: "Unterwegs: Termin nicht eingetragen")
        }
      case "remind_me":
        // Sendet das Relay selbst; Lumi merkt es nur.
        reminders += 1
        audit(actor: AuditActor.telegram, tool: "relay_remind_me", confirmed: true, ok: true, summary: "Unterwegs: Telegram-Erinnerung gestellt")
      case "hermes":
        // Von Hermes auf dem Server beantwortet: fremder Inhalt, nur als Chat-Zeilen, nichts wird ausgeführt.
        let at = op["at"]?.intValue.map { Date(timeIntervalSince1970: Double($0)) } ?? clock.now()
        if let task = str("task"), let answer = str("answer") {
          addChatMessage(.user, RelayAssistantRules.chatMark + "Hermes: " + task, at: at)
          addChatMessage(.assistant, RelayAssistantRules.chatMark + "Hermes: " + answer, at: at.addingTimeInterval(1)); chats += 1
        }
      case "chat":
        let role: ChatRole = str("role") == "assistant" ? .assistant : .user
        let at = op["at"]?.intValue.map { Date(timeIntervalSince1970: Double($0)) } ?? clock.now()
        if let text = str("text") { addChatMessage(role, RelayAssistantRules.chatMark + text, at: at); chats += 1 }
      default:
        skipped += 1
      }
      known[id] = ref
      applied.append(RelayAppliedOp(id: id, ref: ref))
      // Nach jedem Eintrag merken: bricht Lumi mittendrin ab, läuft beim nächsten Mal nichts doppelt.
      saveSetting(RelayAssistantRules.appliedKey, Array(applied.suffix(RelayAssistantRules.appliedKeep)))
    }
    if added + done + events + reminders + chats + skipped == 0 { return nil }
    changed()
    func n(_ c: Int, _ one: String, _ many: String) -> String? { c == 0 ? nil : "\(c) \(c == 1 ? one : many)" }
    var parts = [n(added, "Aufgabe angelegt", "Aufgaben angelegt"), n(done, "abgehakt", "abgehakt"),
                 n(events, "Termin eingetragen", "Termine eingetragen"), n(reminders, "Erinnerung gestellt", "Erinnerungen gestellt"),
                 n(skipped, "übersprungen", "übersprungen")].compactMap { $0 }
    if parts.isEmpty { parts = [n(chats, "Nachricht über Telegram", "Nachrichten über Telegram")].compactMap { $0 } }
    var body = parts.joined(separator: ", ")
    if !conflicts.isEmpty { body += ". Konflikt: " + conflicts.map { "„\($0)“" }.joined(separator: ", ") }
    audit(actor: AuditActor.telegram, tool: "relay_journal", confirmed: true, ok: true, summary: "Unterwegs: " + body)
    emit(.flash(TabyNotification(title: "Unterwegs", body: body)))
    return "Unterwegs: " + body
  }

  /// Nachricht mit eigener Zeit in den Chat-Verlauf (Reihenfolge: Zeit, dann Einfügen).
  func addChatMessage(_ role: ChatRole, _ text: String, at: Date) {
    guard let data = try? JSONEncoder().encode(ChatMessage(role: role, content: text)) else { return }
    _ = try? store.db.run("INSERT INTO messages (id, json, created_at, thread_id) VALUES (?, ?, ?, 'main')",
                          [.text(StoreIds.make()), .text(String(decoding: data, as: UTF8.self)), .text(LocalTime.format(at))])
  }
}

public extension TabyServices {
  /// Modelle für „Lumi unterwegs“: die öffentliche OpenRouter-Liste (ohne Schlüssel; der Server nutzt seinen eigenen).
  func relayAssistantModels() async -> ToolResult<[String]> {
    guard let core = self as? CoreServices else { return .failure(code: "UNAVAILABLE", error: "Hier nicht verfügbar.") }
    return await LlmModels.list(baseUrl: LlmProviders.openRouter.baseUrl, apiKey: nil, session: core.options.session)
  }
}
