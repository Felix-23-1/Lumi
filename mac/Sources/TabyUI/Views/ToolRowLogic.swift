// Werkzeugzeilen im Chat (Stufe 1, Paket B): pro Aufruf eine leise Zeile, abgeleitet aus den gespeicherten
// ChatMessage-Aufrufen und -Ergebnissen. Reine Logik, ohne SwiftUI. Nur Titel, nie Inhalte aus Mails oder Nachrichten.
import Foundation
import TabyCore

struct ToolRow: Equatable, Identifiable {
  enum Phase: Equatable { case running, waiting, done, failed }

  /// Kennung des Aufrufs (tool_call_id).
  let id: String
  let tool: String
  var phase: Phase
  /// Fester Teil, z. B. „Termin angelegt“.
  var title: String
  /// Hervorgehobener Teil, z. B. der Titel des Termins.
  var subject: String?
  /// Leiser Zusatz, z. B. „gesendet“ oder „von dir erlaubt“.
  var note: String?
  /// Aufgeklappt: Angaben und Ergebnis in Kurzform.
  var detail: [String] = []
  /// Bezeichnung, mit der dieser Schritt auf dem Rückgängig-Stapel steht (nil = nicht rücknehmbar).
  var undoPrefix: String?
  var undoAvailable = false
  var undone = false
  /// „Nochmal“ nach einem Fehlschlag.
  var retry = false
  /// E-Mail oder Nachricht ist raus: nie ein Rückgängig-Knopf.
  var sent = false

  /// Echter Fehlschlag (Warnfarbe); Ablehnen, Ablauf und Abbruch sind keine Fehler.
  var isError: Bool { phase == .failed && title == "Nicht geklappt" }

  var text: String {
    var s = title
    if let subject, !subject.isEmpty { s += ": " + subject }
    if let note, !note.isEmpty { s += " · " + note }
    return s
  }
}

