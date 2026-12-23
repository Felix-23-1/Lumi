// Auswahl beim „/“ im Eingabefeld (Plan S2, Mockup hermes-chat-slash-menue.html): reine Logik ohne Oberfläche.
// Hermes zuerst (im Hermes-Chat stattdessen „/lumi“), dann Skills, dann Chat-Befehle. ↑↓ wählen, ⏎ und Tab fügen den Befehl samt
// Leerzeichen ein (senden nie), Esc schließt, Tippen filtert. Die Ansicht (SlashMenuView) zeichnet nur, was hier herauskommt.
import Foundation
import TabyCore

enum SlashMenuLogic {
  /// Ein Skill, wie ihn die Liste braucht (aus `ModInfo`): freigegeben und eingeschaltet.
  struct Skill: Equatable {
    var command: String
    var summary: String
    /// Installiert (fremder Text): die Zeile trägt rechts „installiert“.
    var installed = false
  }

  struct Entry: Equatable, Identifiable {
    enum Kind: Equatable { case hermes, lumi, skill, command, manage }
    var kind: Kind
    /// Mit führendem „/“.
    var command: String
    var detail: String
    var group: String
    var symbol: String
    /// Ausgegraut (Hermes nicht eingerichtet): ⏎ öffnet die Einstellungen statt etwas einzufügen.
    var disabled = false
    /// Link-Text rechts („In Einstellungen einrichten“).
    var hint: String?
    /// Stiller Text rechts in t3 („installiert“).
    var meta: String?
    /// Anzeige statt des Befehls (nur „Erweiterungen verwalten …“).
    var label: String?
    var id: String { command }
  }

  struct Group: Equatable, Identifiable {
    var title: String
    var entries: [Entry]
    var id: String { title }
  }

  /// Taste und Beschriftung in der Fußzeile; `trailing` steht rechts („Tippen filtert“, „mit Verlauf“).
  struct FooterKey: Equatable { var keys: [String]; var label: String }
  struct Footer: Equatable {
    var keys: [FooterKey]
    var trailing: String?
  }

  struct Menu: Equatable {
    var groups: [Group]
    var query: String
    var selected: Int
    var footer: Footer
    var entries: [Entry] { groups.flatMap(\.entries) }
    var noHit: Bool { entries.isEmpty }
    var current: Entry? { entries.indices.contains(selected) ? entries[selected] : nil }
  }

  /// Was die Umgebung sagt: Chat-Art und ob Hermes eingerichtet ist.
  struct Context: Equatable {
    var hermesReady: Bool
    /// Der aktive Chat ist ein Hermes-Chat (dann „/lumi“ statt „/hermes“).
    var inHermesChat = false
    /// Noch keine Nachricht in diesem Chat (kein Eintrag im Verlauf): „/hermes“ startet hier einen Hermes-Chat.
    var isNewChat = false
    var skills: [Skill] = []
    /// Agententeam verbunden: „/team“ erscheint in der Liste.
    var teamReady = false
  }

  static let noSettingsHint = "Hermes einrichten"
  static let manageLabel = "Erweiterungen verwalten …"
  static let manageDetail = "Skills, Verbindungen und Mods"
  static let hermesNew = "Hermes-Chat starten: alle weiteren Nachrichten gehen an Hermes"
  static let hermesMid = "Einen Auftrag an Hermes schicken. Der Chat bleibt ein Chat mit Lumi"
  static let hermesOff = "Hermes ist noch nicht eingerichtet"
  static let lumiDetail = "Einmal an Lumi, mit dem Verlauf. Bleibt ein Hermes-Chat"
  static let teamDetail = "Einen Auftrag an dein Agententeam geben; du bestätigst vor dem Senden"
  static let noHitText = "Kein Befehl gefunden"
  static let noHitNote = "Mit ⏎ geht der Text so ab, wie er ist"

  /// Chat-Befehle, die das Eingabefeld wirklich kennt (nur echte).
  static let commands: [(command: String, detail: String)] = [
    ("/recherche", "Recherche-Karte öffnen, die Frage dahinter wird gleich gestellt"),
  ]

