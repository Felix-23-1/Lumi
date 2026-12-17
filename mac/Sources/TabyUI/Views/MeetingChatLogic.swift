// „Meeting zusammenfassen“ im Chat: reine Logik (Zeilen, Texte, Schritte, Änderungen). Datum und Konflikte
// rechnet der Code (`MeetingSummary.dueWarning`, `GermanDateParser`), nie das Modell. In MeetingChatChecks geprüft.
import Foundation
import TabyCore

enum MeetingChatLogic {
  /// Ein Vorschlag in der Liste.
  struct Row: Identifiable, Equatable {
    var candidate: ActionCandidate
    var selected: Bool
    /// „Urlaub“, „Feiertag: …“, „Wochenende“ am Fälligkeitstag.
    var warning: String?
    /// Per Freitext geändert oder hinzugefügt: Akzentstrich und „geändert“ in der Meta-Zeile.
    var changed = false
    var id: String { candidate.id }
    var unclear: Bool { ActionItems.ownership(candidate) == .unclear }
  }

  /// Werkzeugzeile unter der Begrüßung („Mitschrift gelesen …“).
  struct Step: Identifiable, Equatable {
    enum Kind: Equatable { case ok, warn, err }
    var id: String
    var kind: Kind
    var text: String
    /// So viele Rückgängig-Schritte nimmt „Rückgängig“ zurück (nil = nicht rücknehmbar).
    var undoCount: Int?
    /// Bezeichnung dieses Schritts auf dem Rückgängig-Stapel; nur dann wird zurückgenommen, wenn er oben liegt.
    var undoLabel: String?
    var undone = false

    /// Gleiche leise Zeile wie im Chat-Verlauf (ToolRowView).
    func toolRow(undoable: Bool) -> ToolRow {
      ToolRow(id: id, tool: "meeting_chat", phase: kind == .ok ? .done : (kind == .warn ? .waiting : .failed),
              title: kind == .err ? "Nicht geklappt" : text, subject: kind == .err ? text : nil, note: nil,
              undoAvailable: undoable, undone: undone)
    }
  }

  static let tasksUndoLabel = "Aufgabe angelegt"
  static let noteUndoLabel = "Zusammenfassung in die Notiz übernommen"

  static func subtitle(_ title: String) -> String { "Zum Meeting „\(title)“" }

  static func greeting(_ title: String) -> String {
    "„\(title)“ ist vorbei – ich habe die Mitschrift gelesen. Bevor ich zusammenfasse: Was davon sind Aufgaben? Hak ab, was stimmt, oder ändere eine Zeile."
  }

  /// Nur klare Zusagen von dir und deine Merker sind vorgewählt; Vermutungen und „Zuständig unklar“ nicht.
  static func preselected(_ c: ActionCandidate) -> Bool {
    ActionItems.ownership(c) == .own && c.confidence != .guess
  }

  static func rows(_ start: MeetingChatStart, settings: TabySettings) -> [Row] {
    start.own.map { Row(candidate: $0, selected: preselected($0), warning: MeetingSummary.dueWarning(settings: settings, due: $0.due)) }
  }

  static func ownerLabel(_ c: ActionCandidate) -> String {
    switch ActionItems.ownership(c) {
    case .own: "Ich"
    case .unclear: "Zuständig unklar"
    case .other: c.owner ?? "?"
    }
  }

  /// „Zitat“ · [12:41] · Ich · Fr., 18. Dez.; ohne Modell mit den Auslösern statt des Modell-Urteils.
  static func meta(_ row: Row, fromCode: Bool, today: String) -> String {
    let c = row.candidate
    var parts: [String] = []
    parts.append(c.evidence.isEmpty ? "" : "„\(MeetingPrep.clip(c.evidence, maxChars: 70))“")
    if c.atSeconds > 0 { parts.append("[\(ActionItems.stamp(c.atSeconds))]") }
    if fromCode, case let t = ActionItems.triggers(in: c.evidence), !t.isEmpty {
      parts.append("Auslöser " + t.map { "„\($0)“" }.joined(separator: ", "))
    }
    parts.append(ownerLabel(c))
    // Geschütztes Leerzeichen: das Datum bricht nicht mitten im Datum um.
    if let due = c.due { parts.append(GermanDate.short(due).replacingOccurrences(of: " ", with: "\u{00A0}")) }
    if c.confidence == .guess, row.unclear { parts.append("klingt nach offener Frage") }
    if row.changed { parts.append("geändert") }
    return parts.filter { !$0.isEmpty }.joined(separator: " · ")
  }

