// Seite „Erweiterungen“ (Plan V): reine Logik ohne Oberfläche. Reiter, Esc-Schichten, Breiten, Notaus-Regeln und die
// Listen des Reiters Skills. Die Ansichten (ExtensionsPage, ExtensionsSkillsTab, SkillsInstallViews) zeichnen nur,
// was hier herauskommt.
import Foundation
import TabyCore

/// Reiter der Seite. Ein neuer Reiter = ein Eintrag hier (und eine Ansicht in `ExtensionsPage`); nichts steht als Platzhalter da.
enum ExtensionTab: String, CaseIterable, Identifiable, Hashable {
  case skills, connections, mods
  var id: String { rawValue }

  var title: String {
    switch self {
    case .skills: "Skills"
    case .connections: "Verbindungen"
    case .mods: "Mods"
    }
  }

  var symbol: String {
    switch self {
    case .skills: "puzzlepiece.extension"
    case .connections: "link"
    case .mods: "wand.and.stars"
    }
  }

  /// Ein Satz „Was ist das“ (gegen die Verwechslung der drei Dinge, Plan R10).
  var whatIsIt: String {
    switch self {
    case .skills:
      "Ein Skill ist eine Anleitung, die Lumi auf ein Kürzel hin befolgt, zum Beispiel /wochenplan. Ein fremder Skill ist nur Text: Er kann Lumi nicht mehr erlauben, als du freigibst."
    case .connections:
      "Verbindungen schließen Lumi an andere Dienste und Programme an: Kalender, Mail, Notion, Hermes, MCP-Server und mehr."
    case .mods:
      "Mods erweitern Lumi um Kurzbefehle und Werkzeuge. Skills sind Anleitungen für das Modell."
    }
  }
}

/// Was im Reiter Skills gerade offen ist: die Liste, das Formular „Neu“ oder „Installieren“.
enum SkillsMode: Equatable { case list, new, install }

enum ExtensionsLogic {
  static let title = "Erweiterungen"
  static let subtitle = "Skills, Verbindungen und Mods für Lumi"
  static let moreTitle = "Mehr"
  static let moreText = "Hier erscheinen künftig weitere Arten von Erweiterungen. Webhooks und Hermes findest du schon jetzt unter Verbindungen."

  /// Schmal (Insel): eine Spalte. Breit (Fenster): Liste links, Detail rechts. Unter 440 pt: zweizeilige Zeilen.
  static let narrowBelow: CGFloat = 560
  static let twoLineBelow: CGFloat = 440
  /// Zwei Spalten gibt es nur im großen Fenster und nur ab `narrowBelow`; die Insel bleibt bei einer Spalte.
  static func isWide(width: CGFloat, detached: Bool) -> Bool { detached && width >= narrowBelow }
  static func isTwoLine(width: CGFloat) -> Bool { width < twoLineBelow }

  /// Die Reiter in dieser Reihenfolge. Ab fünf Reitern bricht das Segment in ein Menü um.
  static var tabs: [ExtensionTab] { ExtensionTab.allCases }
  static func usesMenu(tabCount: Int) -> Bool { tabCount > 4 }

  // MARK: Esc in Schichten

  enum Escape: Equatable {
    /// Vorschau schließen (zurück zur Quelle).
    case closePreview
    /// Formular schließen (zurück zur Liste).
    case closeForm
    /// Zurück zum Chat.
    case leavePage
  }

  /// Esc schließt zuerst die Vorschau, dann das Formular; erst danach die Seite (zurück zum Chat).
  static func escape(tab: ExtensionTab, skills: SkillsMode, previewOpen: Bool) -> Escape {
    guard tab == .skills, skills != .list else { return .leavePage }
    return previewOpen ? .closePreview : .closeForm
  }

  // MARK: Notaus

  enum Action: Equatable {
    /// Lesen, Ansehen, Wechseln.
    case read
    /// Vorschau holen (Ordner, Datei, GitHub), installieren, hinzufügen, einschalten.
    case install, fetch, enable
    /// Dienst testen (Verbindungen).
    case test
  }

  /// Angehalten (Notaus): die Seite bleibt lesbar; Installieren, Abrufen, Einschalten und Testen sind gesperrt.
  static func isLocked(_ action: Action, stopped: Bool) -> Bool {
    guard stopped else { return false }
    return action != .read
  }

  // MARK: Zähler

  /// Zahl der eingeschalteten und freigegebenen Skills (für die Verlaufszeile des Fensters, in t3).
  static func activeSkillCount(_ mods: [ModInfo]) -> Int {
    mods.filter { $0.manifest.kind == .skill && ModsLogic.status($0) == .active }.count
  }
}

// MARK: - Reiter Skills

enum SkillsLogic {
  enum Status: Equatable { case active, justAdded, off, needsApproval }

  static func skills(_ mods: [ModInfo]) -> [ModInfo] { mods.filter { $0.manifest.kind == .skill } }

  static func command(_ m: ModInfo) -> String { (m.manifest.command ?? m.id).lowercased() }

  static func isInstalled(_ m: ModInfo) -> Bool { m.manifest.origin == .installed }

  static func status(_ m: ModInfo) -> Status {
    switch ModsLogic.status(m) {
    case .active: .active
    case .needsApproval: .needsApproval
    case .off: ModsLogic.isNew(m) ? .justAdded : .off
    }
  }

  /// Herkunft in t3: „selbst angelegt“ oder „installiert“ (alte Dateien ohne Herkunft zählen als selbst angelegt).
  static func originText(_ m: ModInfo) -> String { isInstalled(m) ? "installiert" : "selbst angelegt" }

