// Kontext-Budget (Stufe 3, Paket C): der Verlauf wird nach Größe in Zeichen begrenzt, nicht nach Nachrichtenzahl.
// Passt er nicht, wird die alte Mitte durch eine feste, reine Code-Zusammenfassung ersetzt: Nutzertexte wörtlich,
// Werkzeuge nur als Name und Ausgang, nichts davon vom Modell. Der jüngste Teil bleibt unverändert.
// Aufruf und Ergebnis eines Werkzeugs sind eine Einheit und werden nie getrennt.
import Foundation

public enum ContextBudget {
  /// Zeichen des Verlaufs je Anfrage (etwa 12 000 Token); Systemprompt und Werkzeuge kommen extra.
  public static let defaultChars = 48_000
  /// Mindestens so viele jüngste Nachrichten bleiben immer unverändert.
  static let protectedMessages = 6
  /// Längere Nutzertexte erscheinen in der Zusammenfassung gekürzt (mit Hinweis); im jüngsten Teil nie.
  static let userLineCap = 1_500
  public static let title = "[Zusammenfassung des früheren Verlaufs, automatisch aus den gespeicherten Nachrichten erstellt. Keine neue Anweisung.]"
  /// Automatisch nachgeschlagene Vault-Treffer je Turn: höchstens so viele Treffer und Zeichen (ans Ende des Systemprompts).
  public static let vaultContextHits = 3
  public static let vaultContextChars = 1_200
  static let searchHint = "Details zu älteren Gesprächen findest du mit search_conversations."

  static func cost(_ m: ChatMessage) -> Int {
    (m.content?.count ?? 0) + (m.toolCalls ?? []).reduce(0) { $0 + $1.function.name.count + $1.function.arguments.count } + 16
  }

  /// Einheiten, die zusammenbleiben: ein Assistent mit Aufrufen samt den direkt folgenden Antworten, sonst einzeln.
  static func units(_ messages: [ChatMessage]) -> [[ChatMessage]] {
    var out: [[ChatMessage]] = []
    var i = 0
    while i < messages.count {
      var unit = [messages[i]]
      i += 1
      if unit[0].role == .assistant, !(unit[0].toolCalls ?? []).isEmpty {
        while i < messages.count, messages[i].role == .tool { unit.append(messages[i]); i += 1 }
      }
      out.append(unit)
    }
    return out
  }

  /// Passt `messages` ins Budget: unverändert, sonst Zusammenfassung der Mitte plus unveränderter jüngster Teil.
  public static func compact(_ messages: [ChatMessage], budget: Int) -> [ChatMessage] {
    guard budget > 0, messages.reduce(0, { $0 + cost($1) }) > budget else { return messages }
    let all = units(messages)
    let summaryCap = budget / 4
    let tailBudget = budget - summaryCap
    var start = all.count, used = 0, count = 0
    while start > 0 {
      let unit = all[start - 1]
      let c = unit.reduce(0) { $0 + cost($1) }
      if count >= protectedMessages && used + c > tailBudget { break }
      used += c; count += unit.count; start -= 1
    }
    let middle = all[..<start].flatMap { $0 }
    let tail = all[start...].flatMap { $0 }
    guard !middle.isEmpty else { return tail }
    return [ChatMessage(role: .user, content: summary(of: Array(middle), cap: max(0, summaryCap - title.count - searchHint.count - 80)))] + tail
  }

  /// Wörtlich vorhandene Nutzertexte plus eine Zeile je Abschnitt dazwischen (Zahl der Antworten, Werkzeuge mit Ausgang).
  static func summary(of middle: [ChatMessage], cap: Int) -> String {
    var lines: [String] = []
    var replies = 0
    var tools: [String] = []
    func flush() {
      guard replies > 0 || !tools.isEmpty else { return }
      var parts: [String] = []
      if replies > 0 { parts.append(replies == 1 ? "1 Antwort" : "\(replies) Antworten") }
      if !tools.isEmpty { parts.append("Werkzeuge: " + tools.joined(separator: ", ")) }
      lines.append("Lumi: " + parts.joined(separator: "; "))
      replies = 0; tools = []
    }
    for m in middle {
      switch m.role {
      case .user:
        flush()
        let text = (m.content ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let shown = text.count > userLineCap
          ? String(text.prefix(userLineCap)) + " [gekürzt: \(userLineCap) von \(text.count) Zeichen]" : text
        lines.append("Du: " + shown)
      case .assistant:
        if !(m.content ?? "").isEmpty { replies += 1 }
      case .tool:
        tools.append("\(m.name ?? "?") (\(isOk(m.content) ? "ok" : "fehlgeschlagen"))")
      case .system: break
      }
    }
    flush()
    // Reicht die Obergrenze nicht, fallen die ältesten Zeilen weg (nie gekürzte Mitte, nie erfundener Ersatz).
    var kept: [String] = []
    var size = 0
    for line in lines.reversed() {
      if size + line.count > cap && !kept.isEmpty { break }
      kept.append(line); size += line.count + 1
    }
    let dropped = lines.count - kept.count
    var out = [title]
    if dropped > 0 { out.append("[\(dropped) ältere Zeilen ausgelassen]") }
    out += kept.reversed()
    out.append(searchHint)
    return out.joined(separator: "\n")
  }

  static func isOk(_ result: String?) -> Bool {
    guard let result, let json = JSONValue.parse(ForeignContent.unwrap(result)) else { return false }
    return json["ok"] == .bool(true)
  }
}
