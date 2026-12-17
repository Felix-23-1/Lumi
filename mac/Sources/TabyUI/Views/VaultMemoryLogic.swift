// Reine Logik für die Notizen-Reiter „Obsidian“ und „Gedächtnis“ und die Ordnerwahl in den Einstellungen:
// Gruppierung der Gedächtnis-Dateien, „Wann nutzen“-Auszug, Lesetext ohne Kopfzeilen, Suche, Unterordner-Prüfung.
import Foundation
import TabyCore

/// Ansicht der Notizen-Seite.
enum NotesMode: String, CaseIterable, Hashable {
  case lumi, obsidian, memory

  var title: String {
    switch self {
    case .lumi: "Lumi"
    case .obsidian: "Obsidian"
    case .memory: "Gedächtnis"
    }
  }

  /// Obsidian und Gedächtnis gibt es nur mit verbundenem Vault.
  static func available(connected: Bool) -> [NotesMode] { connected ? allCases : [.lumi] }

  /// Ein gespeicherter Modus, der ohne Vault nicht mehr existiert, fällt auf „Lumi“ zurück.
  static func effective(_ mode: NotesMode, connected: Bool) -> NotesMode {
    available(connected: connected).contains(mode) ? mode : .lumi
  }
}

/// Abschnitte des Lumi-Ordners; `folder` ist der Ordnername im Vault.
enum MemorySection: CaseIterable, Hashable {
  case memories, skills, conversations

  var title: String {
    switch self {
    case .memories: "Erinnerungen"
    case .skills: "Skills"
    case .conversations: "Gespräche"
    }
  }

  var folder: String {
    switch self {
    case .memories: "Erinnerungen"
    case .skills: "Skills"
    case .conversations: "Gespräche"
    }
  }

  /// Hinweis, wenn der Abschnitt leer ist.
  var empty: String {
    switch self {
    case .memories: "Noch nichts gemerkt. Sag Lumi im Chat, was sie sich merken soll."
    case .skills: "Noch keine Skills. Sag „merk dir den Ablauf“, wenn Lumi etwas wiederholen soll."
    case .conversations: "Noch keine Zusammenfassungen."
    }
  }
}

enum VaultMemoryLogic {
  /// Abschnitt eines Eintrags nach dem Ordnernamen im Pfad (mit oder ohne vorangestellten Lumi-Ordner).
  static func section(of entry: VaultEntry) -> MemorySection? {
    let dirs = entry.path.split(separator: "/").dropLast().map { String($0).precomposedStringWithCanonicalMapping }
    return MemorySection.allCases.first { s in dirs.contains(s.folder.precomposedStringWithCanonicalMapping) }
  }

  /// Einträge je Abschnitt in fester Reihenfolge; Dateien außerhalb der drei Ordner fallen weg.
  static func group(_ entries: [VaultEntry]) -> [(section: MemorySection, entries: [VaultEntry])] {
    MemorySection.allCases.map { s in (s, entries.filter { section(of: $0) == s }) }
  }

  /// Titel für die Zeile: der Titel des Eintrags, sonst der Dateiname ohne Endung.
  /// Rückfrage vor dem Löschen: Name und Pfad, immer nur Papierkorb.
  static let deleteQuestion = "In den Papierkorb legen?"
  static let deleteHint = "Du findest die Notiz dort wieder."
  static func deleteTarget(_ e: VaultEntry) -> String { "„\(title(e))“ · \(e.path)" }

  static func title(_ e: VaultEntry) -> String {
    let t = e.title.trimmingCharacters(in: .whitespacesAndNewlines)
    if !t.isEmpty { return t }
    return ((e.path as NSString).lastPathComponent as NSString).deletingPathExtension
  }