  /// Zeilen-Meta: wer wartet auf den Nutzer, steht vorn; sonst die Herkunft.
  static func metaText(_ m: ModInfo) -> String {
    switch status(m) {
    case .justAdded: "noch aus"
    case .needsApproval: "Neue Fassung – Freigabe nötig"
    case .off: "aus · " + originText(m)
    case .active: originText(m)
    }
  }

  /// Wer Aufmerksamkeit braucht (frisch hinzugefügt, neue Fassung), steht oben; sonst nach Name.
  static func sorted(_ skills: [ModInfo]) -> [ModInfo] {
    func rank(_ m: ModInfo) -> Int {
      switch status(m) {
      case .justAdded, .needsApproval: 0
      case .active: 1
      case .off: 2
      }
    }
    return skills.sorted { a, b in
      rank(a) != rank(b) ? rank(a) < rank(b) : a.manifest.name.localizedCaseInsensitiveCompare(b.manifest.name) == .orderedAscending
    }
  }

  /// Der Satz unter dem Schalter „Lumi darf selbst wählen“.
  static func modelChoiceNote(_ m: ModInfo) -> String {
    m.modelMayChoose
      ? "An. Lumi darf ihn von sich aus wählen. Änderungen verlangen weiter deine Bestätigung."
      : "Aus. Dann läuft er nur, wenn du /\(command(m)) tippst."
  }

  /// Fertige Skills der Bibliothek, die noch nicht installiert sind.
  static func library(_ catalog: [CatalogMod], installed mods: [ModInfo]) -> [CatalogMod] {
    let have = Set(mods.map(\.id))
    return catalog.filter { $0.manifest.kind == .skill && !have.contains($0.id) }
  }

  /// „Von Lumi gemerkt“: Markdown-Dateien im Unterordner „Skills“ des Lumi-Ordners (nur ansehen).
  static func vaultSkills(_ entries: [VaultEntry]) -> [VaultEntry] {
    entries.filter { $0.path.split(separator: "/").dropLast().contains("Skills") }
  }

  // MARK: Befehl und Name

  /// Befehle, die Lumi selbst braucht (wie im Kern) und die eingebauten Chat-Befehle.
  static var reserved: Set<String> {
    Set(["hermes", "lumi", "recherche", "team"] + SlashMenuLogic.commands.map { String($0.command.dropFirst()) })
  }

  /// Befehl aus dem Namen: Kleinbuchstaben, Umlaute ausgeschrieben, nur a–z, 0–9 und „-“, höchstens 30 Zeichen.
  static func commandFromName(_ name: String) -> String {
    var s = name.lowercased()
    for (a, b) in [("ä", "ae"), ("ö", "oe"), ("ü", "ue"), ("ß", "ss")] { s = s.replacingOccurrences(of: a, with: b) }
    s = s.folding(options: .diacriticInsensitive, locale: nil)
    var out = ""
    for c in s {
      if c.isASCII, c.isLetter || c.isNumber { out.append(c) } else if !out.hasSuffix("-") { out.append("-") }
    }
    let trimmed = out.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    return String(trimmed.prefix(30)).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
  }

  static func isValidCommand(_ c: String) -> Bool {
    c.range(of: "^[a-z0-9-]{2,30}$", options: .regularExpression) != nil
  }

  /// Fehler unter dem Namensfeld (nil = in Ordnung): zu kurz, belegt, reserviert.
  static func commandProblem(_ command: String, existing mods: [ModInfo]) -> String? {
    let c = command.trimmingCharacters(in: .whitespaces).lowercased()
    guard !c.isEmpty else { return nil }
    guard isValidCommand(c) else { return "Aus diesem Namen wird kein gültiger Befehl. Nimm mindestens zwei Buchstaben oder Ziffern." }
    if reserved.contains(c) { return "Der Befehl /\(c) ist für Lumi reserviert. Nimm einen anderen Namen." }
    if skills(mods).contains(where: { self.command($0) == c }) { return "Der Befehl /\(c) ist schon belegt. Nimm einen anderen Namen." }
    return nil
  }

  static let modelChoiceLabel = "Lumi darf selbst wählen"

  /// Aus „Wann nutzen“ und „Schritte“ wird die Anleitung (gleiche Form wie die Skills, die Lumi selbst merkt).
  static func prompt(when: String, steps: String) -> String {
    let w = when.trimmingCharacters(in: .whitespacesAndNewlines)
    let s = steps.trimmingCharacters(in: .whitespacesAndNewlines)
    return (w.isEmpty ? "" : "Wann nutzen: \(w)\n\n") + "Schritte:\n" + s
  }

  static func canCreate(name: String, when: String, steps: String, command: String, existing: [ModInfo]) -> Bool {
    !name.trimmingCharacters(in: .whitespaces).isEmpty
      && !steps.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && isValidCommand(command) && commandProblem(command, existing: existing) == nil
  }

  /// „1,2 KB“ (deutsches Komma).
  static func sizeText(_ bytes: Int) -> String {
    if bytes < 1000 { return "\(bytes) B" }
    let kb = Double(bytes) / 1000
    return (kb < 10 ? String(format: "%.1f", kb) : String(format: "%.0f", kb)).replacingOccurrences(of: ".", with: ",") + " KB"
  }

  /// Anzeige der lesenden Werkzeuge in der Vorschau („list_tasks“ → „Aufgaben lesen“); unbekannte bleiben unverändert.
  static func toolLabel(_ name: String) -> String {
    let known: [String: String] = [
      "list_tasks": "Aufgaben lesen", "list_events": "Termine lesen", "list_habits": "Gewohnheiten lesen", "list_notes": "Notizen lesen",
      "search_notes": "Notizen durchsuchen", "get_overview": "Tagesübersicht lesen", "show_plan": "Tagesplan ansehen",
    ]
    return known[name] ?? name
  }
}
