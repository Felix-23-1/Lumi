// Dokumente aus dem Chat (Bauplan O, Paket 7): Tabelle `chat_documents`. Das Modell legt sie nur an (`create_document`);
// auf die Platte kommen sie erst per Klick. Sie gehören einem Chat und verschwinden mit ihm (siehe ChatThreadRepository.purge).
import Foundation

public final class ChatDocumentRepository: @unchecked Sendable {
  /// Höchstens so viele Dokumente je Chat, so groß, so lang.
  public static let maxPerChat = 20
  public static let maxBytes = 64 * 1024
  public static let maxLines = 2000
  public static let kinds = ["plan", "entwurf", "zusammenfassung", "sonstiges"]

  let db: Database
  let clock: Clock

  public init(db: Database, clock: Clock) { self.db = db; self.clock = clock }

  private static func doc(_ r: SQLRow) -> ChatDocument {
    ChatDocument(id: r.text("id"), threadId: r.text("thread_id"), title: r.text("title"), kind: r.text("kind"),
                 content: r.text("content"), version: Int(r.int("version") ?? 1), replaces: r.string("replaces"),
                 foreignText: (r.int("foreign_text") ?? 0) != 0, noteId: r.string("note_id"), vaultPath: r.string("vault_path"),
                 createdAt: r.text("created_at"))
  }

  /// Die Dokumente eines Chats, älteste zuerst.
  public func list(thread: String) -> [ChatDocument] {
    ((try? db.query("SELECT * FROM chat_documents WHERE thread_id = ? ORDER BY created_at, rowid", [.text(thread)])) ?? []).map(Self.doc)
  }

  public func get(_ id: String) -> ChatDocument? {
    ((try? db.query("SELECT * FROM chat_documents WHERE id = ?", [.text(id)])) ?? []).first.map(Self.doc)
  }

  public func count(thread: String) -> Int {
    Int(((try? db.query("SELECT COUNT(*) AS n FROM chat_documents WHERE thread_id = ?", [.text(thread)])) ?? []).first?.int("n") ?? 0)
  }

  /// Legt ein Dokument an. Prüfungen (Größe, Zahl) macht der Aufrufer (`CoreServices.createDocument`).
  @discardableResult
  public func add(thread: String, title: String, kind: String, content: String, version: Int = 1, replaces: String? = nil,
                  foreign: Bool) throws -> ChatDocument {
    let id = StoreIds.make()
    let now = StoreDates.now(clock)
    try db.run("""
      INSERT INTO chat_documents (id, thread_id, title, kind, content, version, replaces, foreign_text, created_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
      """, [.text(id), .text(thread), .text(title), .text(kind), .text(content), .of(version),
            SQLValue.of(replaces), .of(foreign), .text(now)])
    return ChatDocument(id: id, threadId: thread, title: title, kind: kind, content: content, version: version, replaces: replaces,
                        foreignText: foreign, createdAt: now)
  }

  public func setNote(_ id: String, noteId: String?) {
    _ = try? db.run("UPDATE chat_documents SET note_id = ? WHERE id = ?", [SQLValue.of(noteId), .text(id)])
  }

  public func setVaultPath(_ id: String, path: String?) {
    _ = try? db.run("UPDATE chat_documents SET vault_path = ? WHERE id = ?", [SQLValue.of(path), .text(id)])
  }
}
