// Werkzeuge des Recherche-Agenten: web_search, web_fetch, ask_user, save_note.
// Die Beschreibungen sind deutsch und knapp; das Modell sieht nur diese vier Werkzeuge.
import Foundation

enum ResearchTools {
  static let definitions: [ToolDef] = [
    ToolDef(name: "web_search",
            description: "Sucht im Internet. Liefert Treffer mit Titel, Link und Kernaussage. Nutze konkrete Suchbegriffe.",
            parameters: ToolSchema.object(["query": ToolSchema.string("Suchbegriffe oder eine konkrete Frage")], required: ["query"])),
    ToolDef(name: "web_fetch",
            description: "Liest eine Webseite und gibt den Text gekürzt zurück. Nur für Seiten, die du wirklich brauchst.",
            parameters: ToolSchema.object(["url": ToolSchema.string("Vollständige Adresse (https://…)")], required: ["url"])),
    ToolDef(name: "ask_user",
            description: "Stellt dem Nutzer 1–3 kurze Rückfragen und wartet auf die Antwort in Stichpunkten. Nur wenn etwas Wesentliches fehlt, das du nicht selbst recherchieren kannst.",
            parameters: [
              "type": "object",
              "properties": .object(["questions": .object([
                "type": "array", "items": .object(["type": "string"]), "description": "1 bis 3 kurze Fragen",
              ])]),
              "required": ["questions"],
              "additionalProperties": false,
            ]),
    ToolDef(name: "save_note",
            description: "Speichert das fertige Ergebnis als Notiz in Lumi. Rufe es genau einmal am Ende auf.",
            parameters: ToolSchema.object([
              "title": ToolSchema.string("Kurzer Titel der Anfrage"),
              "content": ToolSchema.string("Die Notiz als Markdown in der vorgegebenen Gliederung"),
            ], required: ["title", "content"])),
  ]

  static func ok(_ fields: [String: JSONValue]) -> String {
    var f = fields; f["ok"] = true
    return JSONValue.object(f).jsonString()
  }

  static func fail(_ code: String, _ message: String) -> String {
    JSONValue.object(["ok": false, "code": .string(code), "error": .string(message)]).jsonString()
  }

  /// Kürzt eine Ausgabe hart auf `max` Zeichen, damit der Kontext nicht vollläuft.
  static func truncate(_ text: String, max: Int) -> String {
    guard text.count > max else { return text }
    return String(text.prefix(max)) + "\n…[gekürzt]"
  }

  /// Hostname für die Fortschrittsanzeige („Lese: weclapp.com“).
  static func hostLabel(_ urlString: String) -> String {
    URL(string: urlString)?.host?.replacingOccurrences(of: "www.", with: "") ?? String(urlString.prefix(40))
  }
}
