// Seite „Was hat Lumi getan?“: Protokollzeilen von Lumi (nicht vom Nutzer) als `ActivityEntry`, dazu gezieltes Rückgängig.
// Reiner Code, läuft ohne Modell. Nie Inhalte aus Mails oder Nachrichten: die Zeile ist die Kurzbeschreibung aus `AuditSummary`.
import Foundation

enum ActivityMap {
  /// Werkzeuge, die Lumi selbst auslöst und die in die Liste gehören (schreibend; Lesen und Technik bleiben draußen).
  static let shown: Set<String> = Set(AuditSummary.table.keys).union([
    "relay_add_task", "relay_complete_task", "relay_add_event", "relay_remind_me", "relay_journal",
  ])
  /// Gesendet: geht nicht zurück.
  static let sent: Set<String> = ["send_mail", "send_message"]
  /// Werkzeuge mit Vorher-Zustand (`undoSnapshot`, Vault); fällt ihr Fenster zu, steht die Zeile auf „abgelaufen“.
  static let undoable: Set<String> = [
    "update_task", "update_note", "delete_event", "move_event", "cancel_job", "forget_fact", "delete_task",
    "complete_task", "delete_note", "postpone_tasks", "memory_save", "memory_forget", "save_skill", "update_skill",
  ]

  /// nil: nicht von Lumi (Nutzer, Webhook, Technik).
  static func source(actor: String) -> ActivitySource? {
    switch actor {
    case AuditActor.model: .chat
    case AuditActor.telegram: .telegram
    case AuditActor.mcp: .agent
    case AuditActor.job, AuditActor.skill, AuditActor.mod: .other
    default: nil
    }
  }
}

extension CoreServices {
  /// Neueste zuerst. Agentenläufe mit geänderten Dateien stehen mit „nicht möglich“ und der Dateiliste dabei.
  public func listActivity(limit: Int) async -> [ActivityEntry] {
    let cap = max(1, min(limit, AuditRepository.maxRows))
    let rows = (try? store.audit.list(limit: AuditRepository.maxRows)) ?? []
    var out: [ActivityEntry] = []
    for row in rows where row.ok && ActivityMap.shown.contains(row.tool) {
      guard let source = ActivityMap.source(actor: row.actor) else { continue }
      out.append(ActivityEntry(id: row.id, at: row.at, source: source, text: row.summary, undo: undoState(row)))
    }
    for run in agentBook.runs where run.status != .running && !run.changedFiles.isEmpty {
      let n = run.changedFiles.count
      out.append(ActivityEntry(id: "agent:" + run.id, at: run.startedAt, source: .agent,
                               text: "Code-Agent: \(n) \(n == 1 ? "Datei" : "Dateien") geändert",
                               undo: .notPossible, files: run.changedFiles))
    }
    return Array(out.sorted { $0.at > $1.at }.prefix(cap))
  }

  private func undoState(_ row: AuditEntry) -> ActivityUndo {
    if ActivityMap.sent.contains(row.tool) { return .sent }
    if timersUndo.activityReverted.contains(row.id) { return .reverted }
    if let link = timersUndo.activityLinks[row.id] {
      return liveUndoEntry(link) != nil ? .available : .expired
    }
    return ActivityMap.undoable.contains(row.tool) ? .expired : .notPossible
  }

  /// Nimmt genau diese Aktivität zurück; die anderen Einträge bleiben unberührt. Bei Fehler bleibt der Eintrag.
  public func undoActivity(_ id: String) async -> ToolResult<String> {
    if timersUndo.activityReverted.contains(id) {
      return .failure(code: "ALREADY", error: "Das ist schon zurückgenommen.")
    }
    guard let link = timersUndo.activityLinks[id], let entry = liveUndoEntry(link) else {
      return .failure(code: "EXPIRED", error: "Das lässt sich nicht mehr zurücknehmen.")
    }
    return await revert(entry)
  }
}
