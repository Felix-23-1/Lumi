// Vorschau je Chat für die zweite Zeile der Verlaufsleiste (Plan X): letzter Satz, einzeilig, Markdown entfernt, Fremdtext entschärft.
import Foundation

public enum ChatPreview {
  public static let maxChars = 80

  /// Vorschau aus den neuesten Nachrichten (neueste zuerst): erste Nutzer-/Lumi-Nachricht mit Text, Werkzeugzeilen zählen nicht.
  public static func make(newestFirst messages: [ChatMessage]) -> String {
    for m in messages {
      guard let text = text(of: m) else { continue }
      let line = clean(text)
      if !line.isEmpty { return line }
    }
    return ""
  }

  /// Satz der Nachricht: Nutzer, Lumi, Hermes (Antwort aus dem Werkzeug-Ergebnis); „/hermes“ und „/lumi“ vorn fallen weg, Aufrufe und andere Werkzeug-Ergebnisse zählen nicht.
  static func text(of m: ChatMessage) -> String? {
    switch m.role {
    case .user:
      let t = m.content ?? ""
      return HermesChatRules.hermesTask(t) ?? HermesChatRules.lumiText(t) ?? t
    case .assistant: return m.content
    case .tool:
      guard m.name == "ask_hermes", let json = JSONValue.parse(ForeignContent.unwrap(m.content ?? "")) else { return nil }
      return json["untrusted_content"]?.stringValue
    case .system: return nil
    }
  }

  /// Einzeilig, ohne Markdown-Zeichen, Fremdtext-Marker und unsichtbare Steuerzeichen; höchstens `maxChars` Zeichen.
  public static func clean(_ raw: String) -> String {
    var text = ForeignContent.unwrap(raw)
      .replacingOccurrences(of: ForeignContent.open, with: " ")
      .replacingOccurrences(of: ForeignContent.close, with: " ")
    // [Text](url) → Text, Bilder und Links ohne die Adresse.
    text = text.replacingOccurrences(of: #"!?\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
    // Code-Zäune und Zeilenanfänge (#, >, -, 1.) fallen weg.
    text = text.replacingOccurrences(of: #"(?m)^\s*(```\w*|#{1,6}\s|>\s?|[-*+]\s|\d+[.)]\s)"#, with: "", options: .regularExpression)
    let scalars = text.unicodeScalars.map { s -> String in
      if s.properties.generalCategory == .control || s.properties.generalCategory == .format { return s == "\n" || s == "\t" ? " " : "" }
      if "*_`#~|<>[]".unicodeScalars.contains(s) { return "" }
      return String(s)
    }.joined()
    let flat = scalars.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
    guard flat.count > maxChars else { return flat }
    return String(flat.prefix(maxChars - 1)).trimmingCharacters(in: .whitespaces) + "…"
  }
}