enum ToolRowLogic {
  /// Vergangenheit und Grundform je Werkzeug. Lesende Schritte stehen mit drin, Mails nur mit Titel.
  private static let labels: [String: (done: String, action: String)] = [
    "add_task": ("Aufgabe angelegt", "Aufgabe anlegen"), "remind_me": ("Erinnerung angelegt", "Erinnerung anlegen"),
    "complete_task": ("Aufgabe erledigt", "Aufgabe abhaken"), "reopen_task": ("Aufgabe wieder geöffnet", "Aufgabe öffnen"),
    "update_task": ("Aufgabe geändert", "Aufgabe ändern"), "delete_task": ("Aufgabe gelöscht", "Aufgabe löschen"),
    "postpone_tasks": ("Aufgaben verschoben", "Aufgaben verschieben"),
    "add_note": ("Notiz angelegt", "Notiz anlegen"), "update_note": ("Notiz geändert", "Notiz ändern"),
    "delete_note": ("Notiz gelöscht", "Notiz löschen"),
    "add_event": ("Termin eingetragen", "Termin eintragen"), "move_event": ("Termin verschoben", "Termin verschieben"),
    "delete_event": ("Termin gelöscht", "Termin löschen"),
    "schedule_job": ("Auftrag geplant", "Auftrag planen"), "cancel_job": ("Auftrag gestoppt", "Auftrag stoppen"),
    "add_habit": ("Gewohnheit angelegt", "Gewohnheit anlegen"), "check_habit": ("Gewohnheit abgehakt", "Gewohnheit abhaken"),
    "remember_fact": ("Gemerkt", "Fakt merken"), "forget_fact": ("Fakt vergessen", "Fakt vergessen"),
    "memory_save": ("Gemerkt", "Fakt merken"), "memory_forget": ("Vergessen", "Fakt vergessen"),
    "save_skill": ("Skill gemerkt", "Skill merken"), "update_skill": ("Skill aktualisiert", "Skill aktualisieren"),
    "save_vault_note": ("In Obsidian abgelegt", "Notiz in Obsidian ablegen"),
    "send_mail": ("E-Mail", "E-Mail senden"), "send_message": ("Nachricht", "Nachricht senden"),
    "draft_mail": ("Entwurf angelegt", "Entwurf anlegen"), "archive_mail": ("Mail archiviert", "Mail archivieren"),
    "trash_mail": ("Mail in den Papierkorb gelegt", "Mail löschen"),
    "start_timer": ("Timer gestellt", "Timer stellen"), "cancel_timer": ("Timer gestoppt", "Timer stoppen"),
    "start_focus": ("Fokus gestartet", "Fokus starten"), "stop_focus": ("Fokus beendet", "Fokus beenden"),
    "plan_day": ("Tag geplant", "Tag planen"), "run_shortcut": ("Kurzbefehl ausgeführt", "Kurzbefehl ausführen"),
    "create_apple_note": ("Apple-Notiz angelegt", "Apple-Notiz anlegen"), "call_webhook": ("Webhook aufgerufen", "Webhook aufrufen"),
    // Lesen
    "get_overview": ("Überblick geholt", "Überblick holen"), "list_tasks": ("Aufgaben gelesen", "Aufgaben lesen"),
    "list_notes": ("Notizen gelesen", "Notizen lesen"), "search_notes": ("Notizen durchsucht", "Notizen durchsuchen"),
    "list_events": ("Kalender gelesen", "Kalender lesen"), "list_calendars": ("Kalender gelesen", "Kalender lesen"),
    "find_free_time": ("Freie Zeit gesucht", "Freie Zeit suchen"), "list_jobs": ("Aufträge gelesen", "Aufträge lesen"),
    "list_memories": ("Gemerktes gelesen", "Gemerktes lesen"), "list_habits": ("Gewohnheiten gelesen", "Gewohnheiten lesen"),
    "list_messages": ("Nachrichten gelesen", "Nachrichten lesen"), "list_weekly_goals": ("Wochenziele gelesen", "Wochenziele lesen"),
    "show_plan": ("Plan angesehen", "Plan ansehen"), "what_now": ("Nächste Aufgabe gesucht", "Nächste Aufgabe suchen"),
    "find_contact": ("Kontakte durchsucht", "Kontakte durchsuchen"), "web_search": ("Im Netz gesucht", "Im Netz suchen"),
    "web_fetch": ("Seite gelesen", "Seite lesen"), "search_vault": ("Obsidian durchsucht", "Obsidian durchsuchen"),
    "read_vault_note": ("Obsidian-Notiz gelesen", "Obsidian-Notiz lesen"), "find_files": ("Dateien durchsucht", "Dateien durchsuchen"),
    "list_shortcuts": ("Kurzbefehle gelesen", "Kurzbefehle lesen"), "search_apple_notes": ("Apple-Notizen durchsucht", "Apple-Notizen durchsuchen"),
    "list_mail": ("Mails gelesen", "Mails lesen"), "read_mail": ("Mail gelesen", "Mail lesen"), "search_mail": ("Mails durchsucht", "Mails durchsuchen"),
    "show_item": ("Gefunden", "Etwas heraussuchen"), "hand_to_agent": ("An den Agenten übergeben", "An den Agenten übergeben"),
    "team_status": ("Agententeam angesehen", "Beim Agententeam nachsehen"), "ask_user": ("Rückfrage gestellt", "Rückfrage stellen"),
  ]

  /// Lumis Schritte, die sich über den Rückgängig-Stapel zurücknehmen lassen: Anfang der Bezeichnung dort.
  /// Nur was heute technisch geht (`undoSnapshot` in TimersUndoSearch.swift); Anlegen und Senden gehören nicht dazu.
  private static let undoPrefixes: [String: String] = [
    "update_task": "Aufgabe geändert", "update_note": "Notiz geändert", "delete_event": "Termin gelöscht",
    "move_event": "Termin verschoben", "cancel_job": "Auftrag gestoppt", "forget_fact": "Fakt vergessen",
    "delete_task": "Aufgabe gelöscht", "complete_task": "Aufgabe erledigt", "delete_note": "Notiz gelöscht",
    "postpone_tasks": "Aufgaben verschoben",
  ]
  private static let vaultMemoryTools: Set<String> = ["save_skill", "update_skill", "memory_save", "memory_forget"]
  private static let sentTools: Set<String> = ["send_mail", "send_message"]

