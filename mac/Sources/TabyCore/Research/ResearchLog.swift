// Protokoll je Anfrage: eine Datei `<id>.jsonl` mit einer JSON-Zeile je Ereignis (Anfrage, Rückfragen,
// Modell-Antworten, Werkzeug-Aufrufe und -Ergebnisse, Kosten, Ende). Ohne Datenbank, mit jedem Editor lesbar.
// Schlüssel und Zugangsdaten kommen hier nie hinein.
import Foundation

public final class ResearchRunLog: @unchecked Sendable {
  public let id: String
  public let url: URL
  private let clock: Clock
  private let lock = NSLock()

  /// Neue Datei im Ordner `runs`. `id` = Zeitstempel plus Zufallsteil.
  public init(directory: URL, clock: Clock) {
    self.clock = clock
    let stamp = LocalTime.format(clock.now()).replacingOccurrences(of: ":", with: "").replacingOccurrences(of: "T", with: "-")
    let suffix = String(UUID().uuidString.prefix(4)).lowercased()
    self.id = "\(stamp)-\(suffix)"
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    self.url = directory.appendingPathComponent("\(id).jsonl")
    // Alte Protokolle aufräumen (neueste 99 + dieses = 100); Namen beginnen mit dem Zeitstempel.
    let old = ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).filter { $0.hasSuffix(".jsonl") }.sorted()
    for name in old.dropLast(99) { try? FileManager.default.removeItem(at: directory.appendingPathComponent(name)) }
    // Anfragen können Privates enthalten: nur der Nutzer darf die Datei lesen.
    FileManager.default.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600])
  }

  /// Hängt eine Zeile an. Fehler beim Schreiben bleiben still (das Protokoll darf die Recherche nie stoppen).
  public func append(_ kind: String, _ fields: [String: JSONValue] = [:]) {
    var object = fields
    object["t"] = .string(LocalTime.format(clock.now()))
    object["kind"] = .string(kind)
    let line = JSONValue.object(object).jsonString() + "\n"
    lock.lock(); defer { lock.unlock() }
    if let handle = try? FileHandle(forWritingTo: url) {
      defer { try? handle.close() }
      _ = try? handle.seekToEnd()
      try? handle.write(contentsOf: Data(line.utf8))
    } else {
      try? Data(line.utf8).write(to: url, options: .atomic)
    }
  }

  /// Alle Zeilen der Datei als Objekte (für Prüfungen und Auswertung).
  public static func read(_ url: URL) -> [JSONValue] {
    guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
    return text.split(separator: "\n").compactMap { JSONValue.parse(String($0)) }
  }
}
