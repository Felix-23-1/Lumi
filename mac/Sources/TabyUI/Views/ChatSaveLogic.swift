// Chat in den Vault sichern und Dokumente aus dem Chat (Bauplan O, Pakete 6 und 7): reine Entscheidungen und Wortlaut.
// Geschrieben wird nur auf Klick; hier steht nur, was die Oberfläche fragt und sagt. Das Prüfen der Pfade macht der Kern.
import Foundation
import TabyCore

enum ChatSaveLogic {
  // MARK: Ordner und Namen

  static func lumiFolder(_ s: TabySettings) -> String {
    let t = s.vaultWriteFolder.trimmingCharacters(in: .whitespacesAndNewlines)
    return t.isEmpty ? "Lumi" : t
  }

  static func chatFolder(_ s: TabySettings) -> String { lumiFolder(s) + "/" + sub(s.chatSaveFolder, "Chats") }
  static func documentFolder(_ s: TabySettings) -> String { lumiFolder(s) + "/" + sub(s.documentFolder, "Dokumente") }

  private static func sub(_ v: String, _ fallback: String) -> String {
    let t = v.trimmingCharacters(in: .whitespacesAndNewlines)
    return t.isEmpty || t.hasPrefix("/") || t.contains("..") ? fallback : t
  }

  /// Vorschlag für den Dateinamen: der Chat-Titel ohne Zeichen, die in Dateinamen nicht gehen (der Kern bereinigt noch einmal).
  static func defaultFileName(_ title: String) -> String {
    let kept = title.filter { $0.isLetter || $0.isNumber || $0 == " " || $0 == "-" || $0 == "_" }
    let words = kept.split(separator: " ").joined(separator: " ")
    let t = String(words.prefix(80)).trimmingCharacters(in: .whitespaces)
    return t.isEmpty ? "Chat" : t
  }

  /// „Lumi/Chats“ → „Lumi / Chats“ wäre Schmuck; der Pfad bleibt, wie er ist, nur gekürzt in der Mitte.
  static func shortFolder(_ path: String, limit: Int = 30) -> String {
    guard path.count > limit else { return path }
    let parts = path.split(separator: "/").map(String.init)
    guard parts.count > 2 else { return String(path.prefix(limit - 1)) + "…" }
    return parts[0] + "/…/" + parts[parts.count - 1]
  }

  // MARK: Einstellungen

  static func chatFolderInfo(lumi: String) -> String { "Unterordner im Lumi-Ordner „\(lumi)“. Dort landet „In den Vault sichern“, wenn du keinen anderen wählst." }
  static func documentFolderInfo(lumi: String) -> String { "Unterordner im Lumi-Ordner „\(lumi)“. Dort landet „In den Vault“ an einem Dokument, wenn du keinen anderen wählst (⌥ wählt den Ordner)." }
  static let writeNote = "Lumi legt nie von selbst etwas ab. Es entsteht nur, wenn du im Chat auf „In den Vault sichern“ oder an einem Dokument auf „In den Vault“ klickst."

  /// Zeile unter dem Notizen-Ordner: gelesen wird immer, geschrieben nur auf deinen Klick.
  static func notesFolderDetail(_ folder: String) -> String {
    let f = folder.trimmingCharacters(in: .whitespaces)
    return f.isEmpty
      ? "Ganzer Vault · Lumi liest hier und schreibt hier nie. Wähle einen Ordner, wenn gesicherte Chats und Dokumente auch dorthin dürfen."
      : "\(f) · Lumi liest hier; geschrieben wird nur auf deinen Klick (Chat sichern, Dokument in den Vault), nie von allein."
  }

  // MARK: Vorschau

  /// Erste Zeilen des Markdown-Texts für die Vorschau; `more` = wie viele Zeilen darunter noch kommen.
  static func previewLines(_ markdown: String, max: Int = 9, width: Int = 96) -> (lines: [String], more: Int) {
    let all = markdown.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    let lines = all.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    let head = lines.prefix(max).map { $0.count > width ? String($0.prefix(width - 1)) + "…" : $0 }
    return (Array(head), Swift.max(0, lines.count - head.count))
  }

  // MARK: Menü und Zustände

  enum SaveState: Equatable {
    case ready, noVault, halted
    var disabled: Bool { self != .ready }
    var note: String? { self == .noVault ? "kein Vault" : self == .halted ? "angehalten" : nil }
  }

  static func state(vaultPath: String, locked: Bool) -> SaveState {
    locked ? .halted : (vaultPath.trimmingCharacters(in: .whitespaces).isEmpty ? .noVault : .ready)
  }

  static let noVaultText = "Kein Vault verbunden. „In den Vault“ geht, sobald einer gewählt ist."
  static let haltedText = "Angehalten: Lumi schreibt nichts, bis du es wieder freigibst. Kopieren geht weiter."

  // MARK: Sichern-Dialog

  static func dialogTitle(_ title: String) -> String { "„\(ChatHistoryLogic.shortTitle(title, limit: 40))“ in den Vault sichern" }

  static func destination(folder: String, state: SaveState) -> String {
    state == .noVault ? "Es ist noch kein Vault verbunden." : "Steht danach in Obsidian unter \(folder)"
  }

  static func confirmTitle(deleteAfter: Bool) -> String { deleteAfter ? "Sichern und löschen" : "Sichern" }

