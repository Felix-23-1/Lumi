// Liest die Zeilen von `claude -p --output-format stream-json` und macht daraus kurze Schritte und das Ergebnis.
import Foundation

public enum AgentStreamEvent: Equatable, Sendable {
  case step(String)
  case result(String, isError: Bool)
}

public enum AgentStream {
  static let maxStepChars = 140
  /// Eingabefelder eines Werkzeugs, die als Kurzbeschreibung taugen (in dieser Reihenfolge).
  static let summaryKeys = ["command", "file_path", "path", "pattern", "url", "description"]

  public static func parse(_ line: String) -> [AgentStreamEvent] {
    guard let json = JSONValue.parse(line), let type = json["type"]?.stringValue else { return [] }
    switch type {
    case "assistant":
      var events: [AgentStreamEvent] = []
      for part in json["message"]?["content"]?.arrayValue ?? [] {
        switch part["type"]?.stringValue {
        case "text":
          if let t = part["text"]?.stringValue, let first = firstLine(t) { events.append(.step(clip(first))) }
        case "tool_use":
          events.append(.step(clip(toolSummary(part))))
        default: break
        }
      }
      return events
    case "result":
      let text = json["result"]?.stringValue ?? ""
      let failed = json["is_error"]?.boolValue == true || (json["subtype"]?.stringValue ?? "success") != "success"
      return [.result(text.trimmingCharacters(in: .whitespacesAndNewlines), isError: failed)]
    default:
      return []
    }
  }

  static func toolSummary(_ part: JSONValue) -> String {
    let name = part["name"]?.stringValue ?? "Werkzeug"
    let input = part["input"]
    for key in summaryKeys {
      if let v = input?[key]?.stringValue, let first = firstLine(v) { return "\(name): \(first)" }
    }
    return name
  }

  static func firstLine(_ text: String) -> String? {
    let line = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
    return line
  }

  static func clip(_ s: String) -> String {
    s.count > maxStepChars ? String(s.prefix(maxStepChars - 1)) + "…" : s
  }
}
