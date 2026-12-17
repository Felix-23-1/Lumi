// Meeting-Vorschläge überleben einen Neustart (Bauplan O, Paket 8): die Sitzung „Meeting zusammenfassen“ legt ihren
// Stand in `meeting_chat_state` ab (eine Zeile je Meeting-Chat) und holt ihn beim Start zurück. Die Zeile geht mit dem
// Chat (Löschen), mit „erledigt“ und mit dem Verwerfen. Die Vorschläge bleiben, was sie waren: Zitate aus der
// Mitschrift (Fremdtext); angelegt wird nach dem Neustart nie ohne neuen Klick.
import Foundation

/// Ein Eintrag, den die Sitzung aus einem Vorschlag angelegt hat (Id der erzeugten Aufgabe, Notiz oder des Termins).
/// So kann „Rückgängig“ genau diesen einen Eintrag zurücknehmen, auch nach einem Neustart.
public struct MeetingChatCreated: Codable, Equatable, Sendable, Identifiable {
  public enum Kind: String, Codable, Sendable { case task, note, event }
  public var id: String
  public var kind: Kind
  public var title: String
  /// Nur Termine: der Kalender, in dem er liegt.
  public var sourceId: String?
  /// Die Zeile „N Aufgaben angelegt“, zu der er gehört (nur in der laufenden Sitzung).
  public var stepId: String?
  public init(id: String, kind: Kind = .task, title: String, sourceId: String? = nil, stepId: String? = nil) {
    self.id = id; self.kind = kind; self.title = title; self.sourceId = sourceId; self.stepId = stepId
  }
}

public struct MeetingChatSnapshot: Codable, Equatable, Sendable {
  public struct SavedRow: Codable, Equatable, Sendable {
    public var candidate: ActionCandidate
    public var selected: Bool
    public var changed: Bool
    public var warning: String?
    public init(candidate: ActionCandidate, selected: Bool, changed: Bool, warning: String?) {
      self.candidate = candidate; self.selected = selected; self.changed = changed; self.warning = warning
    }
  }
  public var threadId: String
  public var meetingId: String
  public var title: String
  /// "asking" (Liste offen) oder "summary" (Zusammenfassung steht im Chat).
  public var phase: String
  public var parked: Bool
  public var listDone: Bool
  public var noteWritten: Bool
  public var rows: [SavedRow]
  public var others: [ActionCandidate]
  public var summary: String?
  public var lineCount: Int
  public var minutes: Int
  public var fromCode: Bool
  public var hasModel: Bool
  public var templateSections: [String]
  /// Angelegte, noch nicht zurückgenommene Einträge (optional: Stände von vorher haben das Feld nicht).
  public var created: [MeetingChatCreated]?
  public init(threadId: String, meetingId: String, title: String, phase: String, parked: Bool, listDone: Bool, noteWritten: Bool,
              rows: [SavedRow], others: [ActionCandidate], summary: String?, lineCount: Int, minutes: Int,
              fromCode: Bool, hasModel: Bool, templateSections: [String], created: [MeetingChatCreated]? = nil) {
    self.threadId = threadId; self.meetingId = meetingId; self.title = title; self.phase = phase; self.parked = parked
    self.listDone = listDone; self.noteWritten = noteWritten; self.rows = rows; self.others = others; self.summary = summary
    self.lineCount = lineCount; self.minutes = minutes; self.fromCode = fromCode; self.hasModel = hasModel
    self.templateSections = templateSections; self.created = created
  }
}