  static func deleteNote(backupDays: Int) -> String {
    "Gelöscht wird erst, wenn die Datei geschrieben und geprüft ist. Gleiche Regeln wie „Für immer löschen“: Bis zu \(Swift.max(1, backupDays)) Tage bleibt der Chat noch in den automatischen Sicherungen."
  }

  static let toolsNote = "Sie enthalten oft Text aus Mail oder Web."
  static let notesFolderNote = "Nur im Lumi-Ordner oder Notizen-Ordner"

  /// Dateiname, den „Als neue Datei“ nehmen würde (der Kern zählt weiter, falls der auch schon da ist).
  static func nextName(_ name: String) -> String {
    let base = name.lowercased().hasSuffix(".md") ? String(name.dropLast(3)) : name
    return base + "-2.md"
  }

  static func withMd(_ name: String) -> String { name.lowercased().hasSuffix(".md") ? name : name + ".md" }

  /// Ergebnis nach dem Sichern: Toast und Zeile im Chat.
  static func savedToast(deleted: Bool) -> String { deleted ? "Gesichert und Chat gelöscht" : "In den Vault gesichert" }
  static func savedLine(_ path: String) -> String { "Chat im Vault gesichert · \(path)" }

  /// Pfad im Vault → absoluter Pfad auf dem Mac (nur zum Öffnen und für den Finder).
  static func absolute(vault: String, relative: String) -> String {
    var base = vault
    while base.count > 1 && base.hasSuffix("/") { base.removeLast() }
    return relative.hasPrefix("/") ? relative : base + "/" + relative
  }

  // MARK: Konflikt (Datei oder Notiz gibt es schon)

  struct ConflictChoice: Equatable, Identifiable {
    let mode: WriteConflict
    let title: String
    let detail: String
    var id: WriteConflict { mode }
  }

  /// Vorgewählt ist immer der sichere Weg: neue Datei bzw. Notiz.
  static func conflictChoices(note: Bool, fileName: String, allowAppend: Bool) -> [ConflictChoice] {
    if note {
      return [ConflictChoice(mode: .newFile, title: "Als neue Notiz ablegen", detail: "mit „(2)“ im Titel"),
              ConflictChoice(mode: .replace, title: "Ersetzen", detail: "Rückgängig geht")]
    }
    var out = [ConflictChoice(mode: .newFile, title: "Als neue Datei ablegen", detail: nextName(fileName)),
               ConflictChoice(mode: .replace, title: "Ersetzen", detail: "alte Datei geht in den Papierkorb")]
    if allowAppend { out.append(ConflictChoice(mode: .append, title: "Unten anhängen", detail: "mit Zeitstempel")) }
    return out
  }

  static func conflictTitle(name: String, folder: String?, note: Bool) -> String {
    note ? "Die Notiz „\(name)“ gibt es schon" : "„\(name)“ gibt es schon" + (folder.map { " in \($0)" } ?? "")
  }

  // MARK: Dokument-Karte

  static func documentCaption(_ d: ChatDocument) -> String {
    "Dokument · Markdown" + (d.version > 1 ? " · Fassung \(d.version)" : "")
  }

  /// Kurze Vorschau: die ersten Zeilen mit Inhalt, danach „… N Zeilen“.
  static func documentPreview(_ content: String, lines max: Int = 6) -> (lines: [String], rest: Int) {
    let all = content.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    let shown = Array(all.prefix(max)).map { $0.count > 90 ? String($0.prefix(89)) + "…" : $0 }
    return (shown, Swift.max(0, all.count - shown.count))
  }

  static func sizeText(_ content: String) -> String {
    let b = content.utf8.count
    if b < 1024 { return "\(b) Bytes" }
    let kb = Double(b) / 1024
    return String(format: "%.1f KB", kb).replacingOccurrences(of: ".", with: ",")
  }

  static let foreignNote = "enthält Text aus Mail oder Web"

  static func noteSavedLine(_ title: String) -> String { "In Notizen gespeichert · „\(ChatHistoryLogic.shortTitle(title, limit: 40))“" }
  static func vaultSavedLine(_ path: String) -> String { "Im Vault abgelegt · \(path)" }

  /// Welche Knöpfe stehen an der Karte? `note` = Notiz gibt es noch, `vault` = schon im Vault.
  struct DocButtons: Equatable {
    var vault: Bool
    var notes: Bool
    var copy = true
    var file = true
  }

  /// „In Notizen“ kommt nicht doppelt; im Vault darf man öfter ablegen (neue Fassung, anderer Ordner) – die Rückfrage schützt.
  static func buttons(noteSaved: Bool, vaultSaved: Bool) -> DocButtons { DocButtons(vault: true, notes: !noteSaved) }

  static func countLabel(_ n: Int) -> String { n == 1 ? "1 Dokument" : "\(n) Dokumente" }

  /// Das Dokument, zu dem ein `create_document`-Ergebnis im Chat gehört; nil bei Fehlern.
  static func createdDocumentId(_ msg: ChatMessage) -> String? {
    guard msg.role == .tool, msg.name == "create_document",
          let r = JSONValue.parse(ForeignContent.unwrap(msg.content ?? "{}")), r["ok"]?.boolValue == true,
          let id = r["id"]?.stringValue, !id.isEmpty else { return nil }
    return id
  }
}
