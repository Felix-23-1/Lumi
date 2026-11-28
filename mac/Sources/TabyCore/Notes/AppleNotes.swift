// Apple Notizen über osascript (JXA), nach dem Vorbild von AppleMailBackend: feste Skripte ohne
// Interpolation, alle Werte (Suchbegriff, Titel, Text) nur als ein JSON-Argument `argv[0]`.
import Foundation

public struct AppleNoteHit: Equatable, Sendable {
  public var id: String
  public var title: String
  public var snippet: String
  public init(id: String, title: String, snippet: String) { self.id = id; self.title = title; self.snippet = snippet }
}

public enum AppleNotesError: Error, LocalizedError, Equatable {
  case accessDenied, timeout, scriptFailed(String)
  public var errorDescription: String? {
    switch self {
    case .accessDenied:
      return "Lumi darf Apple Notizen nicht steuern. Bitte in Systemeinstellungen → Datenschutz & Sicherheit → Automation „Notizen“ für Lumi erlauben."
    case .timeout: return "Apple Notizen hat zu lange gebraucht."
    case .scriptFailed(let d): return d.isEmpty ? "Apple Notizen hat nicht geantwortet." : "Apple Notizen: \(d)"
    }
  }
}

public protocol AppleNotesBackend: Sendable {
  func search(query: String, limit: Int) async throws -> [AppleNoteHit]
  func create(title: String, body: String, folder: String) async throws
}

public enum AppleNotesScripts {
  /// Argumente: {"query": Text, "limit": Zahl}. Treffer in Titel oder erstem Absatz, Kleinschreibung egal.
  static let search = """
  function run(argv) {
    const p = JSON.parse(argv[0]);
    const Notes = Application('Notes');
    const q = p.query.toLowerCase();
    const ids = Notes.notes.id();
    const names = Notes.notes.name();
    const texts = Notes.notes.plaintext();
    const out = [];
    for (let i = 0; i < ids.length && out.length < p.limit; i++) {
      const lines = (texts[i] || '').split('\\n').map(function (l) { return l.trim(); }).filter(function (l) { return l.length > 0; });
      const title = names[i] || '';
      const first = lines.length > 1 ? lines[1] : (lines[0] || '');
      if (title.toLowerCase().indexOf(q) < 0 && first.toLowerCase().indexOf(q) < 0) { continue; }
      out.push({id: ids[i], title: title, snippet: first.slice(0, 200)});
    }
    return JSON.stringify(out);
  }
  """

  /// HTML-Maskierung für den Notizkörper; einzeln prüfbar.
  static let htmlHelper = """
  function esc(s) {
    return String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;')
      .replace(/\\r\\n|\\r|\\n/g, '<br>');
  }
  """

  /// Argumente: {"title": Text, "body": Text, "folder": Text}
  static let create = htmlHelper + """

  function run(argv) {
    const p = JSON.parse(argv[0]);
    const Notes = Application('Notes');
    const found = Notes.folders.whose({name: p.folder})();
    let folder = found.length > 0 ? found[0] : null;
    if (!folder) { folder = Notes.Folder({name: p.folder}); Notes.folders.push(folder); }
    const note = Notes.Note({body: '<h1>' + esc(p.title) + '</h1><div>' + esc(p.body) + '</div>'});
    folder.notes.push(note);
    return JSON.stringify({ok: true});
  }
  """
}

public struct OsascriptNotesBackend: AppleNotesBackend {
  public init() {}

  public func search(query: String, limit: Int) async throws -> [AppleNoteHit] {
    let params: [String: JSONValue] = ["query": .string(query), "limit": .number(Double(min(max(limit, 1), 20)))]
    let out = try await Self.run(AppleNotesScripts.search, params, timeout: 30)
    guard let rows = JSONValue.parse(out)?.arrayValue else { throw AppleNotesError.scriptFailed("Antwort nicht lesbar.") }
    return rows.compactMap { r in
      guard let id = r["id"]?.stringValue, !id.isEmpty else { return nil }
      return AppleNoteHit(id: id, title: r["title"]?.stringValue ?? "", snippet: r["snippet"]?.stringValue ?? "")
    }
  }

  public func create(title: String, body: String, folder: String) async throws {
    _ = try await Self.run(AppleNotesScripts.create,
                           ["title": .string(title), "body": .string(body), "folder": .string(folder)], timeout: 30)
  }

  static func params(title: String, body: String, folder: String) -> String {
    JSONValue.object(["title": .string(title), "body": .string(body), "folder": .string(folder)]).jsonString()
  }

  static func run(_ script: String, _ params: [String: JSONValue], timeout: TimeInterval) async throws -> String {
    let argument = JSONValue.object(params).jsonString()
    return try await Blocking.run(qos: .userInitiated) {
      let r: ModProcessResult
      do { r = try ModProcess.run("/usr/bin/osascript", ["-l", "JavaScript", "-e", script, argument], timeout: timeout) } catch {
        throw AppleNotesError.scriptFailed("Konnte nicht gestartet werden.")
      }
      if r.timedOut { throw AppleNotesError.timeout }
      if r.status != 0 { throw mapFailure(r.stderr) }
      return r.stdout
    }
  }

  static func mapFailure(_ stderr: String) -> AppleNotesError {
    if stderr.contains("-1743") || stderr.localizedCaseInsensitiveContains("Not authorized") { return .accessDenied }
    let first = stderr.split(whereSeparator: \.isNewline).first.map { String($0).trimmingCharacters(in: .whitespaces) } ?? ""
    return .scriptFailed(first)
  }
}

/// Attrappe für Prüfungen: merkt sich Aufrufe, kein Zugriff auf die echte App.
public final class FakeAppleNotesBackend: AppleNotesBackend, @unchecked Sendable {
  private let lock = NSLock()
  private var _created: [(title: String, body: String, folder: String)] = []
  public var hits: [AppleNoteHit]
  public var failure: AppleNotesError?
  public var created: [(title: String, body: String, folder: String)] { lock.lock(); defer { lock.unlock() }; return _created }
  public init(hits: [AppleNoteHit] = [], failure: AppleNotesError? = nil) { self.hits = hits; self.failure = failure }
  public func search(query: String, limit: Int) async throws -> [AppleNoteHit] {
    if let failure { throw failure }
    return Array(hits.prefix(limit))
  }
  public func create(title: String, body: String, folder: String) async throws {
    if let failure { throw failure }
    lock.lock(); _created.append((title, body, folder)); lock.unlock()
  }
}
