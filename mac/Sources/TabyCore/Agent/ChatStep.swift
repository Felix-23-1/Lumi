import Foundation

/// Statussatz im Chat: was Lumi gerade tut, aus dem Namen des Werkzeugs (Code, nicht Modell).
public enum ChatStep {
  /// Satz ohne Modell und vor dem ersten Werkzeug.
  public static let thinking = "Lumi denkt nach …"

  public static func sentence(tool name: String) -> String {
    if let exact = exact[name] { return exact }
    if name.hasPrefix("mcp_") || name.hasPrefix("mod_") { return "Lumi nutzt eine Erweiterung …" }
    let n = name.lowercased()
    func has(_ words: String...) -> Bool { words.contains { n.contains($0) } }
    if has("mail") { return "Lumi schaut in deine Mails …" }
    if has("event", "calendar", "free_time") { return "Lumi schaut in deinen Kalender …" }
    if has("habit") { return "Lumi schaut auf deine Gewohnheiten …" }
    if has("vault") { return "Lumi schaut in deinen Obsidian-Ordner …" }
    if has("note") { return "Lumi schaut in deine Notizen …" }
    if has("task") { return "Lumi kümmert sich um deine Aufgaben …" }
    if has("web", "page", "search_x", "docs") { return "Lumi sucht im Netz …" }
    if has("file") { return "Lumi sucht in deinen Dateien …" }
    if has("contact") { return "Lumi schaut in deine Kontakte …" }
    if has("timer", "focus") { return "Lumi stellt den Timer …" }
    return "Lumi arbeitet daran …"
  }

  private static let exact: [String: String] = [
    "show_item": "Lumi sucht es dir heraus …",
    "use_skill": "Lumi lädt einen Skill …",
    "add_event": "Lumi trägt den Termin ein …",
    "move_event": "Lumi verschiebt den Termin …",
    "delete_event": "Lumi entfernt den Termin …",
    "add_task": "Lumi legt die Aufgabe an …",
    "create_task": "Lumi legt die Aufgabe an …",
    "complete_task": "Lumi hakt die Aufgabe ab …",
    "add_note": "Lumi schreibt die Notiz …",
    "create_note": "Lumi schreibt die Notiz …",
    "save_vault_note": "Lumi legt die Notiz in Obsidian ab …",
    "draft_mail": "Lumi schreibt einen Entwurf …",
    "send_mail": "Lumi bereitet die Mail vor …",
    "remember_fact": "Lumi merkt sich das …",
    "plan_day": "Lumi plant deinen Tag …",
    "what_now": "Lumi sucht die nächste Aufgabe …",
    "get_overview": "Lumi verschafft sich einen Überblick …",
    "find_free_time": "Lumi sucht freie Zeit im Kalender …",
    "ask_hermes": "Lumi fragt Hermes …",
    "team_send": "Lumi bereitet einen Auftrag ans Agententeam vor …",
    "team_status": "Lumi sieht beim Agententeam nach …",
    "hand_to_agent": "Lumi übergibt an den Agenten …",
  ]
}
