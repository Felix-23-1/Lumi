// Werkzeug `search_conversations` (Stufe 3, Paket C): sucht in den gespeicherten Chat-Nachrichten (Nutzer und Lumi).
// Treffer sind kurze Ausschnitte, einzeln als Fremdtext verpackt (so setzt der Turn das Fremdtext-Flag wie bei Mail).
// Für Cloud-Modelle fallen Turns mit `find_files` weg (Dateinamen verlassen den Mac nie), wie im Verlauf.
import Foundation

enum ConversationSearch {
  static let toolName = "search_conversations"
  static let defaultLimit = 5
  static let maxLimit = 10
  static let maxTerms = 5
  static let snippetChars = 200
  static let maxScan = 5000

  struct Row { var createdAt: String; var message: ChatMessage }
  struct Hit: Equatable { var date: String; var role: String; var snippet: String }

  static let toolDef = ToolDef(
    name: toolName,
    description: "Sucht in früheren Chat-Nachrichten (deine und die des Nutzers), die nicht mehr im Verlauf stehen. Liefert kurze Ausschnitte mit Datum, neueste zuerst. Nur lesen.",
    parameters: ToolSchema.object([
      "query": ToolSchema.string("Suchbegriffe (alle müssen in derselben Nachricht vorkommen)"),
      "limit": ["type": "integer", "description": "Anzahl Treffer (Standard 5, höchstens 10)"],
    ], required: ["query"]))

  private static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

  /// Reine Suche über die Zeilen (älteste zuerst). Die jüngste Nutzernachricht und alles danach (der laufende Turn)
  /// zählt nicht mit. `cloud`: Turns mit `find_files` ausblenden.
  static func search(_ rows: [Row], query: String, limit: Int, cloud: Bool) -> [Hit] {
    let terms = query.split(whereSeparator: \.isWhitespace).prefix(maxTerms).map(String.init)
    guard !terms.isEmpty else { return [] }
    var rows = rows
    if let last = rows.lastIndex(where: { $0.message.role == .user }) { rows.removeSubrange(last...) }
    var hiddenTurn = Set<Int>()
    var turn = -1
    var turnOf: [Int] = []
    for r in rows {
      if r.message.role == .user || turn < 0 { turn += 1 }
      turnOf.append(turn)
      if cloud && FileSearch.usesFindFiles(r.message) { hiddenTurn.insert(turn) }
    }
    var hits: [Hit] = []
    for (i, r) in rows.enumerated().reversed() where hits.count < min(max(limit, 1), maxLimit) {
      guard r.message.role == .user || r.message.role == .assistant, !hiddenTurn.contains(turnOf[i]),
            let text = r.message.content, terms.allSatisfy({ text.range(of: $0, options: options) != nil }) else { continue }
      hits.append(Hit(date: r.createdAt, role: r.message.role == .user ? "user" : "assistant",
                      snippet: snippet(text, around: terms[0])))
    }
    return hits
  }

  /// Etwa `snippetChars` Zeichen um die erste Fundstelle, Zeilenumbrüche zu Leerzeichen.
  static func snippet(_ text: String, around term: String) -> String {
    let flat = text.split(whereSeparator: \.isNewline).joined(separator: " ")
    guard flat.count > snippetChars else { return flat }
    let at = flat.range(of: term, options: options).map { flat.distance(from: flat.startIndex, to: $0.lowerBound) } ?? 0
    let from = max(0, min(at - snippetChars / 3, flat.count - snippetChars))
    let a = flat.index(flat.startIndex, offsetBy: from), b = flat.index(a, offsetBy: snippetChars)
    return (from > 0 ? "…" : "") + flat[a..<b] + (b < flat.endIndex ? "…" : "")
  }
}

extension CoreServices {
  /// Führt `search_conversations` aus; nil, wenn der Name nicht passt. `cloud`: das Modell läuft nicht auf dem Mac.
  func conversationSearchTool(_ name: String, _ argsJson: String, cloud: Bool) -> JSONValue? {
    guard name == ConversationSearch.toolName else { return nil }
    let args = JSONValue.parse(argsJson.isEmpty ? "{}" : argsJson) ?? .object([:])
    let query = (args["query"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !query.isEmpty else { return ToolJSON.failure(code: "VALIDATION", error: "Suchbegriff fehlt.") }
    let limit = args["limit"]?.numberValue.map { Int($0) } ?? ConversationSearch.defaultLimit
    let rows = ((try? store.db.query("SELECT json, created_at FROM messages ORDER BY created_at DESC, rowid DESC LIMIT ?",
                                     [.of(ConversationSearch.maxScan)])) ?? []).reversed().compactMap { r -> ConversationSearch.Row? in
      guard let m = try? JSONDecoder().decode(ChatMessage.self, from: Data(r.text("json").utf8)) else { return nil }
      return ConversationSearch.Row(createdAt: r.text("created_at"), message: m)
    }
    let hits = ConversationSearch.search(Array(rows), query: query, limit: limit, cloud: cloud).map { h -> JSONValue in
      .object(["date": .string(h.date), "role": .string(h.role), "snippet": .string(ForeignContent.wrap(h.snippet))])
    }
    return ToolJSON.ok(["hits": .array(hits), "note": .string(ForeignContent.note)])
  }
}