extension CoreServices {
  /// Nimmt genau diesen angelegten Eintrag zurück, die anderen bleiben. Zuerst über seinen Eintrag auf dem
  /// Rückgängig-Stapel (er verschwindet dort, die Aktivität gilt als zurückgenommen); ist er dort nicht mehr,
  /// wird gelöscht – aber nur, was Lumi aus einem Meeting angelegt hat, mit Protokoll.
  public func meetingChatUndoCreated(_ entry: MeetingChatCreated) async -> ToolResult<Empty> {
    do { try requireNotStopped() } catch { return .failure(code: "LOCKED", error: ToolRegistry.lockedMessage) }
    let onStack = timersUndo.undo.first { e in
      switch (e.snapshot, entry.kind) {
      case (.createdTask(let id), .task), (.createdNote(let id), .note): return id == entry.id
      case (.createdEvent(let id, _), .event): return id == entry.id
      default: return false
      }
    }
    if let onStack, liveUndoEntry(onStack.id) != nil {
      let r = await revert(onStack)
      return r.isOk ? .ok(Empty()) : .failure(code: "UNDO", error: r.errorMessage ?? "Das lässt sich nicht mehr zurücknehmen.")
    }
    switch entry.kind {
    case .task:
      guard let task = (try? store.tasks.get(entry.id)) ?? nil else { return .failure(code: "NOT_FOUND", error: "Die Aufgabe gibt es nicht mehr.") }
      guard task.tags.contains("meeting"), task.notes?.contains("Aus: ") == true else {
        return .failure(code: "NOT_OURS", error: "Diese Aufgabe hat Lumi nicht aus dem Meeting angelegt.")
      }
      let r = await runUndoable("delete_task", .object(["id": .string(entry.id)]), ctx: toolContext(actor: .user), confirmed: true)
      guard r["ok"]?.boolValue == true else { return .failure(code: "ERROR", error: r["error"]?.stringValue ?? "Die Aufgabe ließ sich nicht löschen.") }
      changed()
      return .ok(Empty())
    default:
      return .failure(code: "EXPIRED", error: "Das lässt sich nicht mehr zurücknehmen.")
    }
  }

  /// Hält den Stand fest (jede Änderung der Sitzung). Ohne bekannten Chat passiert nichts.
  public func meetingChatSave(_ s: MeetingChatSnapshot) {
    guard !s.threadId.isEmpty, store.chatThreads.exists(s.threadId),
          let data = try? JSONEncoder().encode(s), let json = String(data: data, encoding: .utf8) else { return }
    _ = try? store.db.transaction {
      try store.db.run("DELETE FROM meeting_chat_state WHERE meeting_key = ? AND thread_id <> ?", [.text(s.meetingId), .text(s.threadId)])
      try store.db.run("INSERT OR REPLACE INTO meeting_chat_state (thread_id, meeting_key, phase, proposals, updated_at) VALUES (?, ?, ?, ?, ?)",
                       [.text(s.threadId), .text(s.meetingId), .text(s.phase), .text(json), .text(LocalTime.format(clock.now()))])
    }
  }

  /// Meeting erledigt oder Vorschläge verworfen: Zeile und Erinnerung weg.
  public func meetingChatClear(_ id: String) {
    _ = try? store.db.run("DELETE FROM meeting_chat_state WHERE meeting_key = ?", [.text(id)])
    p4.meetingFollowUps[id] = nil
  }

  /// Beim Start: der zuletzt gespeicherte Stand. Die Erinnerung läuft wieder an, und fehlt die Karte, kommt sie zurück
  /// („Notizen offen“), solange der Termin im heutigen Kalender steht. Kaputte Zeilen werden entfernt.
  public func meetingChatRestore() async -> MeetingChatSnapshot? {
    guard (try? requireNotStopped()) != nil else { return nil }
    let rows = (try? store.db.query("""
      SELECT s.meeting_key AS k, s.proposals AS p FROM meeting_chat_state s JOIN chat_threads t ON t.id = s.thread_id
      ORDER BY s.updated_at DESC, s.rowid DESC
      """)) ?? []
    guard let row = rows.first else { return nil }
    guard let snap = try? JSONDecoder().decode(MeetingChatSnapshot.self, from: Data(row.text("p").utf8)) else {
      meetingChatClear(row.text("k"))
      return nil
    }
    if p4.meetingFollowUps[snap.meetingId] == nil { p4.meetingFollowUps[snap.meetingId] = MeetingNotesReminder(since: clock.now(), title: snap.title) }
    if p4.meeting == nil, let event = await todaysEvents().first(where: { MeetingCompanion.key($0) == snap.meetingId }) {
      p4.meeting = MeetingCompanion.brief(event: event, phase: .ended, notes: (try? store.notes.list()) ?? [],
                                          tasks: (try? store.tasks.list()) ?? [], prepNoteId: prepNoteId(for: snap.meetingId))
      emit(.stateChanged)
    }
    return snap
  }
}
