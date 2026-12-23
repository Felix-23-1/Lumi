// Chats (Bauplan O): Tabelle `chat_threads`. Nachrichten tragen `thread_id` (siehe MessagesRepository).
// `main` ist der Hauptchat: immer vorhanden, nie gelöscht, nur geleert. Zeiten kommen aus der injizierten Uhr.
import Foundation

public final class ChatThreadRepository: @unchecked Sendable {
  public static let mainId = "main"
  public static let mainTitle = "Hauptchat"
  /// Höchstens so viele Zeichen im Titel aus den ersten Worten.
  static let codeTitleChars = 40

  let db: Database
  let clock: Clock

  public init(db: Database, clock: Clock) {
    self.db = db; self.clock = clock
    ensureMain()
  }

  func ensureMain() {
    let now = StoreDates.now(clock)
    _ = try? db.run("INSERT OR IGNORE INTO chat_threads (id, title, kind, meeting_key, created_at, updated_at, title_source) VALUES (?, ?, 'main', NULL, ?, ?, 'user')",
                    [.text(Self.mainId), .text(Self.mainTitle), .text(now), .text(now)])
  }

  private static let columns = """
    SELECT t.id, t.title, t.kind, t.meeting_key, t.created_at, t.updated_at, t.saved_path,
           (SELECT COUNT(*) FROM messages m WHERE m.thread_id = t.id) AS n FROM chat_threads t
    """

  private static func thread(_ r: SQLRow) -> ChatThread {
    ChatThread(id: r.text("id"), title: r.text("title"), kind: ChatThreadKind(rawValue: r.text("kind")) ?? .normal,
               meetingKey: r.string("meeting_key"), createdAt: r.text("created_at"), updatedAt: r.text("updated_at"),
               messageCount: Int(r.int("n") ?? 0), savedPath: r.string("saved_path"))
  }

  /// Alle Chats, neueste zuerst (nach letzter Nachricht); `main` ist immer dabei.
  public func list() -> [ChatThread] {
    ensureMain()
    let rows = (try? db.query(Self.columns + " ORDER BY t.updated_at DESC, t.created_at DESC, t.id")) ?? []
    return rows.map(Self.thread).map(withPreview)
  }

  /// Letzter Satz des Chats (nur Lesen; Werkzeug-Ergebnisse außer Hermes-Antworten zählen nicht, `ChatPreview` sucht die erste brauchbare).
  private func withPreview(_ t: ChatThread) -> ChatThread {
    guard t.messageCount > 0 else { return t }
    var t = t
    let rows = (try? db.query("SELECT json FROM messages WHERE thread_id = ? AND (json LIKE '%\"role\":\"user\"%' OR json LIKE '%\"role\":\"assistant\"%' OR json LIKE '%ask_hermes%') ORDER BY created_at DESC, rowid DESC LIMIT 40", [.text(t.id)])) ?? []
    let decoder = JSONDecoder()
    t.preview = ChatPreview.make(newestFirst: rows.compactMap { try? decoder.decode(ChatMessage.self, from: Data($0.text("json").utf8)) })
    return t
  }

  public func get(_ id: String) -> ChatThread? {
    ((try? db.query(Self.columns + " WHERE t.id = ?", [.text(id)])) ?? []).first.map(Self.thread).map(withPreview)
  }

  public func exists(_ id: String) -> Bool {
    !((try? db.query("SELECT 1 FROM chat_threads WHERE id = ?", [.text(id)])) ?? []).isEmpty
  }

  /// Legt einen Chat an, falls es ihn noch nicht gibt. `titleSource` ist `auto`, `model` oder `user`.
  @discardableResult
  public func create(id: String, title: String, kind: ChatThreadKind = .normal, meetingKey: String? = nil,
                     titleSource: String = "auto") -> Bool {
    let now = StoreDates.now(clock)
    let n = (try? db.run("INSERT OR IGNORE INTO chat_threads (id, title, kind, meeting_key, created_at, updated_at, title_source) VALUES (?, ?, ?, ?, ?, ?, ?)",
                         [.text(id), .text(title), .text(kind.rawValue), meetingKey.map { .text($0) } ?? .null,
                          .text(now), .text(now), .text(titleSource)])) ?? 0
    return n > 0
  }

  public func titleSource(_ id: String) -> String? {
    ((try? db.query("SELECT title_source FROM chat_threads WHERE id = ?", [.text(id)])) ?? []).first?.string("title_source")
  }

  /// Nutzer-Titel gewinnen immer; Modell-Titel ersetzen nur Code-Titel (`auto`), nie einen Nutzer-Titel.
  @discardableResult
  public func setTitle(_ id: String, _ title: String, source: String) -> Bool {
    let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !clean.isEmpty else { return false }
    let sql = source == "user"
      ? "UPDATE chat_threads SET title = ?, title_source = ? WHERE id = ?"
      : "UPDATE chat_threads SET title = ?, title_source = ? WHERE id = ? AND title_source = 'auto'"
    return ((try? db.run(sql, [.text(clean), .text(source), .text(id)])) ?? 0) > 0
  }

