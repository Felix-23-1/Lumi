// Zustand des Reiters Skills: Formular „Neu“, Installieren mit Vorschau, Meldungen. Alles geht über die Dienste
// (`previewSkillImport`, `installImportedSkill`, …); geladen wird nur auf Klick, installiert nur auf „Installieren“.
// Fehlercodes des Kerns werden hier in ruhige deutsche Sätze übersetzt, nie als Rohcode gezeigt.
import Foundation
import SwiftUI
import TabyCore

/// Ein Fehler, wie ihn der Nutzer sieht: ein Satz, optional Auswahl (mehrere Skills im Repository), und was er tun kann.
struct SkillIssue: Equatable {
  enum Kind: Equatable { case address, network, locked, choice, expired, command, generic }
  var kind: Kind
  var text: String
  /// Nur bei `.choice`: Adressen einzelner Skills (höchstens 30).
  var choices: [String] = []

  /// „Erneut versuchen“ ist sinnvoll (Netz, abgelaufene Vorschau).
  var canRetry: Bool { kind == .network || kind == .expired }
}

enum SkillErrors {
  /// Rohe Kennung statt Satz (z. B. „RATE_LIMIT“) oder leer: so etwas zeigen wir nie.
  static func looksRaw(_ s: String) -> Bool {
    let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
    if t.isEmpty { return true }
    if t.range(of: "^[A-Z0-9_]{3,}$", options: .regularExpression) != nil { return true }
    return ["Error Domain", "NSURL", "Optional(", "NSCocoa"].contains { t.contains($0) }
  }

  /// Adressen aus der Meldung bei `SKILL_CHOICE`: Zeilen „• https://github.com/…“ (höchstens 30).
  static func choices(from message: String) -> [String] {
    message.split(whereSeparator: \.isNewline).compactMap { line -> String? in
      let t = line.trimmingCharacters(in: .whitespaces)
      guard t.hasPrefix("•") else { return nil }
      let a = t.dropFirst().trimmingCharacters(in: .whitespaces)
      return a.hasPrefix("https://github.com/") ? a : nil
    }.prefix(30).map { $0 }
  }

  static let genericText = "Das hat nicht geklappt. Es wurde nichts geändert."

  /// Der Kern liefert Code und deutschen Satz; hier wird beides zu dem, was die Seite zeigt.
  static func present(code: String, message: String) -> SkillIssue {
    func core(_ fallback: String = genericText) -> String { looksRaw(message) ? fallback : message }
    switch code {
    case "BAD_ADDRESS":
      return .init(kind: .address, text: "Das ist keine GitHub-Adresse. Erlaubt sind nur Adressen mit https://github.com/ …")
    case "NO_NETWORK":
      return .init(kind: .network, text: "Kein Netz. Prüfe deine Verbindung und versuche es noch einmal. Über „Nur lokal“ ist dieser Weg gesperrt.")
    case "TIMEOUT", "NETWORK":
      return .init(kind: .network, text: core("Der Abruf bei GitHub hat nicht geklappt. Versuche es noch einmal."))
    case "REDIRECT_BLOCKED":
      return .init(kind: .address, text: "GitHub hat auf eine Adresse weitergeleitet, die Lumi nicht abruft. Der Abruf wurde abgebrochen.")
    case "LOCAL_ONLY":
      return .init(kind: .locked, text: core("Im Nur-lokal-Modus ruft Lumi nichts aus dem Netz ab. Wähle den Skill als Ordner oder Datei."))
    case "LOCKED":
      return .init(kind: .locked, text: StopLogic.lockedMessage)
    case "SKILL_CHOICE":
      let list = choices(from: message)
      return .init(kind: .choice, text: list.isEmpty ? core() : "Hier liegen mehrere Skills. Wähle einen aus:", choices: list)
    case "PREVIEW_EXPIRED", "INTEGRITY":
      return .init(kind: .expired, text: core("Die Vorschau ist abgelaufen. Prüfe den Skill bitte noch einmal."))
    case "INVALID_MOD":
      return .init(kind: .command, text: core())
    case "TOOL_NOT_ALLOWED":
      return .init(kind: .generic, text: "Ein gewähltes Werkzeug ist für installierte Skills nicht erlaubt. Es sind nur lesende Werkzeuge möglich.")
    case "INSTALL":
      return .init(kind: .generic, text: "Das Installieren hat nicht geklappt. Es wurde nichts geändert.")
    default:
      // RATE_LIMIT, FORBIDDEN, GITHUB_ERROR, NOT_FOUND, TOO_LARGE, INVALID_SKILL, BAD_ARCHIVE, SYMLINK, … : der Satz des Kerns ist schon deutsch.
      return .init(kind: .generic, text: core())
    }
  }

