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
  struct Hit: Equatable { var date: String; var role: String; var snippet: String; var chat: String = "" }
  struct Chat { var id: String; var title: String; var rows: [Row] }

  static let toolDef = ToolDef(
    name: toolName,
    description: "Sucht in früheren Chat-Nachrichten (deine und die des Nutzers) in allen Chats oder nur in diesem. Liefert kurze Ausschnitte mit Datum und Chat-Titel, neueste zuerst. Nur lesen.",
    parameters: ToolSchema.object([
      "query": ToolSchema.string("Suchbegriffe (alle müssen in derselben Nachricht vorkommen)"),
      "limit": ["type": "integer", "description": "Anzahl Treffer (Standard 5, höchstens 10)"],
      "scope": ["type": "string", "enum": ["this", "all"], "description": "this = nur dieser Chat, all = alle Chats (Standard)"],
    ], required: ["query"]))

  private static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

  /// Reine Suche über die Zeilen (älteste zuerst). Die jüngste Nutzernachricht und alles danach (der laufende Turn)
  /// zählt nicht mit. `cloud`: Turns mit `find_files` ausblenden.
  static func search(_ rows: [Row], query: String, limit: Int, cloud: Bool, cutRunningTurn: Bool = true) -> [Hit] {
    let terms = query.split(whereSeparator: \.isWhitespace).prefix(maxTerms).map(String.init)
    guard !terms.isEmpty else { return [] }
    var rows = rows
    if cutRunningTurn, let last = rows.lastIndex(where: { $0.message.role == .user }) { rows.removeSubrange(last...) }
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

  /// Suche über mehrere Chats: Turns und Abschneiden gelten je Chat, damit sich Turns nie vermischen. Den laufenden Turn gibt es nur im
  /// Chat `current`; die jüngste Frage eines anderen Chats ist echter Verlauf und bleibt auffindbar. Neueste zuerst, jeder Treffer trägt den Chat-Titel.
  static func search(chats: [Chat], current: String, query: String, limit: Int, cloud: Bool) -> [Hit] {
    var all: [Hit] = []
    for c in chats {
      all += search(c.rows, query: query, limit: limit, cloud: cloud, cutRunningTurn: c.id == current).map { var h = $0; h.chat = c.title; return h }
    }
    return Array(all.enumerated().sorted { $0.element.date != $1.element.date ? $0.element.date > $1.element.date : $0.offset < $1.offset }
      .map(\.element).prefix(min(max(limit, 1), maxLimit)))
  }

  /// Verlaufs-Suche der Oberfläche (reiner Code): erst Titel, dann Nachrichten; alle Wörter müssen vorkommen, ohne Akzente und Groß/Klein.
  /// Höchstens ein Treffer je Chat (der Titel gewinnt, sonst die jüngste passende Nachricht). `messages`: neueste zuerst.
  static func threadHits(threads: [ChatThread], messages: [(thread: String, createdAt: String, message: ChatMessage)],
                         query: String, limit: Int) -> [ChatThreadHit] {
    let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
    guard !terms.isEmpty else { return [] }
    let match = { (text: String) in terms.allSatisfy { text.range(of: $0, options: options) != nil } }
    var out = threads.filter { match($0.title) }.map {
      ChatThreadHit(threadId: $0.id, title: $0.title, date: $0.updatedAt, snippet: $0.title, inTitle: true)
    }
    var seen = Set(out.map(\.threadId))
    let titles = Dictionary(threads.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
    for m in messages where m.message.role == .user || m.message.role == .assistant {
      guard let t = titles[m.thread], !seen.contains(m.thread), let text = m.message.content, match(text) else { continue }
      seen.insert(m.thread)
      out.append(ChatThreadHit(threadId: m.thread, title: t, date: m.createdAt, snippet: snippet(text, around: terms[0]), inTitle: false))
    }
    return Array(out.prefix(min(max(limit, 1), 50)))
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
  /// Neueste `maxScan` Nachrichten (alle Chats oder einer), neueste zuerst.
  private func scanMessages(thread: String?) -> [(thread: String, createdAt: String, message: ChatMessage)] {
    let rows = (try? store.db.query("SELECT json, created_at, thread_id FROM messages" + (thread == nil ? "" : " WHERE thread_id = ?")
                                    + " ORDER BY created_at DESC, rowid DESC LIMIT ?",
                                    (thread.map { [SQLValue.text($0)] } ?? []) + [.of(ConversationSearch.maxScan)])) ?? []
    return rows.compactMap { r in
      (try? JSONDecoder().decode(ChatMessage.self, from: Data(r.text("json").utf8))).map { (r.text("thread_id"), r.text("created_at"), $0) }
    }
  }

  public func chatSearchThreads(_ query: String, limit: Int) async -> [ChatThreadHit] {
    ConversationSearch.threadHits(threads: store.chatThreads.list(), messages: scanMessages(thread: nil), query: query, limit: limit)
  }

  /// Führt `search_conversations` aus; nil, wenn der Name nicht passt. `cloud`: das Modell läuft nicht auf dem Mac.
  func conversationSearchTool(_ name: String, _ argsJson: String, cloud: Bool) -> JSONValue? {
    guard name == ConversationSearch.toolName else { return nil }
    let args = JSONValue.parse(argsJson.isEmpty ? "{}" : argsJson) ?? .object([:])
    let query = (args["query"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !query.isEmpty else { return ToolJSON.failure(code: "VALIDATION", error: "Suchbegriff fehlt.") }
    let limit = args["limit"]?.numberValue.map { Int($0) } ?? ConversationSearch.defaultLimit
    let current = turnThread
    let only = args["scope"]?.stringValue == "this" ? current : nil
    let titles = Dictionary(store.chatThreads.list().map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
    // Je Chat in zeitlicher Reihenfolge (älteste zuerst): so bilden sich Turns nie über Chats hinweg.
    var byChat: [String: [ConversationSearch.Row]] = [:]
    for m in scanMessages(thread: only).reversed() { byChat[m.thread, default: []].append(.init(createdAt: m.createdAt, message: m.message)) }
    let chats = byChat.keys.sorted().map { ConversationSearch.Chat(id: $0, title: titles[$0] ?? "Chat", rows: byChat[$0] ?? []) }
    let hits = ConversationSearch.search(chats: chats, current: current, query: query, limit: limit, cloud: cloud).map { h -> JSONValue in
      .object(["date": .string(h.date), "role": .string(h.role), "chat": .string(ForeignContent.wrap(h.chat)),
               "snippet": .string(ForeignContent.wrap(h.snippet))])
    }
    return ToolJSON.ok(["hits": .array(hits), "note": .string(ForeignContent.note)])
  }
}