  private static let detailKeys: [(String, String)] = [
    ("title", "Titel"), ("name", "Name"), ("start", "Start"), ("end", "Ende"), ("due", "Fällig"), ("date", "Datum"),
    ("time", "Uhrzeit"), ("calendar", "Kalender"), ("to", "An"), ("subject", "Betreff"), ("query", "Suche"),
    ("minutes", "Minuten"), ("label", "Name"), ("category", "Kategorie"), ("priority", "Priorität"),
  ]
  /// Fehlercodes, deren Meldung Lumi selbst schreibt (nie fremder Text); nur diese erscheinen in der Zeile.
  private static let ownReasons: Set<String> = ["INVALID_ARGS", "NOT_FOUND", "CONFLICT", "MAIL_OFF", "TIMEOUT", "READ_ONLY"]

  static func label(_ tool: String) -> (done: String, action: String) {
    if let l = labels[tool] { return l }
    if tool.hasPrefix("mcp_") || tool.hasPrefix("mod_") { return ("Erweiterung genutzt", "Erweiterung nutzen") }
    return ("Werkzeug genutzt", "Werkzeug nutzen")
  }

  private static func clip(_ s: String, _ n: Int = 60) -> String {
    let one = s.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    return one.count > n ? String(one.prefix(n - 1)) + "…" : one
  }

  private static func parse(_ s: String?) -> JSONValue {
    JSONValue.parse(ForeignContent.unwrap(s ?? "")) ?? .object([:])
  }

  /// Zeile für einen beantworteten Aufruf.
  static func row(call: ToolCall, result: ChatMessage, pending: [PendingConfirmation] = []) -> ToolRow {
    let tool = call.function.name
    let args = JSONValue.parse(call.function.arguments.isEmpty ? "{}" : call.function.arguments) ?? .object([:])
    let res = parse(result.content)
    let ok = res["ok"]?.boolValue == true
    let code = res["code"]?.stringValue
    let names = label(tool)
    var row = ToolRow(id: call.id, tool: tool, phase: ok ? .done : .failed, title: names.done)
    row.detail = detailLines(args: args)

    if !ok {
      switch code {
      case "NEEDS_CONFIRMATION":
        row.phase = .waiting
        row.title = "Wartet auf Bestätigung"
        row.subject = clip(res["summary"]?.stringValue ?? names.action)
        row.note = pending.contains { $0.tool == tool } ? nil : "am Mac"
      case "REJECTED":
        row.title = "Abgelehnt"; row.subject = names.action; row.note = "nichts ausgeführt"
      case "EXPIRED":
        row.title = "Nicht mehr gültig"; row.subject = names.action; row.note = "nichts ausgeführt"; row.retry = true
      case "CANCELLED":
        row.title = "Abgebrochen"; row.subject = names.action
      default:
        row.title = "Nicht geklappt"; row.subject = names.action; row.retry = true
        if let code, ownReasons.contains(code), let why = res["error"]?.stringValue { row.note = clip(why, 80) }
      }
      row.detail.append("Ergebnis: " + (row.phase == .waiting ? "wartet auf dich" : (row.note ?? row.title).lowercased()))
      return row
    }

    // Gelungen: Titel aus dem Ergebnis, sonst aus den Angaben.
    var subject: String?
    for path in [["task", "title"], ["note", "title"], ["event", "title"], ["job", "name"], ["habit", "name"], ["habit", "title"]] {
      if let s = res[path[0]]?[path[1]]?.stringValue, !s.isEmpty { subject = s; break }
    }
    if vaultMemoryTools.contains(tool), let message = res["message"]?.stringValue {
      // „Gemerkt: Zahnarzt nur vormittags“ → fester Teil und Titel.
      let parts = message.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
      row.title = parts.first ?? names.done
      subject = parts.count > 1 ? parts[1] : nil
      if tool == "memory_save" || tool == "memory_forget" || tool == "update_skill" || tool == "save_skill" { row.undoPrefix = message }
    }
    if tool == "remember_fact" { subject = args["text"]?.stringValue }
    if tool == "save_vault_note" || tool == "draft_mail" { subject = args["title"]?.stringValue ?? args["subject"]?.stringValue }
    if sentTools.contains(tool) {
      row.sent = true
      row.note = "gesendet"
      if tool == "send_mail" {
        row.title = args["to"]?.stringValue.map { "E-Mail an \(clip($0, 40))" } ?? "E-Mail"
        subject = args["subject"]?.stringValue
      }
    }
    if subject == nil { subject = ["title", "name", "query"].lazy.compactMap { args[$0]?.stringValue }.first }
    row.subject = subject.map { clip($0) }
    if res["confirmed"]?.boolValue == true, row.note == nil { row.note = "von dir erlaubt" }
    if !row.sent, let p = undoPrefixes[tool] { row.undoPrefix = p }
    row.detail.append("Ergebnis: " + (row.sent ? "gesendet, nicht rücknehmbar" : "erledigt") + (res["confirmed"]?.boolValue == true ? ", von dir erlaubt" : ""))
    return row
  }