  static func present<T>(_ r: ToolResult<T>) -> SkillIssue? {
    if case .failure(let code, let error) = r { return present(code: code, message: error) }
    return nil
  }
}

@MainActor
final class SkillsPageModel: ObservableObject {
  enum SourceKind: String, CaseIterable, Identifiable {
    case folder, file, github
    var id: String { rawValue }
    var title: String { self == .folder ? "Ordner" : self == .file ? "Datei" : "GitHub" }
  }

  struct Toast: Equatable, Identifiable {
    let id = UUID()
    var text: String
    /// Kennung des Skills, den „Rückgängig“ wieder entfernt (nur nach Installieren).
    var undoSkill: String?
    var ok = true
  }

  @Published var mode: SkillsMode = .list
  @Published var selected: String?
  @Published var readingText: Set<String> = []
  @Published var toast: Toast?

  // Formular „Neu“
  @Published var name = ""
  @Published var when = ""
  @Published var steps = ""
  @Published var chosenOwnTools: Set<String> = []
  @Published var showTools = false
  @Published var formError: String?

  // Installieren
  @Published var sourceKind: SourceKind = .folder
  @Published var address = ""
  @Published var busy = false
  @Published var preview: SkillImportPreview?
  @Published var issue: SkillIssue?
  @Published var command = ""
  @Published var chosenTools: Set<String> = []
  @Published var commandProblem: String?
  private(set) var lastSource: SkillImportSource?

  init(mode: SkillsMode = .list) { self.mode = mode }

  var previewOpen: Bool { preview != nil }

  /// Befehl aus dem Namen (Formular „Neu“).
  var ownCommand: String { SkillsLogic.commandFromName(name) }

  // MARK: Wechsel

  func start(_ m: SkillsMode) {
    mode = m
    issue = nil; formError = nil
    if m == .install { preview = nil }
  }

  func backToList() {
    mode = .list
    preview = nil; issue = nil; formError = nil; address = ""; commandProblem = nil
  }

  /// Zurück von der Vorschau zur Quelle (Esc, „Abbrechen“).
  func closePreview() { preview = nil; commandProblem = nil }

  func resetNew() { name = ""; when = ""; steps = ""; chosenOwnTools = []; showTools = false; formError = nil }

  // MARK: Vorschau (nichts wird installiert)

  func check(_ source: SkillImportSource, services: TabyServices, stopped: Bool = false) async {
    guard !busy else { return }
    if ExtensionsLogic.isLocked(.fetch, stopped: stopped) { issue = .init(kind: .locked, text: StopLogic.lockedMessage); return }
    busy = true; issue = nil
    lastSource = source
    let r = await services.previewSkillImport(source)
    busy = false
    switch r {
    case .ok(let p):
      preview = p
      command = p.command
      chosenTools = Set(p.suggestedTools).intersection(p.allowedTools)
      commandProblem = nil
    case .failure(let code, let error):
      preview = nil
      issue = SkillErrors.present(code: code, message: error)
    }
  }

  func checkGitHub(services: TabyServices, stopped: Bool = false) async {
    let a = address.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !a.isEmpty else { return }
    await check(.github(a), services: services, stopped: stopped)
  }

  func pickChoice(_ url: String, services: TabyServices, stopped: Bool = false) async {
    address = url
    await check(.github(url), services: services, stopped: stopped)
  }

  func retry(services: TabyServices, stopped: Bool = false) async {
    guard let s = lastSource else { return }
    await check(s, services: services, stopped: stopped)
  }

  // MARK: Installieren (nur auf Klick, genau die Bytes der Vorschau)

  func install(services: TabyServices, mods: [ModInfo], stopped: Bool = false, refresh: () async -> Void) async {
    guard let p = preview, !busy else { return }
    if ExtensionsLogic.isLocked(.install, stopped: stopped) { issue = .init(kind: .locked, text: StopLogic.lockedMessage); return }
    let cmd = command.trimmingCharacters(in: .whitespaces).lowercased()
    if let problem = SkillsLogic.commandProblem(cmd, existing: mods) ?? (SkillsLogic.isValidCommand(cmd) ? nil : "Der Befehl darf nur Kleinbuchstaben, Ziffern und „-“ enthalten (2 bis 30 Zeichen).") {
      commandProblem = problem
      return
    }
    busy = true
    let r = await services.installImportedSkill(previewId: p.id, command: cmd, tools: chosenTools.sorted())
    busy = false
    switch r {
    case .ok(let info):
      preview = nil; issue = nil; commandProblem = nil; address = ""
      mode = .list
      selected = nil
      toast = Toast(text: "Skill installiert: /\(SkillsLogic.command(info)) – noch aus", undoSkill: info.id)
      await refresh()
    case .failure(let code, let error):
      let i = SkillErrors.present(code: code, message: error)
      if i.kind == .command { commandProblem = i.text } else { preview = nil; issue = i }
    }
  }

