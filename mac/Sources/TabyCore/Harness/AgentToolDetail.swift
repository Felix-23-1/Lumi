// Werkzeug-Schritt eines Agentenlaufs im Verlauf. Steht als JSON in `AgentMessage.detail` (Art `.tool`),
// damit die Verträge gleich bleiben: Name, Ziel, Eingabe (Befehl, Diff, Anfang einer Datei), gekürzte Ausgabe, +/−.
import Foundation

public struct AgentToolDetail: Codable, Equatable, Sendable {
  public var name: String
  /// `tool_use_id` aus stream-json; ordnet das Ergebnis dem Schritt zu.
  public var id: String?
  /// Pfad (relativ zum Lauf), Befehl oder Suchmuster.
  public var target: String?
  /// Befehl (Bash), Diff-Zeilen mit „+ “/„- “ (Edit) oder die ersten Zeilen (Write).
  public var input: String?
  /// Ausgabe des Werkzeugs, höchstens `maxChars`.
  public var output: String?
  public var added: Int
  public var removed: Int
  /// true bis das Ergebnis da ist (Spinner nur, solange auch der Lauf läuft).
  public var running: Bool
  public var failed: Bool

  public init(name: String, id: String? = nil, target: String? = nil, input: String? = nil, output: String? = nil,
              added: Int = 0, removed: Int = 0, running: Bool = true, failed: Bool = false) {
    self.name = name; self.id = id; self.target = target; self.input = input; self.output = output
    self.added = added; self.removed = removed; self.running = running; self.failed = failed
  }

  /// Obergrenze für Eingabe und Ausgabe eines Schritts (Speicher bleibt begrenzt).
  public static let maxChars = 4000
  public static let truncatedMark = "… gekürzt"
  /// Marke in `detail` einer Textnachricht, die gerade noch hereinströmt.
  public static let streamingMarker = "lumi.streaming"

  public var encoded: String {
    guard let data = try? JSONEncoder().encode(self), let s = String(data: data, encoding: .utf8) else { return "" }
    return s
  }

  /// nil für alte Einträge, deren `detail` nur ein Pfad oder Befehl ist.
  public static func decode(_ detail: String?) -> AgentToolDetail? {
    guard let detail, detail.hasPrefix("{"), let data = detail.data(using: .utf8) else { return nil }
    return try? JSONDecoder().decode(AgentToolDetail.self, from: data)
  }

  public static func truncate(_ s: String, limit: Int = maxChars) -> String {
    s.count > limit ? String(s.prefix(limit)) + "\n" + truncatedMark : s
  }

  public static var changingTools: Set<String> { ["Edit", "MultiEdit", "Write", "NotebookEdit"] }

  /// Kurze deutsche Zeile wie in Claude Code: „Liest index.html“, „Ändert style.css (+12 −3)“, „Führt aus: npm test“.
  public var label: String {
    let file = target.map { ($0 as NSString).lastPathComponent }.flatMap { $0.isEmpty ? nil : $0 }
    let t = target ?? ""
    switch name {
    case "Read": return "Liest " + (file ?? "Datei")
    case "Write": return "Schreibt " + (file ?? "Datei")
    case "Edit", "MultiEdit": return "Ändert " + (file ?? "Datei") + (added + removed > 0 ? " (+\(added) −\(removed))" : "")
    case "NotebookEdit": return "Ändert " + (file ?? "Notizbuch")
    case "Bash": return t.isEmpty ? "Führt einen Befehl aus" : "Führt aus: " + t
    case "Grep": return t.isEmpty ? "Sucht" : "Sucht: " + t
    case "Glob": return t.isEmpty ? "Sucht Dateien" : "Sucht Dateien: " + t
    case "WebFetch": return t.isEmpty ? "Öffnet eine Webseite" : "Öffnet " + t
    case "WebSearch": return t.isEmpty ? "Sucht im Web" : "Sucht im Web: " + t
    case "Task", "Agent": return t.isEmpty ? "Startet einen Unteragenten" : "Unteragent: " + t
    case "TodoWrite": return "Aktualisiert die Aufgabenliste"
    default: return t.isEmpty ? name : name + ": " + t
    }
  }
}

/// Einfacher Zeilen-Diff (gemeinsamer Anfang/Ende, dazwischen LCS) für die +/−-Anzeige.
public enum AgentLineDiff {
  public struct Result: Equatable, Sendable {
    /// „- alt“ / „+ neu“ / „  gleich“; gemeinsamer Anfang und gemeinsames Ende fallen weg.
    public var lines: [String]
    public var added: Int
    public var removed: Int
  }

  /// Oberhalb dieser Zellenzahl kein LCS: alles Alte gilt als entfernt, alles Neue als hinzugefügt.
  static let maxCells = 40_000

  public static func diff(_ old: String, _ new: String) -> Result {
    let a = split(old), b = split(new)
    var lo = 0
    while lo < a.count, lo < b.count, a[lo] == b[lo] { lo += 1 }
    var ha = a.count, hb = b.count
    while ha > lo, hb > lo, a[ha - 1] == b[hb - 1] { ha -= 1; hb -= 1 }
    let x = Array(a[lo..<ha]), y = Array(b[lo..<hb])
    var lines: [String] = []
    if x.count * y.count > maxCells || x.isEmpty || y.isEmpty {
      // shortcut: ohne LCS bei sehr großen Änderungen, dann zählt jede Zeile; reicht für die Übersicht.
      lines = x.map { "- " + $0 } + y.map { "+ " + $0 }
    } else {
      var t = Array(repeating: Array(repeating: 0, count: y.count + 1), count: x.count + 1)
      for i in stride(from: x.count - 1, through: 0, by: -1) {
        for j in stride(from: y.count - 1, through: 0, by: -1) {
          t[i][j] = x[i] == y[j] ? t[i + 1][j + 1] + 1 : max(t[i + 1][j], t[i][j + 1])
        }
      }
      var i = 0, j = 0
      while i < x.count || j < y.count {
        if i < x.count, j < y.count, x[i] == y[j] { lines.append("  " + x[i]); i += 1; j += 1 }
        // Entfernte Zeilen vor den hinzugefügten, wie in einem Unified Diff.
        else if i < x.count, j == y.count || t[i + 1][j] >= t[i][j + 1] { lines.append("- " + x[i]); i += 1 }
        else { lines.append("+ " + y[j]); j += 1 }
      }
    }
    return Result(lines: lines, added: lines.filter { $0.hasPrefix("+ ") }.count, removed: lines.filter { $0.hasPrefix("- ") }.count)
  }

  static func split(_ s: String) -> [String] {
    s.isEmpty ? [] : s.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
  }

  /// Zeilen von `content` (Write: neue Datei, alles zählt als hinzugefügt).
  public static func lineCount(_ s: String) -> Int {
    var lines = split(s)
    if lines.last == "" { lines.removeLast() }
    return lines.count
  }
}
