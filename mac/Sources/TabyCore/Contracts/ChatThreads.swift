// Mehrere Chats mit Verlauf, Löschen/Sichern und Dokumente aus dem Chat.
// Bauplan: docs/design-team/O-chat-verlauf-dokumente-bauplan.md (Abschnitt 2). Nur der Orchestrator ändert diese Datei.
import Foundation

public enum ChatThreadKind: String, Codable, Sendable { case main, normal, meeting, hermes }

/// Laufzeitzustand eines Chats, wird nicht gespeichert.
public enum ChatThreadActivity: String, Codable, Sendable { case idle, answering, queued, waitingForYou, stopped }

public struct ChatThread: Codable, Equatable, Identifiable, Sendable {
  public var id: String
  public var title: String
  public var kind: ChatThreadKind
  public var meetingKey: String?
  public var createdAt: String
  public var updatedAt: String
  public var messageCount: Int
  /// Zuletzt gesichert nach (relativ zum Vault).
  public var savedPath: String?
  public var activity: ChatThreadActivity
  /// Letzter Satz des Chats für die zweite Zeile der Verlaufsleiste (Plan X), ≤ 80 Zeichen, einzeilig; "" = keine.
  public var preview: String
  public init(id: String, title: String, kind: ChatThreadKind = .normal, meetingKey: String? = nil, createdAt: String,
              updatedAt: String, messageCount: Int = 0, savedPath: String? = nil, activity: ChatThreadActivity = .idle,
              preview: String = "") {
    self.preview = preview
    self.id = id; self.title = title; self.kind = kind; self.meetingKey = meetingKey; self.createdAt = createdAt
    self.updatedAt = updatedAt; self.messageCount = messageCount; self.savedPath = savedPath; self.activity = activity
  }
}

public struct ChatThreadHit: Equatable, Sendable {
  public var threadId: String
  public var title: String
  public var date: String
  public var snippet: String
  public var inTitle: Bool
  public init(threadId: String, title: String, date: String, snippet: String, inTitle: Bool) {
    self.threadId = threadId; self.title = title; self.date = date; self.snippet = snippet; self.inTitle = inTitle
  }
}

public struct ChatDeleteReport: Equatable, Sendable {
  public var messages: Int
  public var vaultSections: Int
  /// Ablaufdatum der ältesten automatischen Sicherung, die den Chat noch enthält (Sicherungen werden NICHT umgeschrieben).
  public var backupsExpireAt: String?
  public var cancelledTurn: Bool
  /// Alte Gesprächs-Zusammenfassungen im Vault ohne Chat-Marke: lassen sich keinem Chat zuordnen und bleiben liegen (der Dialog sagt das).
  public var unmarkedSummaryFiles: Int
  /// Der Vault-Teil ging nicht (Notaus, Ordner unsicher/nicht erreichbar); die Datenbank ist trotzdem bereinigt.
  public var vaultProblem: String?
  public init(messages: Int = 0, vaultSections: Int = 0, backupsExpireAt: String? = nil, cancelledTurn: Bool = false,
              unmarkedSummaryFiles: Int = 0, vaultProblem: String? = nil) {
    self.messages = messages; self.vaultSections = vaultSections; self.backupsExpireAt = backupsExpireAt; self.cancelledTurn = cancelledTurn
    self.unmarkedSummaryFiles = unmarkedSummaryFiles; self.vaultProblem = vaultProblem
  }
}

/// Was passieren soll, wenn die Zieldatei schon existiert. `ask` liefert den Fehlercode „EXISTS“.
public enum WriteConflict: String, Codable, Sendable { case ask, newFile, replace, append }

public struct ChatDocument: Codable, Equatable, Identifiable, Sendable {
  public var id: String
  public var threadId: String
  public var title: String
  public var kind: String
  public var content: String
  public var version: Int
  public var replaces: String?
  /// Enthält Text aus Mail/Web/Dateien (Fremdtext).
  public var foreignText: Bool
  public var noteId: String?
  public var vaultPath: String?
  public var createdAt: String
  public init(id: String, threadId: String, title: String, kind: String, content: String, version: Int = 1, replaces: String? = nil,
              foreignText: Bool = false, noteId: String? = nil, vaultPath: String? = nil, createdAt: String) {
    self.id = id; self.threadId = threadId; self.title = title; self.kind = kind; self.content = content; self.version = version
    self.replaces = replaces; self.foreignText = foreignText; self.noteId = noteId; self.vaultPath = vaultPath; self.createdAt = createdAt
  }
}

public struct VaultFolderChoice: Equatable, Sendable {
  /// Relativ zum Vault-Stamm, immer unter Lumi-Ordner oder Notizen-Ordner.
  public var path: String
  public var group: VaultScope
  public var isDefault: Bool
  public var isRecent: Bool
  public init(path: String, group: VaultScope, isDefault: Bool = false, isRecent: Bool = false) {
    self.path = path; self.group = group; self.isDefault = isDefault; self.isRecent = isRecent
  }
}

/// Wofür eine Ordnerwahl gebraucht wird (andere Standardordner: `chatSaveFolder` / `documentFolder`).
public enum VaultFolderPurpose: String, Sendable { case chat, document }

/// Vorhandene Datei im Vault, für den Konflikt-Dialog („Unterschiede“).
public struct ExistingFileInfo: Equatable, Sendable {
  public var path: String
  public var bytes: Int
  /// Lokale zonenlose ISO-Zeit.
  public var modifiedAt: String
  /// Erste Zeilen (höchstens ~400 Zeichen), Fremdtext.
  public var preview: String
  public init(path: String, bytes: Int, modifiedAt: String, preview: String = "") {
    self.path = path; self.bytes = bytes; self.modifiedAt = modifiedAt; self.preview = preview
  }
}

/// Ergebnis von `chatSaveToVaultResult`: die Datei und, falls „Danach löschen“ gewählt war, der Bericht des Löschens.
public struct ChatSaveResult: Equatable, Sendable {
  public var file: FileHit
  public var deleted: ChatDeleteReport?
  public init(file: FileHit, deleted: ChatDeleteReport? = nil) { self.file = file; self.deleted = deleted }
}