  /// Die Liste ist offen, solange das Feld mit „/“ beginnt und noch kein Leerzeichen oder Zeilenumbruch folgt.
  static func isOpen(_ input: String) -> Bool {
    guard input.hasPrefix("/") else { return false }
    return !input.contains(where: { $0.isWhitespace })
  }

  /// Einträge zum Filter („he“ für „/he“); leer = alle. Gruppen ohne Treffer fehlen.
  static func groups(query: String, _ c: Context) -> [Group] {
    let q = query.lowercased()
    var all: [Group] = []
    if c.inHermesChat {
      all.append(Group(title: "Lumi", entries: [Entry(kind: .lumi, command: "/lumi", detail: lumiDetail, group: "Lumi", symbol: "bubble.left")]))
    } else if c.hermesReady {
      all.append(Group(title: "Hermes", entries: [Entry(kind: .hermes, command: "/hermes", detail: c.isNewChat ? hermesNew : hermesMid,
                                                         group: "Hermes", symbol: "paperplane")]))
    } else {
      all.append(Group(title: "Hermes", entries: [Entry(kind: .hermes, command: "/hermes", detail: hermesOff, group: "Hermes", symbol: "paperplane",
                                                         disabled: true, hint: noSettingsHint)]))
    }
    if c.teamReady {
      all.append(Group(title: "Agententeam", entries: [Entry(kind: .command, command: "/team", detail: teamDetail, group: "Agententeam", symbol: "person.3")]))
    }
    // Ein Skill namens „hermes“ gilt nur, solange Hermes nicht eingerichtet ist (wie im Kern).
    let skills = c.skills.filter { !($0.command == "hermes" && c.hermesReady) }
      .sorted { $0.command < $1.command }
      .map { Entry(kind: .skill, command: "/" + $0.command, detail: $0.summary, group: "Skills", symbol: "puzzlepiece.extension",
                   meta: $0.installed ? "installiert" : nil) }
    // Die letzte Zeile der Gruppe öffnet die Seite „Erweiterungen“ (nichts zum Einfügen).
    let manage = Entry(kind: .manage, command: "/erweiterungen", detail: manageDetail, group: "Skills", symbol: "puzzlepiece.extension", label: manageLabel)
    all.append(Group(title: "Skills", entries: skills + [manage]))
    let cmds = commands.map { Entry(kind: .command, command: $0.command, detail: $0.detail, group: "Befehle", symbol: "magnifyingglass") }
    all.append(Group(title: "Befehle", entries: cmds))
    return all.compactMap { g in
      let hit = g.entries.filter { q.isEmpty || $0.command.dropFirst().lowercased().hasPrefix(q) }
      return hit.isEmpty ? nil : Group(title: g.title, entries: hit)
    }
  }

  /// Das Menü zum Eingabetext; nil, wenn die Liste zu ist. `selected` wird in den gültigen Bereich gezogen (vorgewählt: der erste).
  static func menu(input: String, _ c: Context, selected: Int = 0) -> Menu? {
    guard isOpen(input) else { return nil }
    let query = String(input.dropFirst())
    let g = groups(query: query, c)
    let count = g.reduce(0) { $0 + $1.entries.count }
    let sel = count == 0 ? 0 : min(max(0, selected), count - 1)
    var m = Menu(groups: g, query: query, selected: sel, footer: Footer(keys: []))
    m.footer = footer(for: m, c)
    return m
  }

  static func footer(for m: Menu, _ c: Context) -> Footer {
    if m.noHit { return Footer(keys: [FooterKey(keys: ["Esc"], label: "schließen")], trailing: nil) }
    let choose = FooterKey(keys: ["↑", "↓"], label: "wählen")
    let close = FooterKey(keys: ["Esc"], label: "schließen")
    if m.current?.kind == .manage {
      return Footer(keys: [choose, FooterKey(keys: ["⏎"], label: "öffnen"), close], trailing: nil)
    }
    if m.current?.disabled == true {
      return Footer(keys: [choose, FooterKey(keys: ["⏎"], label: "einrichten"), close], trailing: nil)
    }
    let insert = FooterKey(keys: ["⏎"], label: "einfügen")
    if c.inHermesChat { return Footer(keys: [choose, insert, close], trailing: "mit Verlauf") }
    return Footer(keys: [choose, insert, close], trailing: "Tippen filtert")
  }

