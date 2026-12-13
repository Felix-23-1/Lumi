// Brücke Aufgabe ↔ Agentenlauf, rein und prüfbar: Auftrag aus der Aufgabe, Ergebnis-Block in den Notizen.
import Foundation

public enum TaskAgentRules {
  public static let header = "— Agent-Ergebnis"
  public static let linkPrefix = "Lauf: lumi://agent/"
  static let maxSummary = 600
  static let blockPattern = #"(?:\n\n)?— Agent-Ergebnis \([^)\n]*\) —\n[\s\S]*?\nLauf: lumi://agent/[0-9A-Za-z-]+"#

  /// Auftrag: Titel, darunter die eigenen Notizen (frühere Agent-Ergebnisse gehören nicht dazu).
  public static func prompt(title: String, notes: String?) -> String {
    let own = removeBlocks(notes ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let text = own.isEmpty ? title : title + "\n\n" + own
    return String(text.prefix(HarnessRules.maxPromptChars))
  }

  /// Zusammenfassung des Laufs: Ergebnis, sonst der letzte Text des Agenten; leer = nil.
  public static func summary(_ run: AgentRun) -> String? {
    let raw = run.result ?? run.messages.last { $0.kind == .text }?.text ?? ""
    let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    return t.isEmpty ? nil : String(t.prefix(maxSummary))
  }

  static func blocks(in notes: String) -> [Range<String.Index>] {
    var out: [Range<String.Index>] = []
    var from = notes.startIndex
    while let r = notes.range(of: blockPattern, options: .regularExpression, range: from..<notes.endIndex) { out.append(r); from = r.upperBound }
    return out
  }

  static func removeBlocks(_ notes: String, matching id: String? = nil) -> String {
    var s = notes
    for r in blocks(in: notes).reversed() where id == nil || notes[r].hasSuffix(linkPrefix + id!) { s.removeSubrange(r) }
    return s
  }

  /// Hängt den Ergebnis-Block an die Notizen; ein früherer Block desselben Laufs (Fortsetzung) wird ersetzt.
  public static func attach(to notes: String?, runId: String, summary: String, at time: String) -> String {
    let base = removeBlocks(notes ?? "", matching: runId).trimmingCharacters(in: .whitespacesAndNewlines)
    let block = "\(header) (\(time.replacingOccurrences(of: "T", with: " "))) —\n\(summary)\n\(linkPrefix)\(runId)"
    return base.isEmpty ? block : base + "\n\n" + block
  }
}