  static func createLabel(_ n: Int) -> String {
    n == 0 ? "Aufgaben anlegen" : (n == 1 ? "1 Aufgabe anlegen" : "\(n) Aufgaben anlegen")
  }

  static func selectedCount(_ rows: [Row]) -> Int { rows.filter(\.selected).count }

  static func chosen(_ rows: [Row]) -> [ActionCandidate] {
    rows.filter { $0.selected && !$0.candidate.text.trimmingCharacters(in: .whitespaces).isEmpty }.map(\.candidate)
  }

  /// „141 Zeilen sind nur Gespräch“: Zeilen ohne Vorschlag.
  static func talkOnly(lineCount: Int, rows: [Row], others: Int) -> Int { max(0, lineCount - rows.count - others) }

  static func linesStep(_ s: MeetingChatStart) -> Step {
    let dur = s.minutes > 0 ? ", \(s.minutes) Min" : ""
    return Step(id: "read", kind: .ok, text: "Mitschrift gelesen: \(s.lineCount == 1 ? "1 Zeile" : "\(s.lineCount) Zeilen")\(dur)")
  }

  /// Schritte nach dem Lesen: Zeilen, Datum im Code, Konflikte, kein Modell.
  static func startSteps(_ s: MeetingChatStart, rows: [Row]) -> [Step] {
    var out = [linesStep(s)]
    if !s.hasModel {
      out.append(Step(id: "nomodel", kind: .err, text: "Kein Modell erreichbar"))
    } else if s.fromCode {
      out.append(Step(id: "codefallback", kind: .warn, text: "Das Modell hat nicht geantwortet – im Code gesucht"))
    }
    if s.fromCode, !rows.isEmpty {
      out.append(Step(id: "codefound", kind: .ok, text: "Im Code gesucht: \(rows.count == 1 ? "1 Zeile" : "\(rows.count) Zeilen") mit Auslöser"))
    }
    if let r = rows.first(where: { $0.candidate.due != nil }), let due = r.candidate.due {
      out.append(Step(id: "dates", kind: .ok, text: "Daten im Code berechnet: „\(MeetingPrep.clip(r.candidate.evidence, maxChars: 28))“ → \(GermanDate.short(due))"))
    }
    for r in rows where r.warning != nil {
      out.append(Step(id: "warn-\(r.id)", kind: .warn, text: "Konflikt: \(GermanDate.short(r.candidate.due ?? "")) – \(r.warning ?? "")"))
    }
    return out
  }

  /// Text über der Liste: je nach Lage ehrlich (kein Modell, nichts gefunden).
  static func lead(_ s: MeetingChatStart, rows: [Row]) -> String {
    if !s.hasModel {
      return rows.isEmpty
        ? "Ohne Modell kann ich nicht zusammenfassen, und im Text habe ich keine Zeile gefunden, die nach deiner Aufgabe klingt."
        : "Ohne Modell kann ich nicht zusammenfassen. Diese Zeilen klingen nach Aufgabe:"
    }
    return rows.isEmpty ? "Ich habe keine Aufgabe von dir gefunden." : greeting(s.title)
  }

  /// Meta-Zeile einer fremden Aufgabe: „Zitat“ · [mm:ss] · Anna · Mi. 16. Dez. · Für andere, wird nicht angelegt.
  static func otherMeta(_ c: ActionCandidate, today: String) -> String {
    meta(Row(candidate: c, selected: false, warning: nil), fromCode: false, today: today) + " · Für andere, wird nicht angelegt"
  }

