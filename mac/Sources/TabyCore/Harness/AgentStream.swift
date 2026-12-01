// Liest die Zeilen von `claude -p --output-format stream-json` und macht daraus kurze Schritte und das Ergebnis.
import Foundation

public enum AgentStreamEvent: Equatable, Sendable {
  case step(String)
  case result(String, isError: Bool)
  /// Ganzer Text des Agenten (für den Verlauf).
  case text(String)
  /// Werkzeugaufruf mit Eingabe (Befehl, Diff, Dateianfang); `target` = Pfad, Befehl (gekürzt) oder Suchmuster.
  case tool(AgentToolDetail)
  /// Textstück aus `--include-partial-messages` (strömt live in den Verlauf).
  case delta(String)
  /// Ausgabe eines Werkzeugs (`tool_result`), schon gekürzt.
  case toolResult(id: String, output: String, isError: Bool)
  /// Sitzung von Claude Code (`--resume`).
  case session(String)
  /// Datei, die Edit/Write/NotebookEdit ändert.
  case changed(String)
}

public enum AgentStream {
  static let maxStepChars = 140
  static let maxCommandChars = 80
  static let maxTextChars = 4000
  static let changingTools = AgentToolDetail.changingTools
  /// Höchstens so viele Zeilen vom Anfang einer neu geschriebenen Datei.
  static let writePreviewLines = 40
  /// Eingabefelder eines Werkzeugs, die als Kurzbeschreibung taugen (in dieser Reihenfolge).
  static let summaryKeys = ["command", "file_path", "path", "pattern", "url", "description"]

  /// Ersetzt Steuer- (außer \n, \t) und Bidi-Zeichen aus der Agenten-Ausgabe durch „�“.
  static func sanitize(_ s: String) -> String {
    let bidi: Set<UInt32> = [0x202A, 0x202B, 0x202C, 0x202D, 0x202E, 0x2066, 0x2067, 0x2068, 0x2069, 0x200E, 0x200F]
    guard s.unicodeScalars.contains(where: { ($0.properties.generalCategory == .control && $0 != "\n" && $0 != "\t") || bidi.contains($0.value) }) else { return s }
    var out = String.UnicodeScalarView()
    for u in s.unicodeScalars {
      let bad = (u.properties.generalCategory == .control && u != "\n" && u != "\t") || bidi.contains(u.value)
      out.append(bad ? "\u{FFFD}" : u)
    }
    return String(out)
  }

  public static func parse(_ line: String) -> [AgentStreamEvent] {
    parseRaw(line).map { event -> AgentStreamEvent in
      switch event {
      case .step(let t): return .step(sanitize(t))
      case .result(let t, let e): return .result(sanitize(t), isError: e)
      case .text(let t): return .text(sanitize(t))
      case .tool(var d):
        d.name = sanitize(d.name); d.target = d.target.map(sanitize); d.input = d.input.map(sanitize)
        return .tool(d)
      case .delta(let t): return .delta(sanitize(t))
      case .toolResult(let id, let o, let e): return .toolResult(id: id, output: sanitize(o), isError: e)
      case .changed(let p): return .changed(sanitize(p))
      case .session: return event
      }
    }
  }

  private static func parseRaw(_ line: String) -> [AgentStreamEvent] {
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
          let detail = toolDetail(part)
          events.append(.tool(detail))
          if changingTools.contains(detail.name), let path = detail.target, !path.isEmpty { events.append(.changed(path)) }
        default: break
        }
      }
      return events
    case "stream_event":
      // Nur Text; Werkzeug-Eingaben kommen vollständig mit der fertigen assistant-Nachricht.
      let ev = json["event"]
      guard ev?["type"]?.stringValue == "content_block_delta", ev?["delta"]?["type"]?.stringValue == "text_delta",
            let t = ev?["delta"]?["text"]?.stringValue, !t.isEmpty else { return [] }
      return [.delta(t)]
    case "user":
      var events: [AgentStreamEvent] = []
      for part in json["message"]?["content"]?.arrayValue ?? [] where part["type"]?.stringValue == "tool_result" {
        guard let id = part["tool_use_id"]?.stringValue else { continue }
        let raw = part["content"]?.stringValue
          ?? (part["content"]?.arrayValue ?? []).compactMap { $0["text"]?.stringValue }.joined(separator: "\n")
        events.append(.toolResult(id: id, output: AgentToolDetail.truncate(raw.trimmingCharacters(in: .whitespacesAndNewlines)),
                                  isError: part["is_error"]?.boolValue == true))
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
      return []
    default:
      return []
    }
  }

  /// Name, Ziel und Eingabe eines `tool_use`-Blocks; Edit/MultiEdit/Write mit Zeilen-Diff und +/−.
  static func toolDetail(_ part: JSONValue) -> AgentToolDetail {
    let name = part["name"]?.stringValue ?? "Werkzeug"
    let input = part["input"]
    var d = AgentToolDetail(name: name, id: part["id"]?.stringValue)
    let path = input?["file_path"]?.stringValue ?? input?["notebook_path"]?.stringValue
    d.target = path
    if d.target == nil, let c = input?["command"]?.stringValue, let first = firstLine(c) {
      d.target = first.count > maxCommandChars ? String(first.prefix(maxCommandChars - 1)) + "…" : first
      d.input = AgentToolDetail.truncate(c)
    }
    if d.target == nil {
      d.target = (input?["pattern"]?.stringValue ?? input?["url"]?.stringValue ?? input?["query"]?.stringValue
                  ?? input?["description"]?.stringValue).flatMap(firstLine).map(clip)
    }
    switch name {
    case "Edit", "MultiEdit":
      let pairs: [(String, String)] = name == "Edit"
        ? [(input?["old_string"]?.stringValue ?? "", input?["new_string"]?.stringValue ?? "")]
        : (input?["edits"]?.arrayValue ?? []).map { ($0["old_string"]?.stringValue ?? "", $0["new_string"]?.stringValue ?? "") }
      var lines: [String] = []
      for (old, new) in pairs where !(old.isEmpty && new.isEmpty) {
        let r = AgentLineDiff.diff(old, new)
        d.added += r.added; d.removed += r.removed
        if !lines.isEmpty { lines.append("  …") }
        lines += r.lines
      }
      if !lines.isEmpty { d.input = AgentToolDetail.truncate(lines.joined(separator: "\n")) }
    case "Write":
      let content = input?["content"]?.stringValue ?? ""
      d.added = AgentLineDiff.lineCount(content)
      let head = AgentLineDiff.split(content).prefix(writePreviewLines).map { "+ " + $0 }
      if !head.isEmpty { d.input = AgentToolDetail.truncate(head.joined(separator: "\n")) }
    default: break
    }
    return d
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