  /// Zeile für einen Aufruf ohne Ergebnis: läuft, wartet auf eine Karte, oder wurde abgebrochen.
  static func openRow(call: ToolCall, running: Bool, pending: [PendingConfirmation]) -> ToolRow {
    let tool = call.function.name
    let names = label(tool)
    let args = JSONValue.parse(call.function.arguments.isEmpty ? "{}" : call.function.arguments) ?? .object([:])
    var row = ToolRow(id: call.id, tool: tool, phase: .running, title: ChatStep.sentence(tool: tool))
    row.detail = detailLines(args: args)
    if !running {
      row.phase = .failed; row.title = "Abgebrochen"; row.subject = names.action
    } else if let card = pending.first(where: { $0.tool == tool }) {
      row.phase = .waiting; row.title = "Wartet auf dich"; row.subject = clip(card.summary)
    }
    return row
  }

  /// „Titel: Zahnarzt · Start: …“ nur aus erlaubten Feldern (nie Text oder Inhalt von Mails und Nachrichten).
  static func detailLines(args: JSONValue) -> [String] {
    let parts = detailKeys.compactMap { key, name -> String? in
      guard let v = args[key]?.stringValue, !v.isEmpty else { return nil }
      return "\(name): \(clip(v, 40))"
    }
    return parts.isEmpty ? [] : ["Angaben: " + parts.prefix(4).joined(separator: " · ")]
  }

  /// Rückgängig nur an der neuesten rücknehmbaren Zeile und nur, wenn sie noch oben auf dem Stapel steht.
  static func applyUndo(_ rows: inout [ToolRow], undoLabel: String?, undone: Set<String>) {
    for i in rows.indices where undone.contains(rows[i].id) { rows[i].undone = true; rows[i].undoPrefix = nil }
    guard let label = undoLabel else { return }
    guard let i = rows.lastIndex(where: { $0.undoPrefix != nil && $0.phase == .done && !$0.sent && !$0.undone }) else { return }
    // Verschieben heißt dort „1 Aufgabe verschoben“ oder „3 Aufgaben verschoben“.
    let postponed = rows[i].tool == "postpone_tasks" && (label.hasSuffix("Aufgabe verschoben") || label.hasSuffix("Aufgaben verschoben"))
    if let p = rows[i].undoPrefix, label.hasPrefix(p) || postponed {
      rows[i].undoAvailable = true
    }
  }
}
