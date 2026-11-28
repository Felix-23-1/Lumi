// Regeln für den Agentenstart: was als Auftrag und als Arbeitsordner zulässig ist (rein, prüfbar).
import Foundation

public enum HarnessRules {
  public static let maxPromptChars = 4000
  /// Systemordner, in denen ein Agent nichts zu suchen hat (Treffer gilt auch für alles darunter).
  static let systemPrefixes = ["/System", "/usr", "/bin", "/sbin", "/etc", "/private", "/Library", "/Applications", "/cores", "/dev"]
  /// Nur genau dieser Pfad ist verboten (darunter liegen z. B. externe Platten und Projekte).
  static let exactDenied = ["/", "/Volumes", "/Users"]

  public static func promptProblem(_ prompt: String) -> String? {
    let t = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
    if t.isEmpty { return "Beschreibe kurz, was der Agent tun soll." }
    if t.count > maxPromptChars { return "Der Auftrag ist zu lang (höchstens \(maxPromptChars) Zeichen)." }
    return nil
  }

  /// `path` ist schon standardisiert (ohne `..`, Verknüpfungen aufgelöst).
  public static func directoryProblem(_ path: String, home: String, isFolder: (String) -> Bool) -> String? {
    if exactDenied.contains(path) || path == home {
      return "Wähle einen Projektordner, nicht den ganzen Rechner oder den Benutzerordner."
    }
    if systemPrefixes.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) {
      return "In Systemordnern startet Lumi keinen Agenten."
    }
    if !isFolder(path) { return "Den Ordner gibt es nicht." }
    return nil
  }
}