  /// Art des Chats ändern (Hermes-Chat an/aus); `main` und Meeting-Chats nie.
  @discardableResult
  public func setKind(_ id: String, _ kind: ChatThreadKind) -> Bool {
    ((try? db.run("UPDATE chat_threads SET kind = ? WHERE id = ? AND kind IN ('normal', 'hermes')", [.text(kind.rawValue), .text(id)])) ?? 0) > 0
  }

  public func meetingThread(key: String) -> String? {
    ((try? db.query("SELECT id FROM chat_threads WHERE kind = 'meeting' AND meeting_key = ? ORDER BY created_at LIMIT 1", [.text(key)])) ?? [])
      .first?.string("id")
  }

  /// Merkt, wohin der Chat zuletzt gesichert wurde (relativ zum Vault).
  func setSavedPath(_ id: String, _ path: String?) {
    _ = try? db.run("UPDATE chat_threads SET saved_path = ? WHERE id = ?", [SQLValue.of(path), .text(id)])
  }

  /// Alle Nachrichten des Chats mit Zeit (lokaler ISO-String), älteste zuerst (zum Sichern).
  func timedMessages(_ id: String) -> [(at: String, message: ChatMessage)] {
    let rows = (try? db.query("SELECT json, created_at FROM messages WHERE thread_id = ? ORDER BY created_at, rowid", [.text(id)])) ?? []
    return rows.compactMap { r in
      (try? JSONDecoder().decode(ChatMessage.self, from: Data(r.text("json").utf8))).map { (r.text("created_at"), $0) }
    }
  }

  func touch(_ id: String) {
    _ = try? db.run("UPDATE chat_threads SET updated_at = ? WHERE id = ?", [.text(StoreDates.now(clock)), .text(id)])
  }

  /// Titel aus den ersten Worten (Code): höchstens `codeTitleChars` Zeichen, an einer Wortgrenze gekürzt.
  public static func codeTitle(from text: String) -> String {
    let flat = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    guard !flat.isEmpty else { return "Neuer Chat" }
    guard flat.count > codeTitleChars else { return flat }
    let cut = String(flat.prefix(codeTitleChars))
    let words = cut.split(separator: " ")
    let head = words.count > 1 ? words.dropLast().joined(separator: " ") : cut
    return head + "…"
  }

  /// Aufbewahrung je Chat: Chats (außer `main`), deren letzte Nachricht vor `cutoff` liegt, samt Nachrichten und Dokumenten löschen.
  @discardableResult
  public func deleteOlderThan(_ cutoff: String) -> [String] {
    let ids = ((try? db.query("SELECT id FROM chat_threads WHERE id <> 'main' AND updated_at < ?", [.text(cutoff)])) ?? []).map { $0.text("id") }
    for id in ids { deleteRows(id) }
    return ids
  }

  /// „Aus“: alle Chats außer `main` löschen.
  @discardableResult
  public func deleteAllExceptMain() -> [String] {
    let ids = ((try? db.query("SELECT id FROM chat_threads WHERE id <> 'main'")) ?? []).map { $0.text("id") }
    for id in ids { deleteRows(id) }
    return ids
  }

  /// Zeit der ersten Nachricht (sonst Anlage des Chats): ab dann können Sicherungen den Chat enthalten.
  func firstSeen(_ id: String) -> String? {
    let first = ((try? db.query("SELECT MIN(created_at) AS t FROM messages WHERE thread_id = ?", [.text(id)])) ?? []).first?.string("t")
    return first ?? get(id)?.createdAt
  }

  /// „Für immer“: Nachrichten, Dokumente und (außer bei `main`) die Zeile des Chats in EINER Transaktion löschen.
  /// Gibt die Ids der gelöschten Nachrichten zurück; nil, wenn die Transaktion scheiterte (dann ist nichts gelöscht).
  func purge(_ id: String) -> [String]? {
    let ids = ((try? db.query("SELECT id FROM messages WHERE thread_id = ?", [.text(id)])) ?? []).map { $0.text("id") }
    do {
      try db.transaction {
        try db.run("DELETE FROM messages WHERE thread_id = ?", [.text(id)])
        try db.run("DELETE FROM chat_documents WHERE thread_id = ?", [.text(id)])
        try db.run("DELETE FROM meeting_chat_state WHERE thread_id = ?", [.text(id)])
        if id != Self.mainId { try db.run("DELETE FROM chat_threads WHERE id = ?", [.text(id)]) }
      }
    } catch { return nil }
    return ids
  }

  func deleteRows(_ id: String) {
    guard id != Self.mainId else { return }
    _ = try? db.transaction {
      try db.run("DELETE FROM messages WHERE thread_id = ?", [.text(id)])
      try db.run("DELETE FROM chat_documents WHERE thread_id = ?", [.text(id)])
      try db.run("DELETE FROM meeting_chat_state WHERE thread_id = ?", [.text(id)])
      try db.run("DELETE FROM chat_threads WHERE id = ?", [.text(id)])
    }
  }
}
