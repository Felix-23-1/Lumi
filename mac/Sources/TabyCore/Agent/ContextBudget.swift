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

  /// Wert des obersten Schlüssels `ok` eines Werkzeug-Ergebnisses (fremd verpackt oder nicht). Wie `JSONValue.parse(...)["ok"] == true`,
  /// aber ohne den Baum zu bauen: ein einziger Durchlauf über die Bytes (Strings mit Escapes, Klammern, nur Leerraum nach dem Ende).
  /// Abgeschnittenes oder unausgewogenes JSON ergibt false, genau wie ein gescheiterter Parse. Nicht geprüft werden Zahlen und
  /// Literale außerhalb von `ok` (Lumis eigene Ergebnisse sind gültiges JSON).
  static func isOk(_ result: String?) -> Bool {
    guard let result else { return false }
    var text = ForeignContent.unwrap(result)
    return text.withUTF8 { topLevelOk($0) }
  }

  static func topLevelOk(_ b: UnsafeBufferPointer<UInt8>) -> Bool {
    let n = b.count
    var i = 0
    func skipSpace() { while i < n, b[i] == 0x20 || b[i] == 0x0A || b[i] == 0x0D || b[i] == 0x09 { i += 1 } }
    skipSpace()
    guard i < n, b[i] == UInt8(ascii: "{") else { return false }
    var stack: [UInt8] = []
    var previous: UInt8 = 0  // letztes Zeichen außerhalb von Strings und Leerraum
    var ok = false, seen = false  // bei doppeltem Schlüssel gilt der erste, wie im Baum
    while i < n {
      let c = b[i]
      switch c {
      case UInt8(ascii: "\""):
        let start = i + 1
        i += 1
        var escaped = false
        while i < n, b[i] != UInt8(ascii: "\"") {
          if b[i] == UInt8(ascii: "\\") { escaped = true; i += 1 }
          i += 1
        }
        guard i < n else { return false }  // String nicht beendet
        let isKey = stack.count == 1 && (previous == UInt8(ascii: "{") || previous == UInt8(ascii: ","))
        let key = b[start..<i]
        i += 1
        previous = UInt8(ascii: "\"")
        if isKey, !escaped, key.elementsEqual("ok".utf8) {
          skipSpace()
          guard i < n, b[i] == UInt8(ascii: ":") else { return false }
          i += 1
          skipSpace()
          if !seen { ok = literal("true", at: i, in: b); seen = true }
          previous = UInt8(ascii: ":")
        }
        continue
      case UInt8(ascii: "{"), UInt8(ascii: "["): stack.append(c)
      case UInt8(ascii: "}"):
        guard stack.last == UInt8(ascii: "{") else { return false }
        stack.removeLast()
      case UInt8(ascii: "]"):
        guard stack.last == UInt8(ascii: "[") else { return false }
        stack.removeLast()
      case 0x20, 0x0A, 0x0D, 0x09:
        i += 1
        continue
      default: break
      }
      previous = c
      i += 1
      if stack.isEmpty {  // oberstes Objekt zu Ende: danach nur noch Leerraum
        skipSpace()
        return i == n && ok
      }
    }
    return false
  }

  /// `word` steht ab `at` und ist nicht Teil eines längeren Wortes.
  private static func literal(_ word: StaticString, at: Int, in b: UnsafeBufferPointer<UInt8>) -> Bool {
    let w = word.utf8CodeUnitCount
    guard at + w <= b.count else { return false }
    for k in 0..<w where b[at + k] != word.utf8Start[k] { return false }
    guard at + w < b.count else { return true }
    let next = b[at + w]
    return !(next >= 0x30 && next <= 0x39 || next >= 0x41 && next <= 0x5A || next >= 0x61 && next <= 0x7A)
  }
}