  /// ↑↓ ohne Umbruch: am Rand bleibt die Wahl stehen.
  static func move(_ selected: Int, by delta: Int, count: Int) -> Int {
    guard count > 0 else { return 0 }
    return min(max(0, selected + delta), count - 1)
  }

  enum Pick: Equatable {
    /// Befehl samt Leerzeichen ins Feld schreiben (senden nie).
    case insert(String)
    /// Hermes ist nicht eingerichtet: Erweiterungen › Verbindungen (Zeile Hermes) öffnen.
    case openSettings
    /// „Erweiterungen verwalten …“: die Seite öffnen, Reiter Skills.
    case openExtensions
  }

  static func pick(_ e: Entry) -> Pick {
    if e.kind == .manage { return .openExtensions }
    return e.disabled ? .openSettings : .insert(e.command + " ")
  }

  /// Skills aus den Mods: freigegeben und eingeschaltet, Befehl und ein Satz (erste Zeile der Beschreibung).
  static func skills(from mods: [ModInfo]) -> [Skill] {
    mods.filter { $0.manifest.kind == .skill && $0.enabled && $0.approved }.map {
      Skill(command: ($0.manifest.command ?? $0.id).lowercased(), summary: oneLine($0.manifest.description),
            installed: $0.manifest.origin == .installed)
    }
  }

  static func oneLine(_ text: String) -> String {
    text.split(whereSeparator: { $0.isNewline }).first.map { String($0).trimmingCharacters(in: .whitespaces) } ?? ""
  }

  // MARK: - Hinweise im Eingabefeld und im Chat

  /// Zeile über der Pille beim Tippen von „/hermes “ im neuen Chat (nur wenn Hermes eingerichtet ist).
  static let hermesAnnounce = "Das wird ein Hermes-Chat: Alles, was du hier schreibst, geht an Hermes."

  /// Zeile über der Pille beim Tippen von „/hermes “ in einem Chat, der schon läuft (auch der Hauptchat): hier wäre es nur ein einzelner Auftrag.
  static let hermesSingle = "In diesem Chat ist „/hermes“ ein einzelner Auftrag. Für einen Chat nur mit Hermes:"
  static let hermesOwnChatButton = "In neuem Hermes-Chat starten"

  /// Hermes ist bereit, der Text beginnt mit „/hermes “, und der Chat ist weder neu noch schon ein Hermes-Chat.
  static func offersOwnHermesChat(input: String, isNewChat: Bool, inHermesChat: Bool, hermesReady: Bool) -> Bool {
    !isNewChat && !inHermesChat && hermesReady && HermesChatRules.announcesHermesChat(input)
  }

  static func announcesHermesChat(input: String, isNewChat: Bool, hermesReady: Bool) -> Bool {
    isNewChat && hermesReady && HermesChatRules.announcesHermesChat(input)
  }

  /// Platzhalter der Pille.
  static func placeholder(hermesChat: Bool, locked: Bool, queued: Bool, lockedText: String, other: String) -> String {
    if locked { return lockedText }
    if queued { return "Schreib weiter – wird eingereiht" }
    return hermesChat ? "An Hermes schreiben …" : other
  }

  /// Nachricht des Nutzers, wie sie im Chat steht: im neuen Chat ohne „/hermes“ (die Anzeige vor dem Speichern), im Hermes-Chat „/lumi“ ohne Befehl.
  static func shownUserText(_ text: String, hermesChat: Bool, isNewChat: Bool, hermesReady: Bool) -> (text: String, toLumi: Bool) {
    if hermesChat, let lumi = HermesChatRules.lumiText(text), !lumi.isEmpty { return (lumi, true) }
    if hermesChat || (isNewChat && hermesReady), let task = HermesChatRules.hermesTask(text), !task.isEmpty { return (task, false) }
    return (text, false)
  }
}
