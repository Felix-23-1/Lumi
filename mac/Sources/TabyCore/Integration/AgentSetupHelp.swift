// Hilfetexte für den Agenten-Start: was fehlt und wie man es behebt. Wird im Agenten-Reiter als Fehlertext gezeigt.
import Foundation

public enum AgentSetupHelp {
  public static let notFound = """
    Claude Code wurde nicht gefunden. So geht es: Claude-App installieren (claude.ai/download), dann in der App einmal den Reiter „Code“ öffnen. Lumi findet Claude Code danach von selbst.
    """

  public static let loginNeeded = """
    Claude Code ist nicht angemeldet. Im Terminal einmal ausführen:
    claude /login
    Mit deinem Claude-Abo anmelden. Danach geht es dauerhaft.
    """

  /// Ordnet einen Fehlertext des Agenten einer Hilfe zu; nil = keine passende Hilfe.
  public static func hint(for message: String) -> String? {
    let m = message.lowercased()
    if m.contains("please run /login") || m.contains("invalid api key") || m.contains("not logged in")
      || m.contains("nicht angemeldet") || m.contains("/login") { return loginNeeded }
    return nil
  }
}
