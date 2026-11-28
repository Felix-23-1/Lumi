// Liest die Zeilen von `claude -p --output-format stream-json` und macht daraus kurze Schritte und das Ergebnis.
import Foundation

public enum AgentStreamEvent: Equatable, Sendable {
  case step(String)
  case result(String, isError: Bool)
  /// Ganzer Text des Agenten (für den Verlauf).
  case text(String)
  /// Werkzeugaufruf; `target` = Pfad, Befehl (gekürzt) oder Suchmuster.
  case tool(name: String, target: String?)
  /// Sitzung von Claude Code (`--resume`).
  case session(String)
  /// Datei, die Edit/Write/NotebookEdit ändert.
  case changed(String)
}

public enum AgentStream {
  static let maxStepChars = 140
  static let maxCommandChars = 80
  static let maxTextChars = 4000
  static let changingTools: Set<String> = ["Edit", "Write", "NotebookEdit"]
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
          if let t = part["text"]?.stringValue, let first = firstLine(t) {
            events.append(.step(clip(first)))
            events.append(.text(String(t.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxTextChars))))
          }
        case "tool_use":
          events.append(.step(clip(toolSummary(part))))
          let name = part["name"]?.stringValue ?? "Werkzeug"
          let input = part["input"]
          let path = input?["file_path"]?.stringValue ?? input?["notebook_path"]?.stringValue
          var target = path
          if target == nil, let c = input?["command"]?.stringValue, let first = firstLine(c) {
            target = first.count > maxCommandChars ? String(first.prefix(maxCommandChars - 1)) + "…" : first
          }
          if target == nil { target = input?["pattern"]?.stringValue.flatMap(firstLine) }
          events.append(.tool(name: name, target: target))
          if changingTools.contains(name), let path, !path.isEmpty { events.append(.changed(path)) }
        default: break
        }
      }
      return events
    case "result":
      let text = json["result"]?.stringValue ?? ""
      let failed = json["is_error"]?.boolValue == true || (json["subtype"]?.stringValue ?? "success") != "success"
      var out: [AgentStreamEvent] = []
      if let sid = json["session_id"]?.stringValue, !sid.isEmpty { out.append(.session(sid)) }
      out.append(.result(text.trimmingCharacters(in: .whitespacesAndNewlines), isError: failed))
      return out
    case "system":
      if json["subtype"]?.stringValue == "init", let sid = json["session_id"]?.stringValue, !sid.isEmpty { return [.session(sid)] }
      return []    default:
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