  /// „Rückgängig“ nach dem Installieren = Entfernen (Papierkorb; das Entfernen lässt sich selbst zurücknehmen).
  func undoInstall(services: TabyServices, refresh: () async -> Void) async {
    guard let id = toast?.undoSkill else { return }
    toast = nil
    _ = await services.deleteMod(id)
    await refresh()
  }

  // MARK: Neu anlegen

  func create(services: TabyServices, mods: [ModInfo], stopped: Bool = false, refresh: () async -> Void) async {
    guard !busy else { return }
    let cmd = ownCommand
    guard SkillsLogic.canCreate(name: name, when: when, steps: steps, command: cmd, existing: mods) else {
      formError = SkillsLogic.commandProblem(cmd, existing: mods) ?? "Name und Schritte brauchen Text."
      return
    }
    if ExtensionsLogic.isLocked(.install, stopped: stopped) { formError = StopLogic.lockedMessage; return }
    busy = true
    let prompt = SkillsLogic.prompt(when: when, steps: steps)
    let r = await services.createSkillMod(name: name.trimmingCharacters(in: .whitespaces), command: cmd, prompt: prompt,
                                          tools: chosenOwnTools.sorted())
    switch r {
    case .ok(let info):
      // Selbst geschrieben: gleich an (Plan E7).
      let on = await services.setModEnabled(info.id, true)
      busy = false
      resetNew(); mode = .list
      if case .failure(_, let e) = on {
        toast = Toast(text: "Skill angelegt: /\(cmd) – noch aus (\(SkillErrors.looksRaw(e) ? "Einschalten klappte nicht" : e))", ok: false)
      } else {
        toast = Toast(text: "Skill angelegt: /\(cmd) – an")
      }
      await refresh()
    case .failure(let code, let error):
      busy = false
      formError = SkillErrors.present(code: code, message: error).text
    }
  }

  // MARK: Einzelner Skill

  func setModelMayChoose(_ id: String, _ on: Bool, services: TabyServices, refresh: () async -> Void) async {
    let r = await services.setSkillModelMayChoose(id, on)
    if let i = SkillErrors.present(r) { toast = Toast(text: i.text, ok: false) }
    await refresh()
  }

  func remove(_ id: String, services: TabyServices, refresh: () async -> Void) async {
    let r = await services.deleteMod(id)
    if let i = SkillErrors.present(r) { toast = Toast(text: i.text, ok: false) } else { selected = nil }
    await refresh()
  }

  func export(_ id: String, to folder: String, services: TabyServices) async {
    let r = await services.exportSkillAsSkillMd(id, to: folder)
    switch r {
    case .ok(let path): toast = Toast(text: "Gesichert: \((path as NSString).lastPathComponent)/SKILL.md")
    case .failure(let code, let e): toast = Toast(text: SkillErrors.present(code: code, message: e).text, ok: false)
    }
  }

  func enable(_ id: String, _ on: Bool, services: TabyServices, stopped: Bool = false, refresh: () async -> Void) async {
    if on, ExtensionsLogic.isLocked(.enable, stopped: stopped) { toast = Toast(text: StopLogic.lockedMessage, ok: false); return }
    let r = await services.setModEnabled(id, on)
    if let i = SkillErrors.present(r) { toast = Toast(text: i.text, ok: false) }
    await refresh()
  }

  func addFromLibrary(_ id: String, services: TabyServices, stopped: Bool = false, refresh: () async -> Void) async {
    if ExtensionsLogic.isLocked(.install, stopped: stopped) { toast = Toast(text: StopLogic.lockedMessage, ok: false); return }
    let r = await services.installCatalogMod(id)
    switch r {
    case .ok(let info):
      toast = Toast(text: "Skill hinzugefügt: /\(SkillsLogic.command(info)) – noch aus", undoSkill: info.id)
    case .failure(let code, let e):
      toast = Toast(text: SkillErrors.present(code: code, message: e).text, ok: false)
    }
    await refresh()
  }
}
