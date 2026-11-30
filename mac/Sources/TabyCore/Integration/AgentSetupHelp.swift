// Hilfetexte für den Agenten-Start: was fehlt und wie man es behebt. Wird im Agenten-Reiter als Fehlertext gezeigt.
import Foundation

public enum AgentSetupHelp {
  public static let notFound = """
    Claude Code wurde nicht gefunden. So geht es: Claude-App installieren (claude.ai/download), dann in der App einmal den Reiter „Code“ öffnen. Lumi findet Claude Code danach von selbst.
    """

  public static let loginNeeded = """
    Claude Code ist nicht angemeldet. Tippe auf „Bei Claude anmelden …“: Das Terminal öffnet die Anmeldung im leeren Ordner „anmeldung“ in ~/Lumi Agenten. Fragt Claude, ob du dem Ordner vertraust, sag Ja. Dann meldest du dich im Browser mit deinem Claude-Abo an und tippst danach im Terminal /exit. Das ist nur einmal nötig.
    """

  /// Inhalt der .command-Datei, die das Terminal mit der Anmeldung öffnet. Pfade in einfachen Anführungszeichen (sicher gequotet).
  /// Startet in `workDir` (leerer Ordner im Lumi-Ordner), damit Claude nie nach Vertrauen für den Benutzerordner fragt.
  public static func loginScript(claudePath: String, workDir: String) -> String {
    func q(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
    return "#!/bin/zsh\nclear\ncd \(q(workDir)) || exit 1\n"
      + "echo 'Anmeldung bei Claude für Lumi. Fragt Claude nach Vertrauen für diesen leeren Ordner: Ja. Danach /exit eingeben.'\n"
      + "\(q(claudePath)) /login\n"
  }

  /// Schreibt die Anmelde-Datei (0700) in `folder`, legt `workDir` an und gibt den Pfad der Datei zurück; nil, wenn Claude Code fehlt.
  public static func writeLoginScript(folder: URL, workDir: String = AgentWorkspace.live.loginFolder,
                                      locate: (() -> String?)? = nil) -> URL? {
    guard let claude = locate.map({ $0() }) ?? HarnessLocator.claudePath() else { return nil }
    let url = folder.appendingPathComponent("Claude-Anmeldung.command")
    do {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try FileManager.default.createDirectory(atPath: workDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
      try loginScript(claudePath: claude, workDir: workDir).write(to: url, atomically: true, encoding: .utf8)
      try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
      return url
    } catch { return nil }
  }

  /// Ordnet einen Fehlertext des Agenten einer Hilfe zu; nil = keine passende Hilfe.
  public static func hint(for message: String) -> String? {
    let m = message.lowercased()
    if m.contains("please run /login") || m.contains("invalid api key") || m.contains("not logged in")
      || m.contains("nicht angemeldet") || m.contains("/login") { return loginNeeded }
    return nil
  }
}