  /// „… und 2 weitere“, wenn mehr als drei Aufgaben anderer da sind (nur drei stehen als Zeile).
  static func othersMore(_ others: [ActionCandidate]) -> String? {
    others.count > 3 ? "… und \(others.count - 3) weitere für andere" : nil
  }

  /// „Für andere (wird nicht angelegt): Anna – Folie 3 anpassen“, höchstens 3.
  static func othersLine(_ others: [ActionCandidate]) -> String? {
    guard !others.isEmpty else { return nil }
    let shown = others.prefix(3).map { "\($0.owner ?? "?") – \(MeetingPrep.clip($0.text, maxChars: 40))" }.joined(separator: "; ")
    return "Für andere, wird nicht angelegt: \(shown)\(others.count > 3 ? " …" : "")"
  }

  /// Änderung einer Zeile: Titel, Fälligkeit aus deutschem Text („bis Freitag“), „Nicht meine“. Datum und Konflikt neu im Code.
  static func edited(_ row: Row, title: String, dueText: String, now: String, settings: TabySettings) -> Row {
    var r = row
    let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
    if !t.isEmpty { r.candidate.text = t }
    let d = dueText.trimmingCharacters(in: .whitespaces)
    // Leer = Datum bleibt; nicht verstanden = Datum bleibt (nie raten).
    if !d.isEmpty, let ref = LocalTime.parse(now), let due = GermanDateParser.parse(d, now: ref).due {
      r.candidate.due = LocalTime.datePart(due)
    }
    // Wer die Zeile bearbeitet, hat entschieden: sie ist seine Aufgabe.
    r.candidate.owner = "ich"
    r.warning = MeetingSummary.dueWarning(settings: settings, due: r.candidate.due)
    return r
  }

  /// Liste nach einer Freitext-Änderung: unveränderte Zeilen bleiben (samt Haken); geänderte oder neue werden zu deinen
  /// (angehakt) oder, bei „unklar“, abgewählt; Urlaub und Feiertag am neuen Datum prüft der Code.
  static func revised(_ rows: [Row], _ rev: MeetingChatRevision, settings: TabySettings) -> [Row] {
    rev.proposals.map { c in
      if let old = rows.first(where: { $0.id == c.id }), old.candidate == c { return old }
      return Row(candidate: c, selected: ActionItems.ownership(c) == .own,
                 warning: MeetingSummary.dueWarning(settings: settings, due: c.due), changed: true)
    }
  }

  /// Abschnitte der Zusammenfassung für die Anzeige: (Überschrift, Stichpunkte).
  static func sections(_ draft: MeetingSummaryDraft) -> [(heading: String, items: [String])] {
    MeetingOutline.parse("## Zusammenfassung\n" + draft.text).first?.subs.map { ($0.heading, $0.items) } ?? []
  }

  /// Die angelegten Aufgaben als einzeln rücknehmbare Einträge (Id der erzeugten Aufgabe).
  static func createdEntries(_ tasks: [TabyTask], stepId: String?) -> [MeetingChatCreated] {
    tasks.map { MeetingChatCreated(id: $0.id, kind: .task, title: $0.title, stepId: stepId) }
  }

  /// Satz nach dem Anlegen: „2 Aufgaben angelegt“, bei anderen Namen zusätzlich ein ehrlicher Hinweis.
  static func createdText(_ n: Int) -> String {
    n == 0 ? "Keine Aufgabe angelegt" : (n == 1 ? "1 Aufgabe angelegt" : "\(n) Aufgaben angelegt")
  }

  /// Kurze Übernahme-Zeile: „In die Termin-Notiz übernommen · 14:41“.
  static func writtenText(now: String) -> String {
    "In die Termin-Notiz übernommen · \(GermanDate.time(now) ?? "")"
  }

  /// Hinweis auf die Vorlage: „Nach deiner Vorlage: Kurz · Entscheidungen“.
  static func templateLine(_ names: [String]) -> String? {
    names.isEmpty ? nil : "Nach deiner Vorlage: " + names.joined(separator: " · ")
  }
}
