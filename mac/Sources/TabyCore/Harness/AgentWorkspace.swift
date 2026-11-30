// Der einzige Ordner, in dem Agenten arbeiten: `~/Lumi Agenten`. Lumi legt ihn an; Projekte sind seine Unterordner.
import Foundation

public struct AgentWorkspace: Sendable, Equatable {
  public static let folderName = "Lumi Agenten"
  public static let refusal = "Agenten arbeiten nur im Lumi-Ordner ~/Lumi Agenten. Lege dort einen Projektordner an."
  /// Leerer Ordner für die Anmeldung: Claude Code fragt beim Start nach Vertrauen für den aktuellen Ordner.
  public static let loginFolderName = "anmeldung"

  public let root: String
  public init(root: String) { self.root = root }
  public static var live: AgentWorkspace { AgentWorkspace(root: NSHomeDirectory() + "/" + folderName) }

  static func resolve(_ path: String) -> String { URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path }

  /// Wurzel mit aufgelösten Verknüpfungen (so vergleicht und startet Lumi).
  public var path: String { Self.resolve(root) }
  public var loginFolder: String { root + "/" + Self.loginFolderName }

  /// Legt den Ordner an (nur für den Nutzer, 0700) und gibt den aufgelösten Pfad zurück.
  @discardableResult public func ensure() throws -> String {
    if !FileManager.default.fileExists(atPath: root) {
      try FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }
    return path
  }

  /// Wurzel oder etwas darunter, nach dem Auflösen von `..` und Verknüpfungen.
  public func contains(_ candidate: String) -> Bool {
    let r = path, p = Self.resolve(candidate)
    return p == r || p.hasPrefix(r + "/")
  }

  /// Namen der direkten Unterordner (ohne versteckte, den Anmeldeordner und Verknüpfungen nach draußen), sortiert.
  public func projects() -> [String] {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []
    return names.filter { name in
      var isDir: ObjCBool = false
      return !name.hasPrefix(".") && name != Self.loginFolderName
        && FileManager.default.fileExists(atPath: root + "/" + name, isDirectory: &isDir) && isDir.boolValue
        && contains(root + "/" + name)  // Verknüpfungen nach draußen sind keine Projekte
    }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
  }

  /// nil = Name taugt für einen neuen Projektordner.
  public func projectNameProblem(_ raw: String) -> String? {
    let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if name.isEmpty { return "Gib dem Projektordner einen Namen." }
    if name.contains("/") || name.contains(":") { return "Der Name darf kein „/“ oder „:“ enthalten." }
    if name.hasPrefix(".") { return "Der Name darf nicht mit einem Punkt beginnen." }
    if FileManager.default.fileExists(atPath: root + "/" + name) { return "Diesen Ordner gibt es schon." }
    return nil
  }

  /// Legt `~/Lumi Agenten/<name>` an und gibt den Pfad zurück.
  public func createProject(_ raw: String) throws -> String {
    if let problem = projectNameProblem(raw) { throw ProjectProblem(message: problem) }
    try ensure()
    let dir = root + "/" + raw.trimmingCharacters(in: .whitespacesAndNewlines)
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: false)
    return dir
  }

  public struct ProjectProblem: Error, Equatable { public var message: String }
}