  /// „Wann nutzen“ aus der ersten Zeile eines Skills („Wann nutzen: freitags“, auch „**Wann nutzen:** …“); nil, wenn nicht vorhanden.
  static func whenToUse(_ snippet: String) -> String? {
    let plain = snippet.replacingOccurrences(of: "**", with: "")
      .trimmingCharacters(in: CharacterSet(charactersIn: "#>- ").union(.whitespacesAndNewlines))
    guard let r = plain.range(of: "wann nutzen", options: [.caseInsensitive, .anchored]) else { return nil }
    let rest = plain[r.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: ":– -").union(.whitespaces))
    return rest.isEmpty ? nil : rest
  }

  /// Zweite Zeile einer Zeile im Gedächtnis: bei Skills „Wann nutzen: …“, sonst die erste Textzeile.
  static func detail(_ e: VaultEntry, in section: MemorySection) -> String {
    if section == .skills, let w = whenToUse(e.snippet) { return "Wann nutzen: \(w)" }
    return e.snippet.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// Zahlenzeile im Kopf der Gedächtnis-Ansicht: „9 Erinnerungen · 3 Skills“ (leer = nichts).
  static func countText(_ entries: [VaultEntry]) -> String {
    let g = group(entries)
    func n(_ s: MemorySection) -> Int { g.first { $0.section == s }?.entries.count ?? 0 }
    var parts: [String] = []
    if n(.memories) > 0 { parts.append(n(.memories) == 1 ? "1 Erinnerung" : "\(n(.memories)) Erinnerungen") }
    if n(.skills) > 0 { parts.append(n(.skills) == 1 ? "1 Skill" : "\(n(.skills)) Skills") }
    return parts.joined(separator: " · ")
  }

  /// Suche über Titel, erste Zeile und Pfad (Groß-/Kleinschreibung egal); leere Suche = alles.
  static func filter(_ entries: [VaultEntry], query: String) -> [VaultEntry] {
    let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard !q.isEmpty else { return entries }
    return entries.filter { [$0.title, $0.snippet, $0.path].contains { $0.lowercased().contains(q) } }
  }

  /// Lesetext: ohne YAML-Kopf („---“ … „---“) am Anfang und ohne führende Leerzeilen.
  static func readingText(_ markdown: String) -> String {
    var lines = markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
    if lines.first?.trimmingCharacters(in: .whitespaces) == "---",
       let end = lines.dropFirst().firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" }) {
      lines.removeSubrange(0...end)
    }
    return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// Ordner der Datei im Vault für die Meta-Zeile („Projekte/Atlas“); leer im Wurzelordner.
  static func folderOf(_ path: String) -> String {
    (path as NSString).deletingLastPathComponent
  }
}

/// Ordnerwahl innerhalb des Vaults: nur echte Unterordner, als relativer Pfad.
enum VaultFolderLogic {
  /// Relativer Pfad von `chosen` im Vault. nil = nicht innerhalb. Gleicher Ordner wie der Vault gibt "" (ganzer Vault).
  /// Symbolische Verknüpfungen werden aufgelöst, damit keine Verknüpfung nach außen durchschlüpft.
  static func relativePath(chosen: String, vault: String) -> String? {
    let v = URL(fileURLWithPath: vault).resolvingSymlinksInPath().standardizedFileURL.path
    let c = URL(fileURLWithPath: chosen).resolvingSymlinksInPath().standardizedFileURL.path
    if c == v { return "" }
    guard c.hasPrefix(v + "/") else { return nil }
    return String(c.dropFirst(v.count + 1))
  }

  /// Fehlermeldung für die Ordnerwahl „Notizen-Ordner“ (leer = ganzer Vault ist erlaubt).
  static func notesFolderError(chosen: String, vault: String) -> String? {
    relativePath(chosen: chosen, vault: vault) == nil ? outside : nil
  }

  /// Fehlermeldung für den Lumi-Ordner: Unterordner, nicht der ganze Vault.
  static func memoryFolderError(chosen: String, vault: String) -> String? {
    guard let rel = relativePath(chosen: chosen, vault: vault) else { return outside }
    // Der Vault selbst ist kein Lumi-Ordner: „Wählen“ im Startordner des Dialogs ergibt genau das.
    if rel.isEmpty { return "Du hast den ganzen Vault gewählt. Wähle einen Unterordner, z. B. „Lumi“ (im Dialog kannst du ihn neu anlegen)." }
    return ObsidianLogic.writeFolderError(rel)
  }

  static let outside = "Bitte einen Ordner innerhalb deines Vaults wählen."

  /// Anzeige: Ordnername oder „Ganzer Vault“.
  static func notesFolderLabel(_ folder: String) -> String {
    let f = folder.trimmingCharacters(in: .whitespaces)
    return f.isEmpty ? "Ganzer Vault" : f
  }
}
